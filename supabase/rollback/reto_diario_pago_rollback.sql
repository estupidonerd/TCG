-- ============================================================================
-- ROLLBACK del cambio de pago 20261016000000_daily_pay_on_completion: vuelve a pagar
-- cada acierto al responder (answer_daily_question y daily_settle_attempt como quedaron
-- en la migración 20261013000000) y borra daily_pay_attempt.
--
-- Las monedas ya pagadas con el sistema nuevo (movimientos 'daily_correct' con llave
-- 'daily:día') NO se tocan: son de los jugadores. Una ronda a medias al correr esto se
-- paga con el sistema viejo (por pregunta) desde su siguiente respuesta.
--
-- Es seguro correrlo más de una vez. No se ejecuta automáticamente.
-- ============================================================================

begin;

create or replace function public.daily_settle_attempt(p_user uuid, p_day date)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  a public.daily_attempts;
  q public.daily_questions;
  v_now timestamptz := public.game_now();
  v_total integer;
  v_done boolean;
begin
  select * into a from public.daily_attempts where user_id = p_user and day = p_day for update;
  if not found or a.completed_at is not null or a.question_started_at is null then
    return null;
  end if;
  select * into q from public.daily_questions where day = p_day and position = a.current_position + 1;
  if not found or q.seconds_limit = 0
     or v_now <= a.question_started_at + make_interval(secs => q.seconds_limit + 2) then
    return null;
  end if;

  select question_count into v_total from public.daily_rounds where day = p_day;
  v_done := a.current_position + 1 >= v_total;
  update public.daily_attempts
  set answers = answers || jsonb_build_array(jsonb_build_object(
        'position', q.position, 'choice', null, 'is_correct', false, 'timed_out', true,
        'ms', q.seconds_limit * 1000)),
      current_position = current_position + 1,
      question_started_at = null,
      completed_at = case when v_done then v_now end
  where id = a.id;

  return jsonb_build_object(
    'position', q.position, 'prompt', q.prompt, 'options', q.options,
    'correct_index', q.correct_index, 'fact', q.fact,
    'timed_out', true, 'completed', v_done);
end;
$$;

create or replace function public.answer_daily_question(p_position integer, p_choice integer)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_now timestamptz := public.game_now();
  v_today date := public.game_day(public.game_now());
  a public.daily_attempts;
  q public.daily_questions;
  v_total integer;
  v_elapsed numeric;
  v_timed_out boolean := false;
  v_correct boolean := false;
  v_coins integer := 0;
  v_per integer;
  v_bonus integer;
  v_done boolean;
  v_new_correct integer;
  v_perfect boolean := false;
  v_ms integer;
begin
  if v_user is null then
    raise exception 'sin_sesion';
  end if;
  select * into a from public.daily_attempts where user_id = v_user and day = v_today for update;
  if not found then
    raise exception 'sin_intento';
  end if;
  if a.completed_at is not null then
    raise exception 'ronda_completada';
  end if;
  if p_position is null or p_position <> a.current_position + 1 then
    raise exception 'pregunta_no_actual';
  end if;
  if a.question_started_at is null then
    raise exception 'pregunta_no_empezada';
  end if;
  select * into q from public.daily_questions where day = v_today and position = p_position;
  select question_count into v_total from public.daily_rounds where day = v_today;
  if p_choice is not null and (p_choice < 0 or p_choice >= jsonb_array_length(q.options)) then
    raise exception 'opcion_invalida';
  end if;

  v_elapsed := extract(epoch from (v_now - a.question_started_at));
  if q.seconds_limit > 0 and v_elapsed > q.seconds_limit + 2 then
    v_timed_out := true;
  elsif p_choice is null then
    -- «Se acabó el tiempo» solo vale cuando de verdad se acabó.
    if q.seconds_limit > 0 and v_elapsed >= q.seconds_limit then
      v_timed_out := true;
    elsif q.seconds_limit > 0 then
      raise exception 'tiempo_no_vencido';
    else
      raise exception 'opcion_invalida';
    end if;
  end if;
  v_correct := (not v_timed_out) and p_choice = q.correct_index;
  v_ms := case when v_timed_out then q.seconds_limit * 1000 else round(v_elapsed * 1000)::integer end;

  select daily_coins_per_correct, daily_perfect_bonus into v_per, v_bonus
  from public.game_settings where id = true;
  if v_correct and v_per > 0 then
    perform public.grant_coins(v_user, v_per, 'daily_correct', 'daily', v_today::text || ':' || p_position,
      'daily:' || v_today::text || ':' || p_position);
    v_coins := v_per;
  end if;

  v_done := p_position >= v_total;
  v_new_correct := a.correct_count + case when v_correct then 1 else 0 end;
  if v_done and v_new_correct = v_total then
    v_perfect := true;
    if v_bonus > 0 then
      perform public.grant_coins(v_user, v_bonus, 'daily_perfect', 'daily', v_today::text,
        'daily_perfect:' || v_today::text);
      v_coins := v_coins + v_bonus;
    end if;
  end if;

  update public.daily_attempts
  set answers = answers || jsonb_build_array(jsonb_build_object(
        'position', p_position, 'choice', case when v_timed_out then null else p_choice end,
        'is_correct', v_correct, 'timed_out', v_timed_out, 'ms', v_ms)),
      current_position = current_position + 1,
      question_started_at = null,
      correct_count = v_new_correct,
      coins_awarded = coins_awarded + v_coins,
      completed_at = case when v_done then v_now end
  where id = a.id;

  return jsonb_build_object(
    'is_correct', v_correct,
    'timed_out', v_timed_out,
    'correct_index', q.correct_index,
    'fact', q.fact,
    'coins_earned', v_coins,
    'completed', v_done,
    'perfect', v_perfect,
    'correct_count', v_new_correct,
    'question_count', v_total,
    'coins_total', a.coins_awarded + v_coins);
end;
$$;

revoke execute on function public.daily_settle_attempt(uuid, date) from public, anon, authenticated;
grant execute on function public.daily_settle_attempt(uuid, date) to service_role;
revoke execute on function public.answer_daily_question(integer, integer) from public, anon;
grant execute on function public.answer_daily_question(integer, integer) to authenticated, service_role;

drop function if exists public.daily_pay_attempt(uuid, date);

commit;
