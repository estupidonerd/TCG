-- ============================================================================
-- RETO DIARIO (2.6), cambio de pago: las monedas se suman al COMPLETAR la ronda, no
-- una por una al responder (pedido de Juan).
--
-- Antes: cada acierto pagaba su moneda en answer_daily_question (llave 'daily:día:n') y
-- la última pagaba el bono. Ahora: daily_pay_attempt (nueva, interna) paga una sola vez
-- al completarse la ronda: un solo movimiento 'daily_correct' por todos los aciertos
-- (llave 'daily:día') y, si fueron todos, el movimiento 'daily_perfect'. Se llama desde
-- los dos sitios donde una ronda se completa: answer_daily_question (la última pregunta
-- respondida o agotada por tiempo) y daily_settle_attempt (la última vence mientras el
-- jugador no estaba).
--
-- Consecuencia buscada: quien deja la ronda a medias y no vuelve ese día no cobra nada.
-- Si vuelve el mismo día, las preguntas vencidas se cierran por tiempo, la ronda se
-- completa y se paga lo acertado.
--
-- Solo reemplaza dos funciones (mismos nombres y permisos) y crea una interna. No toca
-- tablas ni columnas. Rondas a medias en el momento de aplicarla: daily_pay_attempt
-- descuenta lo que coins_awarded ya tenga pagado, así que no se paga dos veces.
--
-- Rollback: supabase/rollback/reto_diario_pago_rollback.sql
-- ============================================================================

begin;

-- Paga las monedas de una ronda COMPLETA, una sola vez: los aciertos por
-- daily_coins_per_correct (motivo daily_correct) y, si fueron todos, el bono
-- (daily_perfect). Devuelve lo que pagó. Si la ronda no está completa no hace nada, y
-- volver a llamarla no paga de nuevo (suma coins_awarded y mira lo ya pagado).
create or replace function public.daily_pay_attempt(p_user uuid, p_day date)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  a public.daily_attempts;
  v_total integer;
  v_per integer;
  v_bonus integer;
  v_due_correct integer;
  v_due_bonus integer := 0;
begin
  select * into a from public.daily_attempts where user_id = p_user and day = p_day for update;
  if not found or a.completed_at is null then
    return 0;
  end if;
  select question_count into v_total from public.daily_rounds where day = p_day;
  select daily_coins_per_correct, daily_perfect_bonus into v_per, v_bonus
  from public.game_settings where id = true;

  v_due_correct := greatest(v_per * a.correct_count - a.coins_awarded, 0);
  if a.correct_count = v_total
     and v_per * a.correct_count + v_bonus > a.coins_awarded + v_due_correct then
    v_due_bonus := v_bonus;
  end if;

  if v_due_correct > 0 then
    perform public.grant_coins(p_user, v_due_correct, 'daily_correct', 'daily', p_day::text,
      'daily:' || p_day::text);
  end if;
  if v_due_bonus > 0 then
    perform public.grant_coins(p_user, v_due_bonus, 'daily_perfect', 'daily', p_day::text,
      'daily_perfect:' || p_day::text);
  end if;
  update public.daily_attempts set coins_awarded = coins_awarded + v_due_correct + v_due_bonus where id = a.id;
  return v_due_correct + v_due_bonus;
end;
$$;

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

  -- Si con esta pregunta se completó la ronda, se pagan las monedas.
  if v_done then
    perform public.daily_pay_attempt(p_user, p_day);
  end if;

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

  v_done := p_position >= v_total;
  v_new_correct := a.correct_count + case when v_correct then 1 else 0 end;

  update public.daily_attempts
  set answers = answers || jsonb_build_array(jsonb_build_object(
        'position', p_position, 'choice', case when v_timed_out then null else p_choice end,
        'is_correct', v_correct, 'timed_out', v_timed_out, 'ms', v_ms)),
      current_position = current_position + 1,
      question_started_at = null,
      correct_count = v_new_correct,
      completed_at = case when v_done then v_now end
  where id = a.id;

  -- Las monedas se pagan UNA sola vez, al completar la ronda (por los aciertos y, si
  -- fueron todos, el bono). Mientras la ronda sigue abierta no se paga nada.
  if v_done then
    v_coins := public.daily_pay_attempt(v_user, v_today);
    v_perfect := v_new_correct = v_total;
  end if;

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

revoke execute on function public.daily_pay_attempt(uuid, date) from public, anon, authenticated;
grant execute on function public.daily_pay_attempt(uuid, date) to service_role;
revoke execute on function public.daily_settle_attempt(uuid, date) from public, anon, authenticated;
grant execute on function public.daily_settle_attempt(uuid, date) to service_role;
revoke execute on function public.answer_daily_question(integer, integer) from public, anon;
grant execute on function public.answer_daily_question(integer, integer) to authenticated, service_role;

-- ----------------------------------------------------------------------------
-- Verificación: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  v_abierta text;
begin
  -- daily_pay_attempt y daily_settle_attempt: solo service_role.
  select p.oid::regprocedure::text into v_abierta
  from pg_proc p
  cross join lateral aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
  where p.pronamespace = 'public'::regnamespace
    and p.proname in ('daily_pay_attempt', 'daily_settle_attempt')
    and (a.grantee = 0
         or a.grantee in (select oid from pg_roles where rolname in ('anon', 'authenticated')))
    and a.privilege_type = 'EXECUTE'
  limit 1;
  if v_abierta is not null then
    raise exception 'La función % tiene que ser ejecutable SOLO por service_role. Se deshace todo.', v_abierta;
  end if;
  if not has_function_privilege('service_role', 'public.daily_pay_attempt(uuid, date)', 'execute') then
    raise exception 'service_role no puede ejecutar daily_pay_attempt. Se deshace todo.';
  end if;
  -- answer_daily_question: authenticated sí, anon no.
  if has_function_privilege('anon', 'public.answer_daily_question(integer, integer)', 'execute')
     or not has_function_privilege('authenticated', 'public.answer_daily_question(integer, integer)', 'execute') then
    raise exception 'answer_daily_question tiene que ser ejecutable por authenticated y no por anon. Se deshace todo.';
  end if;
  -- Ya no paga por pregunta.
  if position('grant_coins' in pg_get_functiondef('public.answer_daily_question(integer, integer)'::regprocedure)) > 0 then
    raise exception 'answer_daily_question no debería pagar monedas por su cuenta. Se deshace todo.';
  end if;
  if position('daily_pay_attempt' in pg_get_functiondef('public.answer_daily_question(integer, integer)'::regprocedure)) = 0
     or position('daily_pay_attempt' in pg_get_functiondef('public.daily_settle_attempt(uuid, date)'::regprocedure)) = 0 then
    raise exception 'Las dos funciones tienen que llamar a daily_pay_attempt. Se deshace todo.';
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
