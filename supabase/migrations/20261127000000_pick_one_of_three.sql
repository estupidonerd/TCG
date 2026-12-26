-- ============================================================================
-- «Elegir 1 de 3 sobres» sobre los sobres automáticos (1.4).
-- Cuando la regla lo tiene activado, al abrir un sobre listo el jugador ve tres sobres iguales y elige uno. Uno es el
-- bueno y trae el sobre normal MÁS una carta. El servidor solo decide antes cuál es (y ese dato nunca sale de la base);
-- las cartas se sortean al elegir.
--
-- Solo agrega: una columna en pack_rules, la tabla pack_offers y tres funciones. No cambia open_pack_for_user,
-- redeem_code, claim_scheduled_pack ni ninguna otra función.
--
--   pack_rules.pick_one_of_three   casilla «Elegir 1 de 3» de la regla (apagada por defecto).
--   pack_offers                    una fila por elección. Sin política de lectura: el jugador no puede leerla.
--   get_pack_offer                 (jugador) devuelve la oferta pendiente, creándola si toca.
--   choose_pack_offer              (jugador) entrega el sobre elegido.
--   draw_bonus_card                (interna) la carta extra: 84 % común, 10 % rara, 5 % épica y 1 % legendaria, de las
--                                  mismas expansiones del sobre. Si de una rareza no hay cartas, se reparte entre las que
--                                  sí tienen, en la misma proporción. Sigue las reglas del sorteo de open_pack_for_user;
--                                  lib/packs/bonus-draw.test.ts avisa si se separan.
--
-- Rollback: supabase/rollback/elegir_sobre_rollback.sql
-- ============================================================================

begin;

alter table public.pack_rules add column pick_one_of_three boolean not null default false;

comment on column public.pack_rules.pick_one_of_three is
  'Elegir 1 de 3: al abrir un sobre listo de esta regla, el jugador elige entre tres y uno trae una carta más.';

create table public.pack_offers (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  player_row_id uuid not null references public.pack_rule_players (id) on delete cascade,
  good_position smallint check (good_position between 1 and 3),
  status text not null default 'pending' check (status in ('pending', 'chosen')),
  chosen_position smallint check (chosen_position between 1 and 3),
  -- SET NULL y no CASCADE: eliminar una regla (1.4.C) borra primero los reclamos.
  claim_id uuid references public.pack_rule_claims (id) on delete set null,
  created_at timestamptz not null default now(),
  chosen_at timestamptz
);

create unique index pack_offers_una_pendiente on public.pack_offers (player_row_id) where status = 'pending';
create index pack_offers_player_row_idx on public.pack_offers (player_row_id);

alter table public.pack_offers enable row level security;
revoke all on table public.pack_offers from public, anon, authenticated;
grant all on table public.pack_offers to service_role;

-- ----------------------------------------------------------------------------
-- La carta extra. Interna: no valida quién llama, solo la usa choose_pack_offer.
-- El filtro y el orden de los SELECT son los de open_pack_for_user, a propósito letra por letra.
-- ----------------------------------------------------------------------------
create function public.draw_bonus_card(p_user_id uuid, p_pack_type_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_pack public.pack_types%rowtype;
  v_weights jsonb;
  v_rarity public.card_rarity;
  v_card_id uuid;
  v_current_qty integer;
  v_new_qty integer;
  v_card jsonb;
  v_variant_weight numeric;
  v_weekly_multiplier numeric;
  v_weekly_card_id uuid;
begin
  select * into v_pack from public.pack_types where id = p_pack_type_id;
  if not found then
    raise exception 'El tipo de sobre ya no existe. Contacta a un admin.';
  end if;

  select coalesce(variant_draw_weight, 1), coalesce(weekly_featured_multiplier, 1)
    into v_variant_weight, v_weekly_multiplier
  from public.game_settings where id = true;
  v_variant_weight := coalesce(v_variant_weight, 1);
  v_weekly_multiplier := coalesce(v_weekly_multiplier, 1);

  select card_id into v_weekly_card_id
  from public.weekly_cards
  where week_start = public.game_week_start(public.game_day());

  -- Las probabilidades de la carta extra, solo entre las rarezas que tienen cartas en este sobre.
  select coalesce(jsonb_object_agg(w.key, w.value), '{}'::jsonb) into v_weights
  from jsonb_each_text('{"comun": 84, "rara": 10, "epica": 5, "legendaria": 1}'::jsonb) w
  where exists (
    select 1 from public.cards c
    where c.is_active
      and c.set_id = any(v_pack.allowed_set_ids)
      and not c.is_medal_reward
      and c.rarity = w.key::public.card_rarity
      and (c.variant_of is null or v_variant_weight > 0)
  );

  if v_weights <> '{}'::jsonb then
    v_rarity := public.pick_weighted_rarity(v_weights);
    select c.id into v_card_id
    from public.cards c
    where c.is_active
      and c.set_id = any(v_pack.allowed_set_ids)
      and not c.is_medal_reward
      and c.rarity = v_rarity
      and (c.variant_of is null or v_variant_weight > 0)
    order by -ln(1 - random()) / (
      (case when c.variant_of is not null then v_variant_weight else 1 end)
      * (case when c.id = v_weekly_card_id then v_weekly_multiplier else 1 end)
    )::double precision
    limit 1;
  end if;

  -- Red de seguridad, la misma de open_pack_for_user. Así acertar nunca falla si el sobre normal pudo abrirse: un
  -- error que solo saliera con el sobre bueno delataría cuál es.
  if v_card_id is null then
    select c.id into v_card_id
    from public.cards c
    where c.is_active
      and c.set_id = any(v_pack.allowed_set_ids)
      and not c.is_medal_reward
    order by random()
    limit 1;
  end if;

  if v_card_id is null then
    raise exception 'No hay cartas disponibles para este sobre. Contacta a un admin.';
  end if;

  select quantity into v_current_qty
  from public.user_cards
  where user_id = p_user_id and card_id = v_card_id;

  select public.increase_user_card(p_user_id, v_card_id, 1) into v_new_qty;

  select jsonb_build_object(
    'card_id', c.id,
    'slug', c.slug,
    'name', c.name,
    'rarity', c.rarity,
    'image_front_url', c.image_front_url,
    'is_new', v_current_qty is null,
    'quantity', v_new_qty,
    'genre_id', c.genre_id,
    'trait_id', c.trait_id,
    'power', c.power,
    'score', c.score,
    'use_card_name_as_display', c.use_card_name_as_display,
    'display_line_1', c.display_line_1,
    'display_line_2', c.display_line_2,
    'display_line_3', c.display_line_3,
    'apply_art_template', c.apply_art_template,
    'name_shadow_intensity', c.name_shadow_intensity,
    'name_font_size', c.name_font_size,
    'name_line_height', c.name_line_height,
    'variant_of', c.variant_of
  ) into v_card
  from public.cards c
  where c.id = v_card_id;

  perform public.evaluate_collection_medals(p_user_id);

  return v_card;
end;
$$;

-- ----------------------------------------------------------------------------
-- La oferta. Devuelve {"offer": null} si no aplica, o el id y el aspecto del sobre. Nada más.
-- ----------------------------------------------------------------------------
create function public.get_pack_offer(p_player_row_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_row public.pack_rule_players%rowtype;
  v_offer_id uuid;
  v_image text;
  v_skin text;
begin
  if v_user_id is null then
    raise exception 'Tienes que iniciar sesión para abrir un sobre.';
  end if;
  if public.is_banned(v_user_id) then
    raise exception 'Tu cuenta está inhabilitada temporalmente y no puede abrir sobres.';
  end if;

  -- El bloqueo hace que dos pestañas pasen de a una.
  select * into v_row from public.pack_rule_players where id = p_player_row_id and user_id = v_user_id for update;
  if not found or v_row.removed_at is not null then
    raise exception 'Ese sobre no existe.';
  end if;

  perform public.pack_schedule_accumulate(p_player_row_id);
  select * into v_row from public.pack_rule_players where id = p_player_row_id;
  if v_row.stored_count < 1 then
    return jsonb_build_object('offer', null);
  end if;

  -- Una oferta pendiente se respeta aunque después se haya apagado la casilla.
  select id into v_offer_id from public.pack_offers where player_row_id = p_player_row_id and status = 'pending';
  if v_offer_id is null then
    if not exists (select 1 from public.pack_rules r where r.id = v_row.rule_id and r.pick_one_of_three) then
      return jsonb_build_object('offer', null);
    end if;
    insert into public.pack_offers (user_id, player_row_id, good_position, created_at)
    values (v_user_id, p_player_row_id, 1 + floor(random() * 3)::integer, public.game_now())
    returning id into v_offer_id;
  end if;

  select image_url, skin into v_image, v_skin from public.pack_types where id = v_row.pack_type_id;
  return jsonb_build_object('offer', jsonb_build_object('id', v_offer_id, 'pack_image_url', v_image, 'skin', v_skin));
end;
$$;

-- ----------------------------------------------------------------------------
-- La elección. Lo mismo que claim_scheduled_pack, más won_star (y la carta extra al final si acertó).
-- ----------------------------------------------------------------------------
create function public.choose_pack_offer(p_offer_id uuid, p_position integer)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_row_id uuid;
  v_row public.pack_rule_players%rowtype;
  v_offer public.pack_offers%rowtype;
  v_claim_id uuid;
  v_result jsonb;
  v_cards jsonb;
  v_won boolean;
begin
  if v_user_id is null then
    raise exception 'Tienes que iniciar sesión para abrir un sobre.';
  end if;
  if public.is_banned(v_user_id) then
    raise exception 'Tu cuenta está inhabilitada temporalmente y no puede abrir sobres.';
  end if;
  if p_position is null or p_position < 1 or p_position > 3 then
    raise exception 'Elige uno de los tres sobres.';
  end if;

  select player_row_id into v_row_id from public.pack_offers where id = p_offer_id and user_id = v_user_id;
  if not found then
    raise exception 'Esa elección ya no existe.';
  end if;

  -- Primero la programación y luego la oferta, en el mismo orden que al eliminar una regla. Con dos clics o dos
  -- pestañas, la segunda espera aquí y después encuentra la oferta ya elegida.
  select * into v_row from public.pack_rule_players where id = v_row_id and user_id = v_user_id for update;
  select * into v_offer from public.pack_offers where id = p_offer_id and user_id = v_user_id for update;
  if not found then
    raise exception 'Esa elección ya no existe.';
  end if;
  if v_offer.status <> 'pending' then
    raise exception 'Ya elegiste un sobre.';
  end if;

  perform public.pack_schedule_accumulate(v_row_id);
  select * into v_row from public.pack_rule_players where id = v_row_id;

  -- Sin nada que abrir, la oferta se cancela. Se responde en vez de fallar: un error desharía la cancelación.
  if v_row.removed_at is not null or v_row.stored_count < 1 then
    delete from public.pack_offers where id = p_offer_id;
    return jsonb_build_object(
      'cancelled', true,
      'message', case when v_row.removed_at is not null then 'Ese sobre ya no existe.'
                      else 'No tienes sobres listos para abrir.' end);
  end if;

  update public.pack_rule_players set stored_count = stored_count - 1 where id = v_row_id;
  insert into public.pack_rule_claims (player_row_id, user_id, claimed_at)
  values (v_row_id, v_user_id, public.game_now())
  returning id into v_claim_id;

  -- Si la entrega falla, se deshace todo y el sobre sigue guardado.
  v_result := public.open_pack_for_user(v_user_id, v_row.pack_type_id);
  select coalesce(jsonb_agg(c.card || '{"is_bonus": false}'::jsonb order by c.n), '[]'::jsonb) into v_cards
  from jsonb_array_elements(v_result -> 'cards') with ordinality as c(card, n);

  v_won := coalesce(p_position = v_offer.good_position, false);
  if v_won then
    v_cards := v_cards || jsonb_build_array(
      public.draw_bonus_card(v_user_id, v_row.pack_type_id) || '{"is_bonus": true}'::jsonb);
  end if;

  update public.pack_offers
  set status = 'chosen', chosen_position = p_position, claim_id = v_claim_id, chosen_at = public.game_now()
  where id = p_offer_id;

  return v_result || jsonb_build_object(
    'cards', v_cards, 'claim_id', v_claim_id, 'stored_count', v_row.stored_count - 1, 'won_star', v_won);
end;
$$;

revoke execute on function public.draw_bonus_card(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.get_pack_offer(uuid) from public, anon;
revoke execute on function public.choose_pack_offer(uuid, integer) from public, anon;
grant execute on function public.draw_bonus_card(uuid, uuid) to service_role;
grant execute on function public.get_pack_offer(uuid) to authenticated, service_role;
grant execute on function public.choose_pack_offer(uuid, integer) to authenticated, service_role;

-- ----------------------------------------------------------------------------
-- Verificación: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
begin
  if exists (select 1 from public.pack_rules where pick_one_of_three) then
    raise exception 'Alguna regla quedó con «Elegir 1 de 3» activado. Se deshace todo.';
  end if;
  if not (select relrowsecurity from pg_class where oid = 'public.pack_offers'::regclass)
     or exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'pack_offers') then
    raise exception 'pack_offers tiene que quedar con RLS y sin ninguna política. Se deshace todo.';
  end if;
  if has_table_privilege('anon', 'public.pack_offers', 'select,insert,update,delete')
     or has_table_privilege('authenticated', 'public.pack_offers', 'select,insert,update,delete')
     or has_any_column_privilege('anon', 'public.pack_offers', 'select,insert,update')
     or has_any_column_privilege('authenticated', 'public.pack_offers', 'select,insert,update') then
    raise exception 'Un jugador tiene permisos sobre pack_offers. Se deshace todo.';
  end if;
  if has_function_privilege('anon', 'public.get_pack_offer(uuid)', 'execute')
     or has_function_privilege('anon', 'public.choose_pack_offer(uuid, integer)', 'execute')
     or has_function_privilege('anon', 'public.draw_bonus_card(uuid, uuid)', 'execute')
     or has_function_privilege('authenticated', 'public.draw_bonus_card(uuid, uuid)', 'execute')
     or not has_function_privilege('authenticated', 'public.get_pack_offer(uuid)', 'execute')
     or not has_function_privilege('authenticated', 'public.choose_pack_offer(uuid, integer)', 'execute') then
    raise exception 'Los permisos de las funciones no quedaron como deben. Se deshace todo.';
  end if;
end
$verificar$;

-- Regla de CLAUDE.md: ninguna columna que apunte a usuarios sin ON DELETE
-- CASCADE ni SET NULL.
do $verificar_on_delete$
declare v_malas text;
begin
  select string_agg(c.conrelid::regclass::text || '.' || a.attname, ', ')
    into v_malas
  from pg_constraint c
  join pg_attribute a on a.attrelid = c.conrelid and a.attnum = any (c.conkey)
  where c.contype = 'f'
    and c.connamespace = 'public'::regnamespace
    and c.confrelid in ('auth.users'::regclass, 'public.profiles'::regclass)
    and c.confdeltype not in ('c', 'n');
  if v_malas is not null then
    raise exception 'Columnas que apuntan a usuarios sin ON DELETE CASCADE ni SET NULL: %. Decláralo en la migración (CASCADE si son datos del propio jugador, SET NULL si es historial compartido). Se deshace todo.', v_malas;
  end if;
end
$verificar_on_delete$;

commit;
