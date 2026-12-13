-- ============================================================================
-- PREPARAR LA PRUEBA EN PANTALLA de la semana (2.7). Solo para el SQL Editor de PRUEBAS.
-- Se detiene sola si el reloj de pruebas no está permitido (así no corre en producción).
--
-- Deja a UNA cuenta tuya (la que pongas abajo) lista para probar en el navegador:
--   * el reloj de pruebas se mueve al MIÉRCOLES (último día) de la semana de juego actual;
--   * esa cuenta tiene completados los días de la semana anteriores a hoy, MENOS uno (el
--     tercer día de la semana, el sábado, que queda perdido);
--   * 1 escudo;
--   * sin entrega de esta semana (si ya había una de una prueba anterior, se borra).
-- Con eso, en /retos/semanal: al abrirla, el escudo se usa SOLO sobre el sábado perdido; y al
-- completar el reto diario de HOY se completa la semana y aparece la animación de revelar.
--
-- Lo que crea (para borrarlo después: supabase/pruebas/limpiar_semana_ui.sql): intentos del
-- reto diario de esa cuenta en esos días (y las rondas vacías de esos días si no existían) y
-- el escudo. Las monedas y la carta que se entreguen quedan en la cuenta.
-- ============================================================================

do $preparar$
declare
  -- >>> CAMBIA ESTE CORREO por el de la cuenta con la que vas a probar (la que usas en Pruebas):
  v_email text := 'CAMBIA-ESTE-CORREO@ejemplo.com';
  v_uid uuid;
  v_permitido boolean;
  v_ws date;
  v_hoy date;
  v_i integer;
  v_dia date;
begin
  select allow_test_clock into v_permitido from public.game_settings where id = true;
  if not coalesce(v_permitido, false) then
    raise exception 'El reloj de pruebas está desactivado: este script solo es para el proyecto de Pruebas.';
  end if;

  select id into v_uid from auth.users where lower(email) = lower(v_email);
  if v_uid is null then
    raise exception 'No hay ninguna cuenta con el correo %. Cámbialo en la primera línea del script.', v_email;
  end if;

  -- El reloj al miércoles (12:00, hora de Colombia) de la semana de juego actual.
  v_ws := public.game_week_start(public.game_day());
  perform public.admin_set_test_clock(
    (extract(epoch from (((v_ws + 6 + time '12:00')::timestamp at time zone 'America/Bogota') - now())) / 60)::integer
  );
  v_hoy := public.game_day();
  if v_hoy <> v_ws + 6 then
    raise exception 'El reloj no quedó en el miércoles (hoy es %, la semana empieza el %).', v_hoy, v_ws;
  end if;

  -- Un estado limpio de esta semana para esa cuenta.
  delete from public.weekly_claims where user_id = v_uid and week_start = v_ws;
  delete from public.shield_uses where user_id = v_uid and day between v_ws and v_ws + 6;
  delete from public.daily_attempts where user_id = v_uid and day between v_ws and v_ws + 6;

  -- Completa jueves, viernes, domingo, lunes y martes; deja el sábado (el tercer día) perdido y
  -- hoy (miércoles) sin hacer.
  for v_i in 0..5 loop
    continue when v_i = 2;
    v_dia := v_ws + v_i;
    insert into public.daily_rounds (day, question_count) values (v_dia, 3) on conflict (day) do nothing;
    insert into public.daily_attempts (user_id, day, completed_at, correct_count)
    values (v_uid, v_dia, public.game_now(), 3);
  end loop;

  -- Un escudo (hasta el máximo). Se da DESPUÉS de sembrar los días: se usará solo al abrir la semana.
  begin
    perform public.grant_item(v_uid, 'shield', 1, 'admin_adjust');
  exception when others then
    raise notice 'No se pudo dar el escudo (¿ya tiene el máximo?): %', sqlerrm;
  end;

  raise notice 'Listo. Semana del % al %. Hoy (reloj de pruebas): %. Día perdido: %.', v_ws, v_ws + 6, v_hoy, v_ws + 2;
end
$preparar$;

select
  public.game_day() as hoy_en_el_reloj_de_pruebas,
  public.game_week_start(public.game_day()) as la_semana_empieza,
  public.game_week_start(public.game_day()) + 2 as dia_perdido;
