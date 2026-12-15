-- ============================================================================
-- CARTAS SECRETAS (2.19) y anillos de progreso de la Colección.
--
-- Una sola regla central de «carta secreta»: public.is_card_secret(p_card_id) devuelve true si la carta tiene
-- variant_of o está marcada cards.is_secret. (La carta de medalla, 1.3, todavía no existe: cuando se construya,
-- redefine esta función con CREATE OR REPLACE sumando is_medal_reward, sin tocar a quienes la usan.)
-- Una carta secreta se comporta como una variante: oculta hasta que el jugador la consigue, fuera de los totales,
-- no se puede pedir en un intercambio (se puede ofrecer), nunca sale en la carta misteriosa de la tienda, ni en la
-- carta de la semana, ni en las salidas de la Forja. Sí puede salir en los sobres, con el peso normal de su rareza.
-- Marcar o desmarcar is_secret no modifica la colección de nadie.
--
--   Columnas nuevas (aditivas):
--     cards.is_secret                    boolean no nulo, false por defecto
--     card_sets.hide_progress_until_owned  boolean no nulo, false por defecto: oculta el anillo de un grupo
--                                         especial hasta que el jugador tenga una carta de él
--   Funciones nuevas:
--     is_card_secret(p_card_id)          la regla central (solo lectura; recibe un id de carta, no de jugador)
--     player_collection_progress()       por expansión: nombre, tengo y total, calculado en el servidor con
--                                         auth.uid(); no recibe un id de usuario. total = cartas del grupo que
--                                         no son secretas + las secretas que el jugador ya tiene. NUNCA devuelve el
--                                         catálogo de secretas que el jugador no tiene
--   Funciones que se reemplazan (cuerpo igual salvo la comprobación de variant_of, que ahora usa la regla central;
--   conservan sus permisos y su search_path, lo que esta migración comprueba al final):
--     create_trade, ensure_weekly_card, admin_set_weekly_card, admin_week_overview,
--     forge_compute_weights, forge_cards, draw_shop_random_card, draw_default_season_prize_card
--   NO cambian: open_pack_for_user ni los regalos (las secretas salen en sobres con su peso normal), las funciones de
--   la legendaria del ciclo de la tienda (siempre se muestra; no la oculta is_secret) ni cómo se valoran en la Forja
--   las cartas que el jugador pone como entrada.
--
-- Hueco conocido que NO se cierra aquí: cards y user_cards son legibles por la API (2.7.D lo resuelve para variantes y
-- secretas juntas).
-- Rollback: supabase/rollback/cartas_secretas_rollback.sql
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase (primero en Pruebas).
-- ============================================================================

begin;

-- Foto de los permisos, el search_path y el tipo de las funciones que se van a reemplazar, para comprobar al final que
-- siguen igual.
create temp table _secretas_antes on commit drop as
select p.oid::regprocedure::text as firma, p.proacl::text as acl, p.proconfig::text as config,
       p.prosecdef, p.provolatile
from pg_proc p
where p.pronamespace = 'public'::regnamespace
  and p.proname = any (array['create_trade', 'ensure_weekly_card', 'admin_set_weekly_card', 'admin_week_overview', 'forge_compute_weights', 'forge_cards', 'draw_shop_random_card', 'draw_default_season_prize_card']);

alter table public.cards add column is_secret boolean not null default false;
comment on column public.cards.is_secret is
  'Carta secreta marcada a mano: oculta hasta que el jugador la consigue, no cuenta en los totales ni se puede pedir en intercambios. Se evalúa con is_card_secret(), que además cuenta como secreta a toda variante (variant_of).';

alter table public.card_sets add column hide_progress_until_owned boolean not null default false;
comment on column public.card_sets.hide_progress_until_owned is
  'Grupo especial (por ejemplo, de Patreon): su anillo de progreso en la Colección no se muestra hasta que el jugador tenga al menos una carta de él.';

-- La regla central de «carta secreta».
create or replace function public.is_card_secret(p_card_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((select c.variant_of is not null or c.is_secret from public.cards c where c.id = p_card_id), false);
$$;

revoke execute on function public.is_card_secret(uuid) from public, anon, authenticated;
grant execute on function public.is_card_secret(uuid) to authenticated, service_role;

-- ----------------------------------------------------------------------------
-- Funciones que usan la regla central (misma definición que antes, solo cambia la comprobación de variant_of).
-- ----------------------------------------------------------------------------

create or replace function public.create_trade(
  p_receiver_id uuid,
  p_message text,
  p_offer jsonb,
  p_request jsonb
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_trade_id uuid;
  v_item jsonb;
  v_card_id uuid;
  v_quantity integer;
  v_committed integer;
  v_card_name text;
  v_public_qty integer;
begin
  if v_user_id is null then
    raise exception 'Tienes que iniciar sesión para proponer un intercambio.';
  end if;

  if public.is_banned(v_user_id) then
    raise exception 'Tu cuenta está inhabilitada temporalmente y no puede proponer intercambios.';
  end if;

  if p_receiver_id is null then
    raise exception 'Elige con quién quieres intercambiar.';
  end if;

  if p_receiver_id = v_user_id then
    raise exception 'No puedes proponerte un intercambio a ti mismo.';
  end if;

  if not exists (select 1 from public.profiles where id = p_receiver_id) then
    raise exception 'Ese jugador no existe.';
  end if;

  if exists (
    select 1 from public.blocked_users
    where (blocker_id = v_user_id and blocked_id = p_receiver_id)
       or (blocker_id = p_receiver_id and blocked_id = v_user_id)
  ) then
    raise exception 'No puedes proponer un intercambio con este jugador.';
  end if;

  if p_message is not null and length(p_message) > 280 then
    raise exception 'El mensaje es demasiado largo (máximo 280 caracteres).';
  end if;

  if p_offer is null or jsonb_typeof(p_offer) <> 'array' or jsonb_array_length(p_offer) = 0 then
    raise exception 'Elige al menos una carta para ofrecer.';
  end if;

  if p_request is not null and jsonb_typeof(p_request) <> 'array' then
    raise exception 'Pedido inválido.';
  end if;

  if (select count(*) from jsonb_array_elements(p_offer) e)
     <> (select count(distinct (e ->> 'card_id')) from jsonb_array_elements(p_offer) e) then
    raise exception 'No repitas la misma carta en la oferta: suma la cantidad en una sola entrada.';
  end if;

  if p_request is not null and jsonb_array_length(p_request) > 0
     and (select count(*) from jsonb_array_elements(p_request) e)
       <> (select count(distinct (e ->> 'card_id')) from jsonb_array_elements(p_request) e) then
    raise exception 'No repitas la misma carta en el pedido: suma la cantidad en una sola entrada.';
  end if;

  -- Cada carta ofrecida: tiene que existir, y no puede superar lo que el
  -- propio jugador marcó como disponible para intercambio (public_quantity)
  -- menos lo ya comprometido en sus otras ofertas pendientes.
  for v_item in select * from jsonb_array_elements(p_offer)
  loop
    v_card_id := (v_item ->> 'card_id')::uuid;
    v_quantity := (v_item ->> 'quantity')::integer;

    if v_card_id is null or v_quantity is null or v_quantity <= 0 then
      raise exception 'Oferta inválida.';
    end if;

    select name into v_card_name from public.cards where id = v_card_id and is_active;
    if v_card_name is null then
      raise exception 'Una de las cartas ofrecidas ya no existe.';
    end if;

    select coalesce(public_quantity, 0) into v_public_qty
    from public.user_cards
    where user_id = v_user_id and card_id = v_card_id;

    select coalesce(sum(ti.quantity), 0) into v_committed
    from public.trade_items ti
    join public.trades t on t.id = ti.trade_id
    where ti.user_id = v_user_id
      and ti.card_id = v_card_id
      and t.status = 'pendiente';

    if coalesce(v_public_qty, 0) - v_committed < v_quantity then
      raise exception 'No puedes ofrecer esa cantidad de "%": solo tienes % copias disponibles para intercambio ahora mismo (contando lo ya comprometido en otras ofertas). Revisa la privacidad de esa carta en tu colección.',
        v_card_name, greatest(0, coalesce(v_public_qty, 0) - v_committed);
    end if;
  end loop;

  -- Cada carta pedida: tiene que existir, y no puede superar el
  -- public_quantity actual del receptor (lo que él marcó como disponible
  -- para intercambio, no toda su cantidad).
  if p_request is not null then
    for v_item in select * from jsonb_array_elements(p_request)
    loop
      v_card_id := (v_item ->> 'card_id')::uuid;
      v_quantity := (v_item ->> 'quantity')::integer;

      if v_card_id is null or v_quantity is null or v_quantity <= 0 then
        raise exception 'Pedido inválido.';
      end if;

      -- Una carta secreta (variante o marcada is_secret, ver is_card_secret) nunca se puede pedir: solo se puede ofrecer. Va
      -- ANTES de mirar si existe o si la otra persona la tiene, para que el error sea el mismo
      -- tenga o no tenga esa carta (así no se averigua qué variantes tiene nadie).
      if public.is_card_secret(v_card_id) then
        raise exception 'Esa carta no se puede pedir.';
      end if;

      select name into v_card_name from public.cards where id = v_card_id and is_active;
      if v_card_name is null then
        raise exception 'Una de las cartas pedidas ya no existe.';
      end if;

      select coalesce(public_quantity, 0) into v_public_qty
      from public.user_cards
      where user_id = p_receiver_id and card_id = v_card_id;

      if coalesce(v_public_qty, 0) < v_quantity then
        raise exception '"%" no tiene suficientes copias disponibles para intercambio.', v_card_name;
      end if;
    end loop;
  end if;

  insert into public.trades (sender_id, receiver_id, message, status, expires_at)
  values (v_user_id, p_receiver_id, nullif(trim(p_message), ''), 'pendiente', now() + interval '7 days')
  returning id into v_trade_id;

  insert into public.trade_items (trade_id, user_id, card_id, quantity)
  select v_trade_id, v_user_id, (elem ->> 'card_id')::uuid, (elem ->> 'quantity')::integer
  from jsonb_array_elements(p_offer) elem;

  if p_request is not null and jsonb_array_length(p_request) > 0 then
    insert into public.trade_items (trade_id, user_id, card_id, quantity)
    select v_trade_id, p_receiver_id, (elem ->> 'card_id')::uuid, (elem ->> 'quantity')::integer
    from jsonb_array_elements(p_request) elem;
  end if;

  return v_trade_id;
end;
$$;

create or replace function public.ensure_weekly_card(p_week_start date)
returns public.weekly_cards
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.weekly_cards;
  v_card_id uuid;
begin
  if p_week_start is null or extract(dow from p_week_start) <> 4 then
    raise exception 'La semana tiene que empezar un jueves.';
  end if;

  select * into v_row from public.weekly_cards where week_start = p_week_start;
  if found then
    return v_row;
  end if;

  select c.id into v_card_id
  from public.cards c
  join public.card_sets s on s.id = c.set_id
  where c.is_active and s.is_active
    and not public.is_card_secret(c.id)
    and c.rarity in ('comun', 'rara')
  order by random()
  limit 1;

  if v_card_id is null then
    return null;
  end if;

  -- Si otro jugador la creó justo ahora, gana la primera: se relee.
  insert into public.weekly_cards (week_start, card_id, chosen_by)
  values (p_week_start, v_card_id, 'auto')
  on conflict (week_start) do nothing;

  select * into v_row from public.weekly_cards where week_start = p_week_start;
  return v_row;
end;
$$;

create or replace function public.admin_set_weekly_card(p_week_start date, p_card_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.weekly_cards;
  v_card record;
  v_updated integer;
begin
  if p_week_start is null or extract(dow from p_week_start) <> 4 then
    raise exception 'La semana tiene que empezar un jueves.';
  end if;
  if p_week_start < public.game_week_start(public.game_day()) then
    raise exception 'Solo se puede cambiar la carta de la semana en curso o de las que vienen.';
  end if;

  -- Bloquea la fila (si existe) para que una entrega simultánea espere o se vea.
  perform 1 from public.weekly_cards where week_start = p_week_start for update;
  if exists (select 1 from public.weekly_claims where week_start = p_week_start) then
    raise exception 'Esa semana ya tiene entregas: no se puede cambiar su carta.';
  end if;

  if p_card_id is null then
    delete from public.weekly_cards where week_start = p_week_start;
    v_row := public.ensure_weekly_card(p_week_start);
    if v_row.card_id is null then
      raise exception 'No hay ninguna carta común o rara visible para elegir.';
    end if;
  else
    select c.id, c.is_active, c.variant_of into v_card from public.cards c where c.id = p_card_id;
    if not found then
      raise exception 'Esa carta no existe.';
    end if;
    if not v_card.is_active then
      raise exception 'Esa carta está oculta.';
    end if;
    if public.is_card_secret(p_card_id) then
      raise exception '%', case when v_card.variant_of is not null then 'Una variante no puede ser la carta de la semana.' else 'Una carta secreta no puede ser la carta de la semana.' end;
    end if;

    insert into public.weekly_cards (week_start, card_id, chosen_by)
    values (p_week_start, p_card_id, 'admin')
    on conflict (week_start) do update
      set card_id = excluded.card_id, chosen_by = 'admin'
      where not exists (select 1 from public.weekly_claims wc where wc.week_start = weekly_cards.week_start);
    get diagnostics v_updated = row_count;
    if v_updated = 0 then
      raise exception 'Esa semana ya tiene entregas: no se puede cambiar su carta.';
    end if;
    select * into v_row from public.weekly_cards where week_start = p_week_start;
  end if;

  return jsonb_build_object(
    'week_start', v_row.week_start,
    'card_id', v_row.card_id,
    'chosen_by', v_row.chosen_by
  );
end;
$$;

create or replace function public.admin_week_overview(p_weeks integer default 6)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_ws date := public.game_week_start(public.game_day());
  v_n integer := least(greatest(coalesce(p_weeks, 6), 1), 26);
  v_eligible boolean;
begin
  select exists (
    select 1 from public.cards c join public.card_sets s on s.id = c.set_id
    where c.is_active and s.is_active and not public.is_card_secret(c.id) and c.rarity in ('comun', 'rara')
  ) into v_eligible;

  return coalesce((
    select jsonb_agg(
      jsonb_build_object(
        'week_start', w.week_start,
        'is_current', w.week_start = v_ws,
        'card', case when wc.card_id is not null then jsonb_build_object(
                  'card_id', c.id, 'slug', c.slug, 'name', c.name, 'rarity', c.rarity,
                  'image_front_url', c.image_front_url) end,
        'chosen_by', wc.chosen_by,
        'claims', (select count(*) from public.weekly_claims cl where cl.week_start = w.week_start),
        'no_card_possible', wc.card_id is null and not v_eligible)
      order by w.week_start)
    from (select v_ws + 7 * i as week_start from generate_series(0, v_n - 1) as i) w
    left join public.weekly_cards wc on wc.week_start = w.week_start
    left join public.cards c on c.id = wc.card_id
  ), '[]'::jsonb);
end;
$$;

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
  where v.variant_of is not null and v.is_active and s.is_active;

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

create or replace function public.forge_cards(p_inputs jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_today date := public.game_day();
  v_inputs jsonb;
  v_used_extra boolean;
  v_w jsonb;
  v_f numeric;
  v_v numeric;
  v_r numeric;
  v_e numeric;
  v_roll numeric;
  v_outcome text;
  v_result uuid;
  v_run uuid := gen_random_uuid();
  v_coins integer := 0;
  v_granted jsonb;
  v_card jsonb;
  v_item record;
  v_cand_total numeric;
  v_pick numeric;
begin
  if v_uid is null then
    raise exception 'Necesitas iniciar sesión.';
  end if;

  -- Una forja a la vez por jugador: lo que sigue ve siempre el estado ya confirmado de la anterior.
  perform pg_advisory_xact_lock(hashtextextended('forge:' || v_uid::text, 0));

  v_inputs := public.forge_validate_inputs(v_uid, p_inputs, true, true);

  if exists (select 1 from public.forge_runs
             where user_id = v_uid and game_day = v_today and used_extra = false) then
    if coalesce((select quantity from public.user_items
                 where user_id = v_uid and item_key = 'forge_token'), 0) < 1 then
      raise exception 'sin_forja_disponible';
    end if;
    perform public.consume_item(v_uid, 'forge_token', 1, 'forge');
    v_used_extra := true;
  else
    v_used_extra := false;
  end if;

  v_w := public.forge_compute_weights(v_inputs);
  v_f := (v_w #>> '{weights,fail}')::numeric;
  v_v := (v_w #>> '{weights,variant}')::numeric;
  v_r := (v_w #>> '{weights,rare}')::numeric;
  v_e := (v_w #>> '{weights,epic}')::numeric;

  if v_v + v_r + v_e = 0 then
    v_outcome := 'fail';
  else
    v_roll := random() * (v_f + v_v + v_r + v_e);
    v_outcome := case when v_roll < v_f then 'fail'
                      when v_roll < v_f + v_v then 'variant'
                      when v_roll < v_f + v_v + v_r then 'rare'
                      else 'epic' end;
  end if;

  if v_outcome = 'variant' then
    select coalesce(sum((c ->> 'weight')::numeric), 0) into v_cand_total from jsonb_array_elements(v_w -> 'candidates') c;
    v_pick := random() * v_cand_total;
    select x.card_id into v_result
    from (
      select (c ->> 'card_id')::uuid as card_id,
             sum((c ->> 'weight')::numeric) over (order by (c ->> 'card_id')) as cum
      from jsonb_array_elements(v_w -> 'candidates') c
    ) x
    where x.cum > v_pick
    order by x.cum
    limit 1;
  elsif v_outcome in ('rare', 'epic') then
    select c.id into v_result
    from public.cards c join public.card_sets s on s.id = c.set_id
    where c.is_active and s.is_active and not public.is_card_secret(c.id)
      and c.rarity = (case v_outcome when 'rare' then 'rara' else 'epica' end)::public.card_rarity
    order by random()
    limit 1;
  end if;

  if v_outcome <> 'fail' and v_result is null then
    v_outcome := 'fail';
  end if;

  -- Se consumen TODAS las cartas puestas (decrease_user_card recorta public_quantity).
  for v_item in
    select (e ->> 'card_id')::uuid as card_id, (e ->> 'quantity')::integer as qty
    from jsonb_array_elements(v_inputs) e order by 1
  loop
    perform public.decrease_user_card(v_uid, v_item.card_id, v_item.qty);
  end loop;

  if v_outcome = 'fail' then
    select coalesce(sum(cv.coins * (e ->> 'quantity')::integer), 0)::integer into v_coins
    from jsonb_array_elements(v_inputs) e
    join public.forge_consolation_values cv on cv.rarity = e ->> 'rarity';
  end if;

  insert into public.forge_runs (id, user_id, game_day, input_cards, outcome, result_card_id, coins_returned, used_extra)
  values (v_run, v_uid, v_today,
          (select jsonb_agg(jsonb_build_object('card_id', e ->> 'card_id', 'quantity', (e ->> 'quantity')::integer,
                                               'rarity', e ->> 'rarity', 'name', e ->> 'name'))
           from jsonb_array_elements(v_inputs) e),
          v_outcome, v_result, v_coins, v_used_extra);

  if v_outcome <> 'fail' then
    v_granted := public.grant_cards_to_user(
      v_uid, jsonb_build_array(jsonb_build_object('card_id', v_result, 'quantity', 1)));
    v_card := v_granted -> 0;
  elsif v_coins > 0 then
    perform public.grant_coins(v_uid, v_coins, 'forge_consolation', 'forge', v_run::text, 'forge:' || v_run::text);
  end if;

  return jsonb_build_object(
    'run_id', v_run,
    'outcome', v_outcome,
    'card', v_card,
    'coins_returned', v_coins,
    'used_extra', v_used_extra,
    'extra_forges_left', coalesce((select quantity from public.user_items
                                   where user_id = v_uid and item_key = 'forge_token'), 0)
  );
end;
$$;

create or replace function public.draw_shop_random_card(p_user_id uuid, p_config jsonb)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_weights jsonb := coalesce(p_config -> 'weights', '{}'::jsonb);
  v_set_ids uuid[] := '{}';
  v_rarity text;
  v_w numeric;
  v_options text[] := '{}';
  v_option_weights numeric[] := '{}';
  v_total numeric := 0;
  v_roll numeric;
  v_cum numeric := 0;
  v_pick text;
  v_card uuid;
  i integer;
begin
  if jsonb_typeof(p_config -> 'set_ids') = 'array' then
    select coalesce(array_agg(e::uuid), '{}') into v_set_ids from jsonb_array_elements_text(p_config -> 'set_ids') e;
  end if;

  -- Solo las rarezas con peso y con al menos una carta elegible (la legendaria también, si el admin le puso peso).
  foreach v_rarity in array array['comun', 'rara', 'epica', 'legendaria'] loop
    v_w := coalesce((v_weights ->> v_rarity)::numeric, 0);
    if v_w > 0 and exists (
      select 1 from public.cards c join public.card_sets s on s.id = c.set_id
      where c.is_active and s.is_active and not public.is_card_secret(c.id)
        and c.rarity = v_rarity::public.card_rarity
        and (cardinality(v_set_ids) = 0 or c.set_id = any (v_set_ids))
    ) then
      v_options := v_options || v_rarity;
      v_option_weights := v_option_weights || v_w;
      v_total := v_total + v_w;
    end if;
  end loop;

  if v_total <= 0 then
    raise exception 'No hay cartas disponibles para esta carta misteriosa.';
  end if;

  v_roll := random() * v_total;
  v_pick := v_options[array_length(v_options, 1)];
  for i in 1..array_length(v_options, 1) loop
    v_cum := v_cum + v_option_weights[i];
    if v_roll < v_cum then
      v_pick := v_options[i];
      exit;
    end if;
  end loop;

  select c.id into v_card
  from public.cards c join public.card_sets s on s.id = c.set_id
  where c.is_active and s.is_active and not public.is_card_secret(c.id)
    and c.rarity = v_pick::public.card_rarity
    and (cardinality(v_set_ids) = 0 or c.set_id = any (v_set_ids))
  order by random()
  limit 1;

  return v_card;
end;
$$;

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

-- ----------------------------------------------------------------------------
-- Anillos de progreso: lo que el jugador ve de cada expansión. Se calcula aquí, en el servidor.
-- ----------------------------------------------------------------------------
create or replace function public.player_collection_progress()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_result jsonb;
begin
  if v_uid is null then
    raise exception 'Necesitas iniciar sesión.';
  end if;

  with mine as (
    select uc.card_id from public.user_cards uc where uc.user_id = v_uid and uc.quantity > 0
  ), per_set as (
    select c.set_id,
           count(*) filter (where m.card_id is not null) as have,
           -- Las que no son secretas, más las secretas que el jugador ya tiene (una secreta conseguida suma 1 y 1).
           count(*) filter (where m.card_id is not null or not public.is_card_secret(c.id)) as total
    from public.cards c
    left join mine m on m.card_id = c.id
    where c.is_active
    group by c.set_id
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'set_id', s.id, 'slug', s.slug, 'name', s.name, 'have', p.have, 'total', p.total)
         order by s.released_at nulls last, s.name, s.id), '[]'::jsonb)
    into v_result
  from per_set p
  join public.card_sets s on s.id = p.set_id
  where p.total > 0
    -- Un grupo especial no muestra el anillo mientras el jugador tenga 0 cartas de él.
    and not (s.hide_progress_until_owned and p.have = 0);

  return v_result;
end;
$$;

revoke execute on function public.player_collection_progress() from public, anon, authenticated;
grant execute on function public.player_collection_progress() to authenticated, service_role;

-- ----------------------------------------------------------------------------
-- Autoverificación: si algo falla, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  v_n integer;
  f text;
begin
  -- Columnas nuevas, no nulas y en false por defecto.
  select count(*) into v_n from information_schema.columns
  where table_schema = 'public' and is_nullable = 'NO' and column_default = 'false'
    and ((table_name = 'cards' and column_name = 'is_secret') or (table_name = 'card_sets' and column_name = 'hide_progress_until_owned'));
  if v_n <> 2 then
    raise exception 'Faltan cards.is_secret o card_sets.hide_progress_until_owned (no nulas, false por defecto). Se deshace todo.';
  end if;
  if exists (select 1 from public.cards where is_secret) or exists (select 1 from public.card_sets where hide_progress_until_owned) then
    raise exception 'Alguna carta o expansión quedó marcada sin que nadie la marque. Se deshace todo.';
  end if;

  -- Funciones nuevas: EXECUTE solo para authenticated y service_role; nada para anon ni PUBLIC; SECURITY DEFINER.
  foreach f in array array['public.is_card_secret(uuid)', 'public.player_collection_progress()'] loop
    if has_function_privilege('anon', f, 'execute')
       or not has_function_privilege('authenticated', f, 'execute')
       or not has_function_privilege('service_role', f, 'execute') then
      raise exception '% no quedó para authenticated y service_role (y cerrada a anon). Se deshace todo.', f;
    end if;
    if exists (select 1 from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
               where p.oid = f::regprocedure and a.grantee = 0 and a.privilege_type = 'EXECUTE')
       or not (select prosecdef from pg_proc where oid = f::regprocedure) then
      raise exception '% tiene EXECUTE para PUBLIC o no es SECURITY DEFINER. Se deshace todo.', f;
    end if;
  end loop;

  -- Las funciones reemplazadas conservan permisos, search_path y tipo (volatilidad, SECURITY DEFINER).
  select count(*) into v_n from _secretas_antes;
  if v_n < 8 then
    raise exception 'La foto previa de las funciones a reemplazar tiene % filas (se esperaban 8 o más). Se deshace todo.', v_n;
  end if;
  if exists (
    select 1
    from _secretas_antes a
    left join (select p.oid::regprocedure::text as firma, p.proacl::text as acl, p.proconfig::text as config,
                      p.prosecdef, p.provolatile
               from pg_proc p where p.pronamespace = 'public'::regnamespace) d on d.firma = a.firma
    where d.firma is null or d.acl is distinct from a.acl or d.config is distinct from a.config
       or d.prosecdef is distinct from a.prosecdef or d.provolatile is distinct from a.provolatile
  ) then
    raise exception 'Alguna función reemplazada cambió de permisos, search_path o tipo. Se deshace todo.';
  end if;
  -- Ninguna función reemplazada quedó abierta a anon ni a PUBLIC.
  if exists (
    select 1 from pg_proc p
    where p.pronamespace = 'public'::regnamespace and p.proname = any (array['create_trade', 'ensure_weekly_card', 'admin_set_weekly_card', 'admin_week_overview', 'forge_compute_weights', 'forge_cards', 'draw_shop_random_card', 'draw_default_season_prize_card'])
      and (has_function_privilege('anon', p.oid, 'execute')
           or exists (select 1 from aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a where a.grantee = 0 and a.privilege_type = 'EXECUTE'))
  ) then
    raise exception 'Una función reemplazada quedó abierta a anon o a PUBLIC. Se deshace todo.';
  end if;

  -- La regla central: con una carta sin marcar ni variante da false; con variante o is_secret da true.
  if public.is_card_secret(gen_random_uuid()) then
    raise exception 'is_card_secret devolvió true para una carta que no existe. Se deshace todo.';
  end if;
end
$verificar$;

-- Toda columna que apunta a usuarios declara su ON DELETE (CASCADE o SET NULL).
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
