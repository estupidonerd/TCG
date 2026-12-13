-- ============================================================================
-- ROLLBACK de 20261020000000_weekly_auto_shield.sql (escudo automático, 2.7): vuelve al escudo
-- MANUAL de 20261019000000_weekly_streak: restaura get_my_week y el trigger sin la llamada a los
-- escudos, vuelve a crear use_shield(date) y borra apply_auto_shields. No toca tablas ni columnas.
--
-- OJO: los días que ya se cubrieron solos quedan cubiertos (shield_uses) y los escudos gastados
-- no vuelven.
--
-- Es seguro correrlo más de una vez. No se ejecuta automáticamente.
-- ============================================================================

begin;

create or replace function public.weekly_settle_on_daily_completed()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.completed_at is not null and (tg_op = 'INSERT' or old.completed_at is null) then
    begin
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

  -- Reintentos (son idempotentes y nunca lanzan error).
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

create or replace function public.use_shield(p_day date)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_today date := public.game_day();
  v_ws date := public.game_week_start(public.game_day());
  v_inserted integer;
  v_status text;
begin
  if v_uid is null then
    raise exception 'Necesitas iniciar sesión.';
  end if;
  if p_day is null then
    raise exception 'Elige el día que quieres cubrir.';
  end if;
  if p_day >= v_today then
    raise exception 'Solo puedes cubrir días que ya pasaron.';
  end if;
  if p_day < v_ws then
    raise exception 'Solo puedes cubrir días de esta semana.';
  end if;
  if exists (select 1 from public.daily_attempts a
             where a.user_id = v_uid and a.day = p_day and a.completed_at is not null) then
    raise exception 'Ese día ya lo completaste.';
  end if;
  if exists (select 1 from public.shield_uses where user_id = v_uid and day = p_day) then
    raise exception 'Ese día ya está cubierto.';
  end if;
  if coalesce((select quantity from public.user_items
               where user_id = v_uid and item_key = 'shield'), 0) < 1 then
    raise exception 'No tienes escudos.';
  end if;

  insert into public.shield_uses (user_id, day) values (v_uid, p_day)
  on conflict (user_id, day) do nothing;
  get diagnostics v_inserted = row_count;
  if v_inserted = 0 then
    raise exception 'Ese día ya está cubierto.';
  end if;

  -- Si falla (por ejemplo, otro uso simultáneo se llevó el último escudo), se deshace todo.
  perform public.consume_item(v_uid, 'shield', 1, 'weekly_shield');

  v_status := public.settle_week_if_complete(v_uid, v_ws);

  return jsonb_build_object('ok', true, 'day', p_day, 'delivered', v_status = 'delivered');
end;
$$;

drop function if exists public.apply_auto_shields(uuid);

revoke execute on function
  public.weekly_settle_on_daily_completed(), public.get_my_week(), public.use_shield(date)
  from public, anon, authenticated;
grant execute on function public.weekly_settle_on_daily_completed() to service_role;
grant execute on function public.get_my_week(), public.use_shield(date) to authenticated, service_role;

commit;
