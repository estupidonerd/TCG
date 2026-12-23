-- ============================================================================
-- MEDALLAS (1.3.B): reglas de historial, evaluación en diferido y familias nuevas.
--
--   Reglas nuevas (todas con un valor por nivel): forge_successes, forge_failures, streak_best, season_rank (rank),
--   packs_opened, trade_partners, gift_recipients, coins_earned, shop_purchases y daily_completed. card_count admite
--   además «rarity».
--   evaluate_my_medals()      revisa las reglas automáticas del jugador que llama y otorga lo que falte (como mucho cada
--                             5 minutos). Así NO se engancha nada a la forja, la racha, las temporadas, los intercambios
--                             ni la tienda.
--   medal_player_state        sobres abiertos y última revisión de cada jugador. Nadie la lee desde el navegador.
--   open_pack_for_user        suma 1 al contador por sobre abierto. El sorteo no cambia.
--   game_settings.medals_count_since  las reglas que cuentan historial ignoran lo anterior (vacía: cuenta todo).
--   coin_reasons.counts_for_medals    qué motivos cuentan para coins_earned.
--
-- No otorga ninguna medalla al correr. Rollback: supabase/rollback/medallas_reglas_rollback.sql.
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase (primero en el proyecto de pruebas).
-- ============================================================================

begin;

create temp table _reglas_otorgadas on commit drop as select * from public.user_medals;

-- ----------------------------------------------------------------------------
-- DATOS NUEVOS
-- ----------------------------------------------------------------------------
create table public.medal_player_state (
  user_id uuid primary key references auth.users (id) on delete cascade,
  packs_opened integer not null default 0 constraint medal_player_state_packs check (packs_opened >= 0),
  evaluated_at timestamptz
);
comment on table public.medal_player_state is
  'Por jugador, para las medallas: sobres abiertos (lo suma open_pack_for_user) y cuándo se revisaron por última vez (evaluate_my_medals).';

alter table public.medal_player_state enable row level security;
revoke all on table public.medal_player_state from public, anon, authenticated;
grant all on table public.medal_player_state to service_role;

alter table public.game_settings add column medals_count_since timestamptz;
comment on column public.game_settings.medals_count_since is
  'Las medallas que cuentan historial (forjas, intercambios, monedas, compras, retos y temporadas) ignoran lo anterior. Vacía: cuenta todo.';

alter table public.coin_reasons add column counts_for_medals boolean not null default false;
comment on column public.coin_reasons.counts_for_medals is 'Si las monedas ganadas con este motivo cuentan para la regla coins_earned.';
update public.coin_reasons set counts_for_medals = true
where reason in ('daily_correct', 'daily_perfect', 'weekly_streak_bonus', 'forge_consolation', 'medal');

-- ----------------------------------------------------------------------------
-- LA CIFRA DE CADA REGLA DE HISTORIAL
-- ----------------------------------------------------------------------------
create or replace function public.medal_metric(p_user_id uuid, p_type text)
returns integer
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_since timestamptz;
  v_n bigint;
begin
  select coalesce(medals_count_since, '-infinity'::timestamptz) into v_since from public.game_settings where id = true;
  v_since := coalesce(v_since, '-infinity'::timestamptz);

  if p_type = 'forge_successes' then
    select count(*) into v_n from public.forge_runs
    where user_id = p_user_id and outcome <> 'fail' and created_at >= v_since;
  elsif p_type = 'forge_failures' then
    -- La forja segura no cuenta, ni siquiera si terminó sin carta.
    select count(*) into v_n from public.forge_runs r
    where r.user_id = p_user_id and r.outcome = 'fail' and r.created_at >= v_since
      and not exists (select 1 from public.forge_items f where f.id = r.item_id and f.mode = 'safe');
  elsif p_type = 'streak_best' then
    -- La misma cuenta de get_my_week: días seguidos completados o cubiertos con escudo. Sin fecha de inicio.
    with good as (
      select a.day from public.daily_attempts a where a.user_id = p_user_id and a.completed_at is not null
      union
      select s.day from public.shield_uses s where s.user_id = p_user_id
    ), grp as (
      select day, day - (row_number() over (order by day))::integer as g from good
    )
    select coalesce(max(x.n), 0) into v_n from (select count(*) as n from grp group by g) x;
  elsif p_type = 'season_rank' then
    -- El mejor puesto en una temporada ya ANUNCIADA (antes, la medalla revelaría el ganador). Nulo: ninguno.
    select min(t.final_rank) into v_n
    from public.season_user_totals t join public.seasons s on s.id = t.season_id
    where t.user_id = p_user_id and t.final_rank is not null and s.announced_at is not null and s.closed_at >= v_since;
    return v_n;
  elsif p_type = 'packs_opened' then
    select packs_opened into v_n from public.medal_player_state where user_id = p_user_id;
  elsif p_type = 'trade_partners' then
    select count(distinct case when t.sender_id = p_user_id then t.receiver_id else t.sender_id end) into v_n
    from public.trades t
    where t.status = 'aceptado' and (t.sender_id = p_user_id or t.receiver_id = p_user_id) and t.resolved_at >= v_since;
  elsif p_type = 'gift_recipients' then
    -- Regalo: un intercambio que propuso, aceptado, en el que no pidió ninguna carta.
    select count(distinct t.receiver_id) into v_n
    from public.trades t
    where t.status = 'aceptado' and t.sender_id = p_user_id and t.resolved_at >= v_since
      and not exists (select 1 from public.trade_items ti where ti.trade_id = t.id and ti.user_id is distinct from p_user_id);
  elsif p_type = 'coins_earned' then
    select sum(l.amount) into v_n
    from public.coin_ledger l join public.coin_reasons cr on cr.reason = l.reason and cr.counts_for_medals
    where l.user_id = p_user_id and l.amount > 0 and l.created_at >= v_since;
  elsif p_type = 'shop_purchases' then
    select count(*) into v_n from public.shop_purchases where user_id = p_user_id and created_at >= v_since;
  elsif p_type = 'daily_completed' then
    select count(*) into v_n from public.daily_attempts
    where user_id = p_user_id and completed_at is not null and completed_at >= v_since;
  else
    return null;
  end if;
  return least(coalesce(v_n, 0), 2147483647)::integer;
end;
$$;

create or replace function public.medal_metric_meets(p_metric integer, p_rule jsonb)
returns boolean
language sql
immutable
security definer
set search_path = public
as $$
  select coalesce(case when p_rule ->> 'type' = 'season_rank' then p_metric <= (p_rule ->> 'rank')::integer
                       else p_metric >= (p_rule ->> 'threshold')::integer end, false);
$$;

-- ----------------------------------------------------------------------------
-- LAS REGLAS (las de 1.3, con los tipos nuevos)
-- ----------------------------------------------------------------------------
-- Las cuatro de antes, sumando los tipos nuevos; lo que ya hacían no cambia.
create or replace function public.medal_rule_trigger(p_type text)
returns text
language sql
immutable
security definer
set search_path = public
as $$
  select case p_type
           when 'card_count' then 'collection'
           when 'specific_cards' then 'collection'
           when 'time_window' then 'on_demand'
           else case when p_type in ('forge_successes', 'forge_failures', 'streak_best', 'season_rank', 'packs_opened', 'trade_partners', 'gift_recipients', 'coins_earned', 'shop_purchases', 'daily_completed')
                     then 'history' else 'none' end
         end;
$$;

create or replace function public.medal_rule_level_field(p_type text)
returns text
language sql
immutable
security definer
set search_path = public
as $$
  select case
           when p_type = 'season_rank' then 'rank'
           when p_type in ('card_count', 'forge_successes', 'forge_failures', 'streak_best', 'packs_opened', 'trade_partners', 'gift_recipients', 'coins_earned', 'shop_purchases', 'daily_completed')
             then 'threshold'
         end;
$$;

create or replace function public.medal_rule_valid(p_rule jsonb)
returns boolean
language plpgsql
immutable
security definer
set search_path = public
as $$
declare
  v_type text;
  v_start text;
  v_end text;
  v_d1 date;
  v_d2 date;
  v_ids jsonb;
  v_n integer;
begin
  if p_rule is null or jsonb_typeof(p_rule) <> 'object' then
    return false;
  end if;
  v_type := p_rule ->> 'type';

  if v_type = 'card_count' or v_type in ('forge_successes', 'forge_failures', 'streak_best', 'packs_opened', 'trade_partners', 'gift_recipients', 'coins_earned', 'shop_purchases', 'daily_completed') then
    -- coalesce: con el umbral ausente las comparaciones dan nulo, y un nulo nunca debe pasar por una regla válida.
    -- card_count admite además «rarity» (nulo o ausente: cualquier rareza).
    return coalesce(
      jsonb_typeof(p_rule -> 'threshold') = 'number'
      and (p_rule ->> 'threshold') ~ '^[0-9]{1,6}$'
      and (p_rule ->> 'threshold')::integer >= 1
      and (v_type <> 'card_count' or not (p_rule ? 'rarity') or jsonb_typeof(p_rule -> 'rarity') = 'null'
           or (p_rule ->> 'rarity') in ('comun', 'rara', 'epica', 'legendaria')),
      false);
  elsif v_type = 'season_rank' then
    return coalesce(
      jsonb_typeof(p_rule -> 'rank') = 'number'
      and (p_rule ->> 'rank') ~ '^[0-9]{1,6}$'
      and (p_rule ->> 'rank')::integer >= 1,
      false);
  elsif v_type = 'time_window' then
    v_start := case when jsonb_typeof(p_rule -> 'start') = 'string' then p_rule ->> 'start' else null end;
    v_end := case when jsonb_typeof(p_rule -> 'end') = 'string' then p_rule ->> 'end' else null end;
    -- Un extremo ausente o nulo no tiene límite; si viene, tiene que ser una fecha AAAA-MM-DD válida.
    if p_rule ? 'start' and jsonb_typeof(p_rule -> 'start') not in ('string', 'null') then return false; end if;
    if p_rule ? 'end' and jsonb_typeof(p_rule -> 'end') not in ('string', 'null') then return false; end if;
    if v_start is not null then
      if v_start !~ '^\d{4}-\d{2}-\d{2}$' then return false; end if;
      v_d1 := v_start::date;
    end if;
    if v_end is not null then
      if v_end !~ '^\d{4}-\d{2}-\d{2}$' then return false; end if;
      v_d2 := v_end::date;
    end if;
    return v_d1 is null or v_d2 is null or v_d1 <= v_d2;

  elsif v_type = 'specific_cards' then
    v_ids := p_rule -> 'card_ids';
    if jsonb_typeof(v_ids) is distinct from 'array' then return false; end if;
    v_n := jsonb_array_length(v_ids);
    if v_n < 1 or v_n > 200 then return false; end if;
    -- Todos son textos con forma de uuid y no se repiten.
    if exists (select 1 from jsonb_array_elements(v_ids) e where jsonb_typeof(e) <> 'string') then return false; end if;
    if (select count(distinct (e #>> '{}')::uuid) from jsonb_array_elements(v_ids) e) <> v_n then return false; end if;
    return true;
  end if;

  return false;
exception when others then
  return false;
end;
$$;

create or replace function public.medal_rule_met(p_user_id uuid, p_rule jsonb)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_type text;
  v_start text;
  v_end text;
  v_created timestamptz;
begin
  if p_user_id is null or not public.medal_rule_valid(p_rule) then
    return false;
  end if;
  v_type := p_rule ->> 'type';

  if v_type = 'card_count' and (p_rule ->> 'rarity') is not null then
    return (select count(*) from public.user_cards uc join public.cards c on c.id = uc.card_id
            where uc.user_id = p_user_id and uc.quantity > 0 and c.rarity::text = p_rule ->> 'rarity')
           >= (p_rule ->> 'threshold')::integer;
  elsif v_type = 'card_count' then
    return (select count(*) from public.user_cards uc where uc.user_id = p_user_id and uc.quantity > 0)
           >= (p_rule ->> 'threshold')::integer;

  elsif v_type = 'specific_cards' then
    return not exists (
      select 1
      from jsonb_array_elements_text(p_rule -> 'card_ids') e (card_id)
      where not exists (
        select 1 from public.user_cards uc
        where uc.user_id = p_user_id and uc.card_id = e.card_id::uuid and uc.quantity > 0
      )
    );

  elsif v_type = 'time_window' then
    select p.created_at into v_created from public.profiles p where p.id = p_user_id;
    if v_created is null then return false; end if;
    v_start := case when jsonb_typeof(p_rule -> 'start') = 'string' then p_rule ->> 'start' else null end;
    v_end := case when jsonb_typeof(p_rule -> 'end') = 'string' then p_rule ->> 'end' else null end;
    -- Inicio: desde las 00:00 de Colombia de ese día. Fin: el día completo, hasta las 23:59:59 de Colombia.
    if v_start is not null and v_created < (v_start::date::timestamp at time zone 'America/Bogota') then
      return false;
    end if;
    if v_end is not null and v_created >= ((v_end::date + 1)::timestamp at time zone 'America/Bogota') then
      return false;
    end if;
    return true;
  elsif public.medal_rule_trigger(v_type) = 'history' then
    return public.medal_metric_meets(public.medal_metric(p_user_id, v_type), p_rule);
  end if;

  return false;
end;
$$;

-- ----------------------------------------------------------------------------
-- EVALUACIÓN EN DIFERIDO (la pide la app al entrar y al abrir /medallas)
-- ----------------------------------------------------------------------------
create or replace function public.evaluate_my_medals()
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_total integer := 0;
  v_cache jsonb := '{}'::jsonb;
  v_type text;
  v_met boolean;
  v_medal record;
begin
  if v_uid is null then
    raise exception 'Necesitas iniciar sesión.';
  end if;

  begin
    -- Como mucho cada 5 minutos por jugador. (Una marca en el futuro solo pasa si se movió el reloj de Pruebas.)
    insert into public.medal_player_state as s (user_id, evaluated_at) values (v_uid, public.game_now())
    on conflict (user_id) do update set evaluated_at = excluded.evaluated_at
    where s.evaluated_at is null or s.evaluated_at <= public.game_now() - interval '5 minutes' or s.evaluated_at > public.game_now();
    if not found then
      return 0;
    end if;

    for v_medal in
      select m.id, m.auto_rule
      from public.medals m
      where m.is_active and m.is_automatic
        and public.medal_rule_trigger(m.auto_rule ->> 'type') in ('history', 'collection')
        and not exists (select 1 from public.user_medals um where um.user_id = v_uid and um.medal_id = m.id)
      order by m.sort_order, m.family_id, m.level_order, m.id
    loop
      -- Cada medalla por separado: si una falla, se deshace solo esa y se sigue.
      begin
        v_type := v_medal.auto_rule ->> 'type';
        if public.medal_rule_trigger(v_type) = 'history' then
          -- Cada cifra se calcula una sola vez aunque la pidan varios niveles.
          if not v_cache ? v_type then
            v_cache := v_cache || jsonb_build_object(v_type, public.medal_metric(v_uid, v_type));
          end if;
          v_met := public.medal_rule_valid(v_medal.auto_rule)
                   and public.medal_metric_meets((v_cache ->> v_type)::integer, v_medal.auto_rule);
        else
          v_met := public.medal_rule_met(v_uid, v_medal.auto_rule);
        end if;
        if v_met and public.award_medal(v_uid, v_medal.id, null) then
          v_total := v_total + 1;
        end if;
      exception when others then
        raise warning 'evaluate_my_medals: no se pudo revisar la medalla % de %: %', v_medal.id, v_uid, sqlerrm;
      end;
    end loop;
  exception when others then
    raise warning 'evaluate_my_medals: no se pudieron revisar las medallas de %: %', v_uid, sqlerrm;
    return 0;
  end;
  return v_total;
end;
$$;

-- Pone en 0 los sobres abiertos de todas las cuentas (la usará el reinicio del juego, 2.15).
create or replace function public.admin_reset_packs_opened()
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_n integer;
begin
  update public.medal_player_state set packs_opened = 0 where packs_opened <> 0;
  get diagnostics v_n = row_count;
  return v_n;
end;
$$;

-- ----------------------------------------------------------------------------
-- CONTADOR DE SOBRES: la función de 1.3, sin cambiar el sorteo.
-- ----------------------------------------------------------------------------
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

  -- Sobres abiertos (medallas): uno por sobre, en la misma transacción. Va ANTES de tocar user_cards para tomar los
  -- bloqueos en el mismo orden que evaluate_my_medals.
  insert into public.medal_player_state as s (user_id, packs_opened) values (p_user_id, 1)
  on conflict (user_id) do update set packs_opened = s.packs_opened + 1;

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

-- ----------------------------------------------------------------------------
-- PERMISOS
-- ----------------------------------------------------------------------------
revoke execute on function public.medal_metric(uuid, text) from public, anon, authenticated;
revoke execute on function public.medal_metric_meets(integer, jsonb) from public, anon, authenticated;
revoke execute on function public.admin_reset_packs_opened() from public, anon, authenticated;
revoke execute on function public.evaluate_my_medals() from public, anon, authenticated;

grant execute on function public.medal_metric(uuid, text) to service_role;
grant execute on function public.medal_metric_meets(integer, jsonb) to service_role;
grant execute on function public.admin_reset_packs_opened() to service_role;
grant execute on function public.evaluate_my_medals() to authenticated, service_role;

-- ----------------------------------------------------------------------------
-- FAMILIAS NUEVAS (sin títulos ni ícono: los pone el admin). Si ya hay una con ese nombre, no se toca.
-- ----------------------------------------------------------------------------
do $semilla$
declare
  v_familia jsonb;
begin
  for v_familia in select f from unnest(array[
    '{"name": "Forjador", "rule_type": "forge_successes", "rule_params": {}, "is_active": true, "sort_order": 100, "levels": [{"value": 1, "description": "Forjaste tu primera carta."}, {"value": 10, "description": "Lograste 10 forjas exitosas."}, {"value": 20, "description": "Lograste 20 forjas exitosas."}, {"value": 50, "description": "Lograste 50 forjas exitosas."}, {"value": 100, "description": "Lograste 100 forjas exitosas."}, {"value": 200, "description": "Lograste 200 forjas exitosas."}, {"value": 500, "description": "Lograste 500 forjas exitosas."}, {"value": 1000, "description": "Lograste 1000 forjas exitosas."}]}'::jsonb,
    '{"name": "Racha", "rule_type": "streak_best", "rule_params": {}, "is_active": true, "sort_order": 110, "levels": [{"value": 100, "description": "Llegaste a una racha de 100 días."}, {"value": 200, "description": "Llegaste a una racha de 200 días."}, {"value": 500, "description": "Llegaste a una racha de 500 días."}, {"value": 1000, "description": "Llegaste a una racha de 1000 días."}]}'::jsonb,
    '{"name": "Campeón de temporada", "rule_type": "season_rank", "rule_params": {}, "is_active": true, "sort_order": 120, "levels": [{"value": 1, "description": "Terminaste una temporada en el primer puesto."}]}'::jsonb,
    '{"name": "Sobreadicto", "rule_type": "packs_opened", "rule_params": {}, "is_active": true, "sort_order": 130, "levels": [{"value": 10, "description": "Abriste 10 sobres."}, {"value": 50, "description": "Abriste 50 sobres."}, {"value": 100, "description": "Abriste 100 sobres."}, {"value": 250, "description": "Abriste 250 sobres."}, {"value": 500, "description": "Abriste 500 sobres."}, {"value": 1000, "description": "Abriste 1000 sobres."}]}'::jsonb,
    '{"name": "Trueque", "rule_type": "trade_partners", "rule_params": {}, "is_active": true, "sort_order": 140, "levels": [{"value": 10, "description": "Intercambiaste cartas con 10 jugadores distintos."}, {"value": 25, "description": "Intercambiaste cartas con 25 jugadores distintos."}, {"value": 50, "description": "Intercambiaste cartas con 50 jugadores distintos."}, {"value": 100, "description": "Intercambiaste cartas con 100 jugadores distintos."}]}'::jsonb,
    '{"name": "Samaritano", "rule_type": "gift_recipients", "rule_params": {}, "is_active": true, "sort_order": 150, "levels": [{"value": 10, "description": "Les regalaste cartas a 10 jugadores distintos."}, {"value": 25, "description": "Les regalaste cartas a 25 jugadores distintos."}, {"value": 50, "description": "Les regalaste cartas a 50 jugadores distintos."}, {"value": 100, "description": "Les regalaste cartas a 100 jugadores distintos."}]}'::jsonb,
    '{"name": "Dragón", "rule_type": "coins_earned", "rule_params": {}, "is_active": true, "sort_order": 160, "levels": [{"value": 1000, "description": "Ganaste 1000 monedas."}, {"value": 5000, "description": "Ganaste 5000 monedas."}, {"value": 10000, "description": "Ganaste 10000 monedas."}, {"value": 25000, "description": "Ganaste 25000 monedas."}, {"value": 50000, "description": "Ganaste 50000 monedas."}]}'::jsonb,
    '{"name": "Mercader", "rule_type": "shop_purchases", "rule_params": {}, "is_active": true, "sort_order": 170, "levels": [{"value": 1, "description": "Hiciste tu primera compra en la tienda."}, {"value": 10, "description": "Hiciste 10 compras en la tienda."}, {"value": 50, "description": "Hiciste 50 compras en la tienda."}]}'::jsonb,
    '{"name": "Cazaleyendas", "rule_type": "card_count", "rule_params": {"rarity": "legendaria"}, "is_active": true, "sort_order": 180, "levels": [{"value": 10, "description": "Conseguiste 10 cartas legendarias distintas."}, {"value": 20, "description": "Conseguiste 20 cartas legendarias distintas."}, {"value": 50, "description": "Conseguiste 50 cartas legendarias distintas."}]}'::jsonb,
    '{"name": "Sabiondo", "rule_type": "daily_completed", "rule_params": {}, "is_active": true, "sort_order": 190, "levels": [{"value": 25, "description": "Completaste 25 retos diarios."}, {"value": 50, "description": "Completaste 50 retos diarios."}, {"value": 100, "description": "Completaste 100 retos diarios."}, {"value": 200, "description": "Completaste 200 retos diarios."}, {"value": 500, "description": "Completaste 500 retos diarios."}, {"value": 1000, "description": "Completaste 1000 retos diarios."}]}'::jsonb,
    '{"name": "Destructor", "rule_type": "forge_failures", "rule_params": {}, "is_active": true, "sort_order": 200, "levels": [{"value": 1, "description": "Fallaste tu primera forja."}, {"value": 10, "description": "Fallaste 10 forjas."}, {"value": 25, "description": "Fallaste 25 forjas."}, {"value": 50, "description": "Fallaste 50 forjas."}, {"value": 100, "description": "Fallaste 100 forjas."}]}'::jsonb
  ]) f loop
    if not exists (select 1 from public.medal_families where lower(name) = lower(v_familia ->> 'name')) then
      perform public.admin_save_medal_family(null, v_familia);
    end if;
  end loop;
end
$semilla$;

-- ----------------------------------------------------------------------------
-- VERIFICACIÓN (si algo falla se deshace todo)
-- ----------------------------------------------------------------------------
do $verificar$
declare
  f text;
  v_internas text[] := array['public.medal_metric(uuid, text)', 'public.medal_metric_meets(integer, jsonb)',
    'public.admin_reset_packs_opened()', 'public.medal_rule_trigger(text)', 'public.medal_rule_valid(jsonb)',
    'public.medal_rule_met(uuid, jsonb)', 'public.medal_rule_level_field(text)', 'public.open_pack_for_user(uuid, uuid)'];
  v_def text;
begin
  foreach f in array v_internas loop
    if has_function_privilege('anon', f, 'execute') or has_function_privilege('authenticated', f, 'execute')
       or not has_function_privilege('service_role', f, 'execute') then
      raise exception '% tiene que ser solo de service_role. Se deshace todo.', f;
    end if;
  end loop;
  f := 'public.evaluate_my_medals()';
  if has_function_privilege('anon', f, 'execute') or not has_function_privilege('authenticated', f, 'execute') then
    raise exception 'evaluate_my_medals tiene que ser de authenticated y nunca de anon. Se deshace todo.';
  end if;
  if exists (select 1 from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
             where p.pronamespace = 'public'::regnamespace and x.grantee = 0 and x.privilege_type = 'EXECUTE'
               and p.proname in ('medal_metric', 'medal_metric_meets', 'evaluate_my_medals', 'admin_reset_packs_opened',
                                 'medal_rule_trigger', 'medal_rule_valid', 'medal_rule_met', 'medal_rule_level_field', 'open_pack_for_user')) then
    raise exception 'Una función de medallas tiene EXECUTE para PUBLIC. Se deshace todo.';
  end if;
  if not (select relrowsecurity from pg_class where oid = 'public.medal_player_state'::regclass)
     or has_table_privilege('anon', 'public.medal_player_state', 'select')
     or has_table_privilege('authenticated', 'public.medal_player_state', 'select')
     or has_table_privilege('authenticated', 'public.medal_player_state', 'update') then
    raise exception 'medal_player_state no quedó cerrada. Se deshace todo.';
  end if;
  v_def := pg_get_functiondef('public.open_pack_for_user(uuid, uuid)'::regprocedure);
  if (length(v_def) - length(replace(v_def, 'not c.is_medal_reward', ''))) / length('not c.is_medal_reward') <> 3
     or position('evaluate_collection_medals' in v_def) = 0
     or position('order by -ln(1 - random())' in v_def) = 0
     or position('medal_player_state' in v_def) = 0 then
    raise exception 'open_pack_for_user no quedó como debe. Se deshace todo.';
  end if;
  if exists (select * from _reglas_otorgadas except select * from public.user_medals)
     or exists (select * from public.user_medals except select * from _reglas_otorgadas) then
    raise exception 'Cambiaron las medallas otorgadas. Se deshace todo.';
  end if;
end
$verificar$;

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

notify pgrst, 'reload schema';
