-- ============================================================================
-- ROLLBACK de las cartas secretas (migración 20261029000000_secret_cards).
--
-- Deja la base como estaba antes de esa migración: devuelve a las ocho funciones su definición anterior, borra las dos
-- funciones nuevas (is_card_secret y player_collection_progress) y borra las dos columnas nuevas (cards.is_secret y
-- card_sets.hide_progress_until_owned). Se pierden las marcas «Secreta» y «Ocultar el anillo» que se hubieran puesto.
-- Se puede correr más de una vez. OJO: la pantalla de la Colección (anillos) y el admin usan esas columnas y funciones:
-- antes de correr esto hay que volver también al código anterior (rama sin esta pieza), o fallarán.
-- Las definiciones de abajo son las vigentes antes de la migración (copiadas tal cual de las migraciones anteriores).
-- ============================================================================

begin;

-- create_trade: definición anterior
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

      -- Una carta variante (variant_of no nulo) nunca se puede pedir: solo se puede ofrecer. Va
      -- ANTES de mirar si existe o si la otra persona la tiene, para que el error sea el mismo
      -- tenga o no tenga esa carta (así no se averigua qué variantes tiene nadie).
      if exists (select 1 from public.cards where id = v_card_id and variant_of is not null) then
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

-- ensure_weekly_card: definición anterior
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
    and c.variant_of is null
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

-- admin_set_weekly_card: definición anterior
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
    if v_card.variant_of is not null then
      raise exception 'Una variante no puede ser la carta de la semana.';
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

-- admin_week_overview: definición anterior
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
    where c.is_active and s.is_active and c.variant_of is null and c.rarity in ('comun', 'rara')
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

-- forge_compute_weights: definición anterior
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
                 where c.is_active and s.is_active and c.variant_of is null and c.rarity = 'rara'),
         exists (select 1 from public.cards c join public.card_sets s on s.id = c.set_id
                 where c.is_active and s.is_active and c.variant_of is null and c.rarity = 'epica')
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

-- forge_cards: definición anterior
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
    where c.is_active and s.is_active and c.variant_of is null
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

-- draw_shop_random_card: definición anterior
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
      where c.is_active and s.is_active and c.variant_of is null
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
  where c.is_active and s.is_active and c.variant_of is null
    and c.rarity = v_pick::public.card_rarity
    and (cardinality(v_set_ids) = 0 or c.set_id = any (v_set_ids))
  order by random()
  limit 1;

  return v_card;
end;
$$;

-- draw_default_season_prize_card: definición anterior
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
        or (p_group = 'alta' and c.rarity <> 'legendaria' and (c.rarity = 'epica' or c.variant_of is not null))
        or (p_group = 'rara' and c.rarity = 'rara' and c.variant_of is null)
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

-- Primero se quitan las funciones nuevas y luego las columnas (las definiciones anteriores ya no las usan).
drop function if exists public.player_collection_progress();
drop function if exists public.is_card_secret(uuid);

alter table public.cards drop column if exists is_secret;
alter table public.card_sets drop column if exists hide_progress_until_owned;

commit;
