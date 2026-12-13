-- ============================================================================
-- LIMPIAR lo que dejó preparar_semana_ui.sql. Solo para el SQL Editor de PRUEBAS.
-- Borra, para la cuenta que pongas abajo y para la semana de juego actual (según el reloj de
-- pruebas): sus intentos del reto diario, sus días cubiertos con escudo y su entrega de la
-- semana; y las rondas del reto diario de esos días que quedaron vacías (sin preguntas).
-- NO toca el reloj de pruebas (vuélvelo a su valor desde /admin/ajustes) ni las monedas y la
-- carta que ya se entregaron.
-- ============================================================================

do $limpiar$
declare
  -- >>> CAMBIA ESTE CORREO por el mismo que usaste en preparar_semana_ui.sql:
  v_email text := 'CAMBIA-ESTE-CORREO@ejemplo.com';
  v_uid uuid;
  v_permitido boolean;
  v_ws date := public.game_week_start(public.game_day());
begin
  select allow_test_clock into v_permitido from public.game_settings where id = true;
  if not coalesce(v_permitido, false) then
    raise exception 'El reloj de pruebas está desactivado: este script solo es para el proyecto de Pruebas.';
  end if;
  select id into v_uid from auth.users where lower(email) = lower(v_email);
  if v_uid is null then
    raise exception 'No hay ninguna cuenta con el correo %. Cámbialo en la primera línea del script.', v_email;
  end if;

  delete from public.weekly_claims where user_id = v_uid and week_start = v_ws;
  delete from public.shield_uses where user_id = v_uid and day between v_ws and v_ws + 6;
  delete from public.daily_attempts where user_id = v_uid and day between v_ws and v_ws + 6;
  delete from public.daily_rounds r
  where r.day between v_ws and v_ws + 6
    and not exists (select 1 from public.daily_questions q where q.day = r.day)
    and not exists (select 1 from public.daily_attempts a where a.day = r.day);
  raise notice 'Limpio: semana del % para %.', v_ws, v_email;
end
$limpiar$;
