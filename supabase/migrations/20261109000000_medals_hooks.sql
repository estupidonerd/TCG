-- ============================================================================
-- MEDALLAS (1.3), PARTE 2: engancha las medallas en lo que ya existía. Va DESPUÉS de 20261108000000_medals.sql.
--
-- Reemplaza seis funciones (CREATE OR REPLACE conserva sus permisos; se verifica al final que nada cambió de permisos,
-- search_path ni tipo). Cada una es la definición vigente con el cambio mínimo:
--   is_card_secret                   suma is_medal_reward: una carta de medalla cuenta como secreta (variante, is_secret
--                                    o is_medal_reward). Por eso se oculta en la Colección hasta conseguirla, no cuenta
--                                    en los totales, no se puede pedir en un intercambio (sí ofrecer) y no sale en la
--                                    carta misteriosa, la forja ni la carta de la semana. NADIE más copia esta condición.
--   open_pack_for_user               (la de 2.7.B, con sus pesos SIN CAMBIOS) nunca saca una carta con is_medal_reward
--                                    (en los tres filtros: la rareza sorteada, la reserva con pesos y la red de
--                                    seguridad) y al terminar de entregar llama a evaluate_collection_medals. Cubre los
--                                    canjes de códigos, los regalos con sobres y los sobres de la tienda y de la
--                                    legendaria. Sigue SECURITY DEFINER, search_path fijo y solo service_role.
--   accept_trade                     tras aceptar, revisa las medallas de las dos partes.
--   draw_default_season_prize_card   excluye is_medal_reward de todos los grupos (el grupo «alta» incluye todo lo secreto).
--   forge_compute_weights            la lista de variantes que la forja puede dar excluye is_medal_reward (is_card_secret no
--                                    cubre ese camino: una variante es secreta, pero la forja da variantes a propósito).
--   grant_cards_to_user              revisa las medallas del jugador al final. Es el punto por el que pasan las cartas
--                                    sueltas de los regalos, la carta de la semana, la forja, la carta misteriosa, la
--                                    legendaria y los premios de temporada. Entregar la carta de una medalla vuelve a
--                                    pasar por aquí: la variable de sesión del evaluador corta la recursión.
-- redeem_code NO se toca (llama a open_pack_for_user).
--
-- Otros puntos donde cambia la colección y por qué no se enganchan: decrease_user_card (solo quita cartas) y
-- delete_user_account (borra la cuenta). Una medalla ya otorgada nunca se quita porque el jugador regale cartas.
--
-- Rollback: supabase/rollback/medallas_hooks_rollback.sql (deja las seis funciones como estaban).
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase (primero en el proyecto de pruebas).
-- ============================================================================

begin;

-- Foto de los permisos, el search_path y el tipo de las funciones que se van a reemplazar.
create temp table _medallas_antes on commit drop as
select p.oid::regprocedure::text as firma, p.proacl::text as acl, p.proconfig::text as config,
       p.prosecdef, p.provolatile
from pg_proc p
where p.pronamespace = 'public'::regnamespace
  and p.proname = any (array['is_card_secret', 'open_pack_for_user', 'accept_trade', 'draw_default_season_prize_card', 'grant_cards_to_user', 'forge_compute_weights']);

-- is_card_secret: la regla central de carta secreta suma is_medal_reward (quienes la usan no cambian).
create or replace function public.is_card_secret(p_card_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((select c.variant_of is not null or c.is_secret or c.is_medal_reward from public.cards c where c.id = p_card_id), false);
$$;

-- open_pack_for_user: igual que en 20261107000000 (muestreo con pesos de 2.7.B, SIN CAMBIOS), sumando que NUNCA saca cartas
-- con is_medal_reward y que al terminar de entregar revisa las medallas automáticas de colección.
create or replace function public.open_pack_for_user(p_user_id uuid, p_pack_type_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_pack public.pack_types%rowtype;
  v_selected_card_ids uuid[] := '{}';
  v_awarded jsonb := '[]'::jsonb;
  v_card_json jsonb;
  v_rarity public.card_rarity;
  v_card_id uuid;
  v_is_new boolean;
  v_current_qty integer;
  v_new_qty integer;
  v_base_pack_image_url text;
  v_pack_image_url text;
  v_trade_default text;
  v_variant_weight numeric;
  v_weekly_multiplier numeric;
  v_weekly_card_id uuid;
  i integer;
begin
  select * into v_pack from public.pack_types where id = p_pack_type_id;
  if not found then
    raise exception 'El tipo de sobre de este código ya no existe. Contacta a un admin.';
  end if;

  -- Los pesos de dentro de la rareza (1 = neutro si faltara la fila) y la carta de la semana en curso. Solo se lee:
  -- si la semana todavía no tiene carta, el multiplicador no actúa.
  select coalesce(variant_draw_weight, 1), coalesce(weekly_featured_multiplier, 1)
    into v_variant_weight, v_weekly_multiplier
  from public.game_settings where id = true;
  v_variant_weight := coalesce(v_variant_weight, 1);
  v_weekly_multiplier := coalesce(v_weekly_multiplier, 1);

  select card_id into v_weekly_card_id
  from public.weekly_cards
  where week_start = public.game_week_start(public.game_day());

  for i in 1..v_pack.cards_count loop
    if i = 1 and v_pack.guaranteed_rarity is not null then
      v_rarity := v_pack.guaranteed_rarity;
    else
      v_rarity := public.pick_weighted_rarity(v_pack.rarity_weights);
    end if;

    -- Muestreo ponderado: gana la carta con la menor -ln(1 - u) / peso (u = random()). Las de peso 0 no entran.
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

    -- Reserva 1: la rareza sorteada no tiene candidatas; cualquier rareza, con los mismos pesos.
    if v_card_id is null then
      select c.id into v_card_id
      from public.cards c
      where c.is_active
        and c.set_id = any(v_pack.allowed_set_ids)
        and not c.is_medal_reward
        and (c.variant_of is null or v_variant_weight > 0)
      order by -ln(1 - random()) / (
        (case when c.variant_of is not null then v_variant_weight else 1 end)
        * (case when c.id = v_weekly_card_id then v_weekly_multiplier else 1 end)
      )::double precision
      limit 1;
    end if;

    -- Reserva 2 (red de seguridad): si los pesos dejaron sin candidatas, sorteo uniforme sin pesos.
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

    v_selected_card_ids := array_append(v_selected_card_ids, v_card_id);
  end loop;

  for i in 1..array_length(v_selected_card_ids, 1) loop
    v_card_id := v_selected_card_ids[i];

    select quantity into v_current_qty
    from public.user_cards
    where user_id = p_user_id and card_id = v_card_id;

    v_is_new := v_current_qty is null;

    select public.increase_user_card(p_user_id, v_card_id, 1) into v_new_qty;

    select jsonb_build_object(
      'card_id', c.id,
      'slug', c.slug,
      'name', c.name,
      'rarity', c.rarity,
      'image_front_url', c.image_front_url,
      'is_new', v_is_new,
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
    ) into v_card_json
    from public.cards c
    where c.id = v_card_id;

    v_awarded := v_awarded || jsonb_build_array(v_card_json);
  end loop;

  -- Medallas automáticas de colección: se revisa tras entregar las cartas. El evaluador nunca propaga un error.
  perform public.evaluate_collection_medals(p_user_id);

  select pack_image_url into v_base_pack_image_url from public.game_settings where id = true;
  v_pack_image_url := coalesce(v_pack.image_url, v_base_pack_image_url);

  select trade_default into v_trade_default from public.profiles where id = p_user_id;

  return jsonb_build_object(
    'pack_type_name', v_pack.name,
    'pack_image_url', v_pack_image_url,
    'skin', v_pack.skin,
    'trade_default', v_trade_default,
    'cards', v_awarded
  );
end;
$$;

-- accept_trade: igual que en 20260909000000, sumando al final la revisión de las medallas de las dos partes.
create or replace function public.accept_trade(p_trade_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_trade public.trades%rowtype;
  v_item record;
  v_current_qty integer;
  v_current_public_qty integer;
begin
  if v_user_id is null then
    raise exception 'Tienes que iniciar sesión.';
  end if;

  if public.is_banned(v_user_id) then
    raise exception 'Tu cuenta está inhabilitada temporalmente y no puede aceptar intercambios.';
  end if;

  select * into v_trade from public.trades where id = p_trade_id for update;
  if not found then
    raise exception 'Ese intercambio no existe.';
  end if;

  if v_user_id <> v_trade.receiver_id then
    raise exception 'Solo quien recibe la oferta puede aceptarla.';
  end if;

  if v_trade.status <> 'pendiente' then
    raise exception 'Este intercambio ya no está pendiente.';
  end if;

  if v_trade.expires_at is not null and v_trade.expires_at < now() then
    update public.trades set status = 'expirado', resolved_at = now() where id = p_trade_id;
    raise exception 'Este intercambio ya venció.';
  end if;

  for v_item in
    select
      ti.user_id,
      ti.card_id,
      ti.quantity,
      c.name as card_name,
      case when ti.user_id = v_trade.sender_id then v_trade.receiver_id else v_trade.sender_id end as other_user_id
    from public.trade_items ti
    join public.cards c on c.id = ti.card_id
    where ti.trade_id = p_trade_id
    order by ti.card_id, ti.user_id
  loop
    select quantity, public_quantity into v_current_qty, v_current_public_qty
    from public.user_cards
    where user_id = v_item.user_id and card_id = v_item.card_id
    for update;

    if v_current_qty is null or v_current_qty < v_item.quantity then
      raise exception 'Ya no hay suficientes copias de "%" para completar el intercambio.', v_item.card_name;
    end if;

    if coalesce(v_current_public_qty, 0) < v_item.quantity then
      raise exception '"%" ya no tiene suficientes copias disponibles para intercambio (quedó reservada, o ya se comprometió en otra oferta).', v_item.card_name;
    end if;

    perform public.decrease_user_card(v_item.user_id, v_item.card_id, v_item.quantity);
    perform public.increase_user_card(v_item.other_user_id, v_item.card_id, v_item.quantity);
  end loop;

  update public.trades
  set status = 'aceptado', resolved_at = now()
  where id = p_trade_id;

  -- Medallas automáticas de colección para las dos partes (el evaluador nunca propaga un error).
  perform public.evaluate_collection_medals(v_trade.sender_id);
  perform public.evaluate_collection_medals(v_trade.receiver_id);
end;
$$;

-- draw_default_season_prize_card: igual que en 20261029000000, sin cartas con is_medal_reward en ningún grupo.
create or replace function public.draw_default_season_prize_card(p_user_id uuid, p_group text, p_exclude_ids uuid[])
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_card uuid;
  v_exclude uuid[] := coalesce(p_exclude_ids, '{}');
begin
  if p_group not in ('legendaria', 'alta', 'rara') then
    raise exception 'El grupo del premio no es válido.';
  end if;

  for i in 1..2 loop
    select c.id into v_card
    from public.cards c
    join public.card_sets s on s.id = c.set_id
    where c.is_active and s.is_active
      -- Las cartas de medalla se ganan con la medalla: nunca son premio por defecto.
      and not c.is_medal_reward
      and (
        (p_group = 'legendaria' and c.rarity = 'legendaria'
          and not exists (
            select 1 from public.shop_items si
            where si.kind = 'legendary' and si.active and si.ref_id = c.id
              and (si.ends_at is null or si.ends_at > public.game_now())))
        or (p_group = 'alta' and c.rarity <> 'legendaria' and (c.rarity = 'epica' or public.is_card_secret(c.id)))
        or (p_group = 'rara' and c.rarity = 'rara' and not public.is_card_secret(c.id))
      )
      -- La primera vuelta evita las ya sorteadas; la segunda (si no quedó ninguna) las permite.
      and (i = 2 or c.id <> all (v_exclude))
    order by random()
    limit 1;
    exit when v_card is not null;
  end loop;

  return v_card;
end;
$$;

-- grant_cards_to_user: igual que en 20260928000000, sumando al final la revisión de las medallas automáticas de colección.
create or replace function public.grant_cards_to_user(p_user_id uuid, p_cards jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_item jsonb;
  v_card_id uuid;
  v_qty integer;
  v_awarded jsonb := '[]'::jsonb;
  v_card_json jsonb;
  v_is_new boolean;
  v_current_qty integer;
  v_new_qty integer;
  i integer;
begin
  if p_user_id is null or not exists (select 1 from public.profiles where id = p_user_id) then
    raise exception 'El jugador no existe.';
  end if;

  if p_cards is null or jsonb_typeof(p_cards) <> 'array' or jsonb_array_length(p_cards) = 0 then
    raise exception 'Faltan las cartas a entregar.';
  end if;

  for v_item in select value from jsonb_array_elements(p_cards) loop
    begin
      v_card_id := (v_item ->> 'card_id')::uuid;
      v_qty := (v_item ->> 'quantity')::integer;
    exception when others then
      raise exception 'El formato de las cartas no es válido.';
    end;

    if v_card_id is null or v_qty is null or v_qty < 1 or v_qty > 20 then
      raise exception 'Cada carta necesita una cantidad entre 1 y 20.';
    end if;
    if not exists (select 1 from public.cards where id = v_card_id) then
      raise exception 'Una de las cartas no existe.';
    end if;

    for i in 1..v_qty loop
      select quantity into v_current_qty
      from public.user_cards
      where user_id = p_user_id and card_id = v_card_id;

      v_is_new := v_current_qty is null;

      select public.increase_user_card(p_user_id, v_card_id, 1) into v_new_qty;

      select jsonb_build_object(
        'card_id', c.id,
        'slug', c.slug,
        'name', c.name,
        'rarity', c.rarity,
        'image_front_url', c.image_front_url,
        'is_new', v_is_new,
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
      ) into v_card_json
      from public.cards c
      where c.id = v_card_id;

      v_awarded := v_awarded || jsonb_build_array(v_card_json);
    end loop;
  end loop;

  -- Medallas automáticas de colección (el evaluador nunca propaga un error y corta su propia recursión).
  perform public.evaluate_collection_medals(p_user_id);

  return v_awarded;
end;
$$;

-- forge_compute_weights: igual que en 20261029000000, sin cartas con is_medal_reward entre las variantes que la forja puede dar.
create or replace function public.forge_compute_weights(p_inputs jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_odds jsonb;
  v_min integer;
  v_rows jsonb;
  v_n integer;
  v_extra integer;
  v_w_fail numeric;
  v_w_variant numeric;
  v_w_rare numeric;
  v_w_epic numeric;
  v_bonus_rare numeric := 0;
  v_bonus_epic numeric := 0;
  v_candidates jsonb;
  v_total numeric;
  v_has_rare_card boolean;
  v_has_epic_card boolean;
begin
  select forge_odds, forge_min_cards into v_odds, v_min from public.game_settings where id = true;

  -- Las cartas puestas, sumadas por carta: [{card_id, qty, rarity, variant_of}].
  select coalesce(jsonb_agg(jsonb_build_object(
           'card_id', c.id, 'qty', s.qty, 'rarity', c.rarity::text, 'variant_of', c.variant_of)), '[]'::jsonb)
    into v_rows
  from (
    select (e ->> 'card_id')::uuid as card_id, sum((e ->> 'quantity')::integer) as qty
    from jsonb_array_elements(p_inputs) e
    group by 1
  ) s
  join public.cards c on c.id = s.card_id;

  select coalesce(sum(i.qty), 0) into v_n
  from jsonb_to_recordset(v_rows) as i(card_id uuid, qty integer, rarity text, variant_of uuid);
  v_extra := greatest(0, v_n - v_min);

  -- Variantes posibles: activas, de una expansión activa, con su base entre las cartas puestas.
  select coalesce(jsonb_agg(jsonb_build_object('card_id', v.id, 'weight', i.qty) order by v.id), '[]'::jsonb)
    into v_candidates
  from public.cards v
  join jsonb_to_recordset(v_rows) as i(card_id uuid, qty integer, rarity text, variant_of uuid)
    on i.card_id = v.variant_of
  join public.card_sets s on s.id = v.set_id
  where v.variant_of is not null and v.is_active and s.is_active
    -- Una carta de medalla nunca sale de la forja, aunque alguien la marque como variante (is_card_secret no cubre este camino).
    and not v.is_medal_reward;

  -- Bonos por cada copia puesta. Una variante suma el bono de variante solo si no hay OTRA variante
  -- posible en la mezcla (y no suma el de su rareza); una carta rara o épica suma el suyo.
  select coalesce(sum(i.qty * case
           when i.variant_of is not null then
             case when exists (select 1 from jsonb_array_elements(v_candidates) cand
                               where (cand ->> 'card_id')::uuid <> i.card_id)
                  then 0 else (v_odds #>> '{per_copy,variant_no_other,rare}')::numeric end
           when i.rarity = 'rara' then (v_odds #>> '{per_copy,rare_card,rare}')::numeric
           when i.rarity = 'epica' then (v_odds #>> '{per_copy,epic_card,rare}')::numeric
           else 0 end), 0),
         coalesce(sum(i.qty * case
           when i.variant_of is not null then
             case when exists (select 1 from jsonb_array_elements(v_candidates) cand
                               where (cand ->> 'card_id')::uuid <> i.card_id)
                  then 0 else (v_odds #>> '{per_copy,variant_no_other,epic}')::numeric end
           when i.rarity = 'rara' then (v_odds #>> '{per_copy,rare_card,epic}')::numeric
           when i.rarity = 'epica' then (v_odds #>> '{per_copy,epic_card,epic}')::numeric
           else 0 end), 0)
    into v_bonus_rare, v_bonus_epic
  from jsonb_to_recordset(v_rows) as i(card_id uuid, qty integer, rarity text, variant_of uuid);

  v_w_fail := (v_odds #>> '{weights,fail}')::numeric;
  v_w_variant := case when jsonb_array_length(v_candidates) > 0 then (v_odds #>> '{weights,variant}')::numeric else 0 end;
  v_w_rare := least((v_odds #>> '{caps,rare}')::numeric,
                    (v_odds #>> '{weights,rare}')::numeric + v_bonus_rare + v_extra * (v_odds #>> '{per_extra_card,rare}')::numeric);
  v_w_epic := least((v_odds #>> '{caps,epic}')::numeric,
                    (v_odds #>> '{weights,epic}')::numeric + v_bonus_epic + v_extra * (v_odds #>> '{per_extra_card,epic}')::numeric);

  -- Una rareza sin ninguna carta visible no se puede sortear.
  select exists (select 1 from public.cards c join public.card_sets s on s.id = c.set_id
                 where c.is_active and s.is_active and not public.is_card_secret(c.id) and c.rarity = 'rara'),
         exists (select 1 from public.cards c join public.card_sets s on s.id = c.set_id
                 where c.is_active and s.is_active and not public.is_card_secret(c.id) and c.rarity = 'epica')
    into v_has_rare_card, v_has_epic_card;
  if not v_has_rare_card then v_w_rare := 0; end if;
  if not v_has_epic_card then v_w_epic := 0; end if;

  v_total := v_w_variant + v_w_rare + v_w_epic;
  -- Sin ningún resultado posible, la falla es segura (aunque su peso sea 0).
  if v_total = 0 then
    v_w_fail := greatest(v_w_fail, 1);
  end if;
  v_total := v_total + v_w_fail;

  return jsonb_build_object(
    'weights', jsonb_build_object('fail', v_w_fail, 'variant', v_w_variant, 'rare', v_w_rare, 'epic', v_w_epic),
    'probabilities', jsonb_build_object(
      'fail', round(v_w_fail / v_total, 4), 'variant', round(v_w_variant / v_total, 4),
      'rare', round(v_w_rare / v_total, 4), 'epic', round(v_w_epic / v_total, 4)),
    'has_variant', jsonb_array_length(v_candidates) > 0,
    'candidates', v_candidates,
    'cards', v_n
  );
end;
$$;

-- ----------------------------------------------------------------------------
-- AUTOVERIFICACIÓN: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  v_def text;
  v_n integer;
begin
  -- Las seis funciones conservan permisos, search_path y tipo.
  select count(*) into v_n from _medallas_antes;
  if v_n <> 6 then
    raise exception 'La foto previa de las funciones a reemplazar tiene % filas (se esperaban 6). Se deshace todo.', v_n;
  end if;
  if exists (
    select 1
    from _medallas_antes a
    left join (select p.oid::regprocedure::text as firma, p.proacl::text as acl, p.proconfig::text as config,
                      p.prosecdef, p.provolatile
               from pg_proc p where p.pronamespace = 'public'::regnamespace) d on d.firma = a.firma
    where d.firma is null or d.acl is distinct from a.acl or d.config is distinct from a.config
       or d.prosecdef is distinct from a.prosecdef or d.provolatile is distinct from a.provolatile
  ) then
    raise exception 'Alguna función reemplazada cambió de permisos, search_path o tipo. Se deshace todo.';
  end if;

  -- open_pack_for_user sigue solo para service_role y sin EXECUTE para PUBLIC; is_card_secret sigue para authenticated.
  if has_function_privilege('anon', 'public.open_pack_for_user(uuid, uuid)', 'execute')
     or has_function_privilege('authenticated', 'public.open_pack_for_user(uuid, uuid)', 'execute')
     or not has_function_privilege('service_role', 'public.open_pack_for_user(uuid, uuid)', 'execute') then
    raise exception 'open_pack_for_user no quedó cerrada solo para service_role. Se deshace todo.';
  end if;
  if has_function_privilege('anon', 'public.grant_cards_to_user(uuid, jsonb)', 'execute')
     or has_function_privilege('authenticated', 'public.grant_cards_to_user(uuid, jsonb)', 'execute') then
    raise exception 'grant_cards_to_user quedó abierta al navegador. Se deshace todo.';
  end if;
  if has_function_privilege('anon', 'public.is_card_secret(uuid)', 'execute')
     or not has_function_privilege('authenticated', 'public.is_card_secret(uuid)', 'execute') then
    raise exception 'is_card_secret cambió de permisos. Se deshace todo.';
  end if;
  if exists (
    select 1 from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
    where p.pronamespace = 'public'::regnamespace
      and p.proname = any (array['is_card_secret', 'open_pack_for_user', 'accept_trade', 'draw_default_season_prize_card', 'grant_cards_to_user', 'forge_compute_weights'])
      and x.grantee = 0 and x.privilege_type = 'EXECUTE'
  ) then
    raise exception 'Una función reemplazada tiene EXECUTE para PUBLIC. Se deshace todo.';
  end if;

  -- open_pack_for_user conserva la lógica de 2.7.B y suma lo de las medallas.
  v_def := pg_get_functiondef('public.open_pack_for_user(uuid, uuid)'::regprocedure);
  if position('variant_draw_weight' in v_def) = 0 or position('weekly_featured_multiplier' in v_def) = 0
     or position('-ln(1 - random())' in v_def) = 0 or position('weekly_cards' in v_def) = 0 then
    raise exception 'open_pack_for_user perdió el muestreo ponderado de 2.7.B. Se deshace todo.';
  end if;
  if position('evaluate_collection_medals' in v_def) = 0
     or (length(v_def) - length(replace(v_def, 'not c.is_medal_reward', ''))) / length('not c.is_medal_reward') <> 3 then
    raise exception 'open_pack_for_user no excluye las cartas de medalla en sus tres filtros. Se deshace todo.';
  end if;
  if position('is_medal_reward' in pg_get_functiondef('public.is_card_secret(uuid)'::regprocedure)) = 0
     or position('is_medal_reward' in pg_get_functiondef('public.draw_default_season_prize_card(uuid, text, uuid[])'::regprocedure)) = 0
     or position('evaluate_collection_medals' in pg_get_functiondef('public.accept_trade(uuid)'::regprocedure)) = 0
     or position('evaluate_collection_medals' in pg_get_functiondef('public.grant_cards_to_user(uuid, jsonb)'::regprocedure)) = 0
     or position('is_medal_reward' in pg_get_functiondef('public.forge_compute_weights(jsonb)'::regprocedure)) = 0 then
    raise exception 'Alguna función reemplazada no quedó con el cambio de las medallas. Se deshace todo.';
  end if;

  -- La regla central: una carta que no existe no es secreta.
  if public.is_card_secret(gen_random_uuid()) then
    raise exception 'is_card_secret devolvió true para una carta que no existe. Se deshace todo.';
  end if;
end
$verificar$;

commit;

notify pgrst, 'reload schema';
