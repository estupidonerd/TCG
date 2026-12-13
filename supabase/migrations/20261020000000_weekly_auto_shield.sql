-- ============================================================================
-- ESCUDO AUTOMÁTICO (2.7, corrección): los escudos de racha se usan SOLOS.
--
-- Antes (20261019000000_weekly_streak) el jugador tenía que ir a «Usar escudo» sobre un día
-- perdido. Ahora, si perdió un día y tiene un escudo, se usa sin que haga nada. Como no hay un
-- reloj que corra a medianoche, el escudo se aplica la próxima vez que el jugador interactúa:
-- al abrir la semana (get_my_week) y al completar el reto diario (el trigger). El resultado es el
-- mismo que si se hubiera usado al terminar el día.
--
--   Reglas:
--     * Cubre los días PERDIDOS (ya pasaron, sin reto completado ni escudo) de la semana
--       en curso y de la anterior (así, quien pierde el último día de una semana y vuelve al
--       día siguiente todavía lo salva), del más viejo al más nuevo, mientras queden escudos.
--     * Nunca cubre hoy ni el futuro, ni días anteriores al primer reto que el jugador
--       completó (un jugador nuevo no gasta escudos en días en que aún no jugaba).
--     * Cubrir el último día pendiente puede completar la semana: la entrega ocurre como
--       siempre (settle_week_if_complete).
--     * Nunca lanza un error: si algo falla se deshace todo lo del escudo, se deja un aviso
--       (WARNING) y se reintenta en la siguiente interacción. No bloquea el reto diario.
--
--   Qué cambia:
--     * NUEVA apply_auto_shields(p_user_id)  interna (EXECUTE solo service_role).
--     * weekly_settle_on_daily_completed() y get_my_week() se reemplazan (CREATE OR REPLACE) con
--       el mismo cuerpo más UNA llamada a apply_auto_shields antes de la entrega.
--     * use_shield(date) se ELIMINA: ya no hay botón. (Solo existía en Pruebas.)
--     * Los permisos de lo que se reemplaza se repiten explícitos.
--   No toca tablas ni columnas, ni create_trade, open_pack_for_user, redeem_code ni el reto diario.
--
-- Hora: usa game_now() (por game_day()), nunca now().
--
-- Rollback: supabase/rollback/racha_semana_escudo_automatico_rollback.sql (vuelve al escudo manual).
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase (primero en Pruebas).
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- Cubre con escudos los días perdidos del jugador. Devuelve cuántos cubrió.
-- ----------------------------------------------------------------------------
create or replace function public.apply_auto_shields(p_user_id uuid)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_today date := public.game_day();
  v_first date;
  v_from date;
  v_day date;
  v_left integer;
  v_i integer;
  v_inserted integer;
  v_covered integer := 0;
begin
  if p_user_id is null then
    return 0;
  end if;

  -- Todo lo de aquí es una sola unidad: si algo falla, no queda nada a medias.
  begin
    -- Un jugador a la vez: dos aperturas simultáneas no gastan dos escudos por el mismo día.
    perform pg_advisory_xact_lock(hashtextextended('shield:' || p_user_id::text, 0));

    select coalesce((select quantity from public.user_items
                     where user_id = p_user_id and item_key = 'shield'), 0)
      into v_left;
    if v_left < 1 then
      return 0;
    end if;

    -- Un jugador que nunca completó un reto no tiene nada que proteger.
    select min(day) into v_first
    from public.daily_attempts where user_id = p_user_id and completed_at is not null;
    if v_first is null then
      return 0;
    end if;

    v_from := greatest(public.game_week_start(v_today) - 7, v_first + 1);

    for v_i in 0..(v_today - 1 - v_from) loop
      exit when v_left < 1;
      v_day := v_from + v_i;
      continue when exists (select 1 from public.daily_attempts a
                            where a.user_id = p_user_id and a.day = v_day and a.completed_at is not null)
                 or exists (select 1 from public.shield_uses s
                            where s.user_id = p_user_id and s.day = v_day);

      insert into public.shield_uses (user_id, day) values (p_user_id, v_day)
      on conflict (user_id, day) do nothing;
      get diagnostics v_inserted = row_count;
      continue when v_inserted = 0;

      perform public.consume_item(p_user_id, 'shield', 1, 'weekly_shield');
      v_left := v_left - 1;
      v_covered := v_covered + 1;
    end loop;

    return v_covered;
  exception when others then
    raise warning 'racha_semana: falló el uso automático de escudos del jugador %: % (%). Se deshizo; se reintenta luego.',
      p_user_id, sqlerrm, sqlstate;
    return 0;
  end;
end;
$$;

-- ----------------------------------------------------------------------------
-- El trigger y get_my_week: el mismo cuerpo de antes más la llamada a los escudos.
-- ----------------------------------------------------------------------------
create or replace function public.weekly_settle_on_daily_completed()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.completed_at is not null and (tg_op = 'INSERT' or old.completed_at is null) then
    begin
      -- Primero los escudos (cubren los días perdidos), después la entrega.
      perform public.apply_auto_shields(new.user_id);
      perform public.settle_week_if_complete(new.user_id, public.game_week_start(new.day));
    exception when others then
      raise warning 'racha_semana: el trigger de la semana falló para el jugador % (día %): % (%)',
        new.user_id, new.day, sqlerrm, sqlstate;
    end;
  end if;
  return null;
end;
$$;

create or replace function public.get_my_week()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_today date := public.game_day();
  v_ws date := public.game_week_start(public.game_day());
  v_row public.weekly_cards;
  v_card jsonb;
  v_days jsonb;
  v_complete boolean;
  v_prev_complete boolean;
  v_claimed boolean;
  v_prev_claimed boolean;
  v_streak integer;
  v_best integer;
  v_shields integer;
  v_shields_max integer;
  v_bonus integer;
  v_no_card boolean := false;
  v_pending jsonb;
  v_seconds integer;
begin
  if v_uid is null then
    raise exception 'Necesitas iniciar sesión.';
  end if;

  -- Los escudos se usan solos sobre los días perdidos; después, los reintentos de la entrega (son
  -- idempotentes y nunca lanzan error).
  perform public.apply_auto_shields(v_uid);
  perform public.settle_week_if_complete(v_uid, v_ws - 7);
  perform public.settle_week_if_complete(v_uid, v_ws);

  -- La carta de la semana en curso (se crea al azar la primera vez si el admin no eligió).
  begin
    v_row := public.ensure_weekly_card(v_ws);
  exception when others then
    raise warning 'racha_semana: no se pudo leer la carta de la semana %: %', v_ws, sqlerrm;
    v_row := null;
  end;
  if v_row.card_id is not null then
    v_card := public.weekly_card_json(v_row.card_id, v_uid, false);
  else
    v_no_card := true;
  end if;

  select jsonb_agg(
           jsonb_build_object(
             'day', d.day,
             'status', case
               when exists (select 1 from public.daily_attempts a
                            where a.user_id = v_uid and a.day = d.day and a.completed_at is not null) then 'completed'
               when exists (select 1 from public.shield_uses s
                            where s.user_id = v_uid and s.day = d.day) then 'covered'
               when d.day = v_today then 'today'
               when d.day < v_today then 'missed'
               else 'future'
             end)
           order by d.day)
    into v_days
  from (select v_ws + i as day from generate_series(0, 6) as i) d;

  select (select count(*) from jsonb_array_elements(v_days) e
          where e ->> 'status' in ('completed', 'covered')) = 7
    into v_complete;
  select exists (select 1 from public.weekly_claims where user_id = v_uid and week_start = v_ws)
    into v_claimed;

  -- ¿La semana anterior quedó completa y sin entrega (porque falló)?
  select count(*) = 7 into v_prev_complete
  from generate_series(0, 6) as i
  where exists (select 1 from public.daily_attempts a
                where a.user_id = v_uid and a.day = v_ws - 7 + i and a.completed_at is not null)
     or exists (select 1 from public.shield_uses s where s.user_id = v_uid and s.day = v_ws - 7 + i);
  select exists (select 1 from public.weekly_claims where user_id = v_uid and week_start = v_ws - 7)
    into v_prev_claimed;

  -- Racha: días seguidos completados o cubiertos hasta hoy (o hasta ayer si hoy aún no).
  with good as (
    select a.day from public.daily_attempts a
    where a.user_id = v_uid and a.completed_at is not null
    union
    select s.day from public.shield_uses s where s.user_id = v_uid
  ), grp as (
    select day, day - (row_number() over (order by day))::integer as g from good
  ), runs as (
    select count(*)::integer as n, max(day) as last_day from grp group by g
  )
  select coalesce(max(n) filter (where last_day >= v_today - 1), 0), coalesce(max(n), 0)
    into v_streak, v_best
  from runs;

  select coalesce((select quantity from public.user_items where user_id = v_uid and item_key = 'shield'), 0),
         coalesce((select max_quantity from public.item_catalog where item_key = 'shield'), 0)
    into v_shields, v_shields_max;

  select coalesce(weekly_streak_bonus_credits, 0) into v_bonus
  from public.game_settings where id = true;

  select coalesce(jsonb_agg(
           jsonb_build_object(
             'week_start', wc.week_start,
             'credits_granted', wc.credits_granted,
             'card', public.weekly_card_json(w.card_id, v_uid, wc.card_is_new))
           order by wc.week_start), '[]'::jsonb)
    into v_pending
  from public.weekly_claims wc
  join public.weekly_cards w on w.week_start = wc.week_start
  where wc.user_id = v_uid and wc.revealed_at is null;

  -- Hasta el fin de la semana (el siguiente jueves 00:00 de Colombia).
  v_seconds := greatest(0, extract(epoch from
    (((v_ws + 7)::timestamp at time zone 'America/Bogota') - public.game_now()))::integer);

  return jsonb_build_object(
    'week_start', v_ws,
    'week_end', v_ws + 6,
    'today', v_today,
    'days', v_days,
    'streak', v_streak,
    'best_streak', v_best,
    'shields', v_shields,
    'shields_max', v_shields_max,
    'card', v_card,
    'no_card_possible', v_no_card,
    'bonus_credits', v_bonus,
    'claimed', v_claimed,
    -- Una semana completa sin entrega (porque falló): la pantalla dice «Tu premio está en camino».
    'delivery_pending', (v_complete and not v_claimed) or (v_prev_complete and not v_prev_claimed),
    'pending_reveals', v_pending,
    'seconds_left', v_seconds
  );
end;
$$;

-- Ya no hay escudo manual.
drop function public.use_shield(date);

-- ----------------------------------------------------------------------------
-- Permisos: lo nuevo solo service_role; lo reemplazado, como estaba.
-- ----------------------------------------------------------------------------
revoke execute on function
  public.apply_auto_shields(uuid), public.weekly_settle_on_daily_completed(), public.get_my_week()
  from public, anon, authenticated;
grant execute on function
  public.apply_auto_shields(uuid), public.weekly_settle_on_daily_completed()
  to service_role;
grant execute on function public.get_my_week() to authenticated, service_role;

-- ----------------------------------------------------------------------------
-- Verificación: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  v_abierta text;
begin
  if has_function_privilege('anon', 'public.apply_auto_shields(uuid)', 'execute')
     or has_function_privilege('authenticated', 'public.apply_auto_shields(uuid)', 'execute')
     or not has_function_privilege('service_role', 'public.apply_auto_shields(uuid)', 'execute') then
    raise exception 'apply_auto_shields no quedó solo para service_role. Se deshace todo.';
  end if;
  if has_function_privilege('anon', 'public.get_my_week()', 'execute')
     or not has_function_privilege('authenticated', 'public.get_my_week()', 'execute')
     or not has_function_privilege('service_role', 'public.get_my_week()', 'execute') then
    raise exception 'get_my_week no quedó para authenticated y service_role. Se deshace todo.';
  end if;
  if has_function_privilege('anon', 'public.weekly_settle_on_daily_completed()', 'execute')
     or has_function_privilege('authenticated', 'public.weekly_settle_on_daily_completed()', 'execute') then
    raise exception 'El trigger quedó ejecutable por anon o authenticated. Se deshace todo.';
  end if;
  if to_regprocedure('public.use_shield(date)') is not null then
    raise exception 'use_shield sigue existiendo. Se deshace todo.';
  end if;
  if not (select prosecdef from pg_proc where oid = 'public.apply_auto_shields(uuid)'::regprocedure)
     or not (select prosecdef from pg_proc where oid = 'public.get_my_week()'::regprocedure)
     or not (select prosecdef from pg_proc where oid = 'public.weekly_settle_on_daily_completed()'::regprocedure) then
    raise exception 'Alguna función no quedó SECURITY DEFINER. Se deshace todo.';
  end if;
  if pg_get_functiondef('public.get_my_week()'::regprocedure) not like '%apply_auto_shields%'
     or pg_get_functiondef('public.weekly_settle_on_daily_completed()'::regprocedure) not like '%apply_auto_shields%' then
    raise exception 'get_my_week o el trigger no llaman a apply_auto_shields. Se deshace todo.';
  end if;

  select string_agg(p.oid::regprocedure::text, ', ') into v_abierta
  from pg_proc p
  where p.pronamespace = 'public'::regnamespace
    and p.proname in ('apply_auto_shields', 'get_my_week', 'weekly_settle_on_daily_completed')
    and exists (select 1 from aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
                where a.grantee = 0 and a.privilege_type = 'EXECUTE');
  if v_abierta is not null then
    raise exception 'Funciones con EXECUTE para PUBLIC: %. Se deshace todo.', v_abierta;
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
