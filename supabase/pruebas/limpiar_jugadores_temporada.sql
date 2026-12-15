-- ============================================================================
-- SOLO PARA PRUEBAS, NUNCA EN PRODUCCIÓN.
--
-- Borra los jugadores de prueba que creó crear_jugadores_temporada.sql, sin tocar ninguna cuenta real. Está fuera de
-- supabase/migrations a propósito: nunca se corre como migración.
--
-- Solo borra cuentas que cumplen LAS TRES condiciones a la vez: correo temporada-test-NNN@prueba.local (NNN = tres cifras),
-- nombre «Prueba Temporada NNN» y que no tengan ninguna sesión iniciada (nunca entraron). Al borrar la cuenta se van
-- con ella sus monedas, su saldo, sus totales de temporada y todo lo suyo (todas las llaves hacia las cuentas son ON DELETE
-- CASCADE o SET NULL). Las temporadas y los totales de las cuentas reales no se tocan.
--
-- Seguridad: se niega a correr si el reloj de pruebas no está permitido (allow_test_clock), que solo se enciende en el
-- proyecto de Pruebas. Al terminar devuelve cuántas cuentas borró y cuántas cuentas reales hay (para comprobar que no
-- cambió).
-- ============================================================================

do $limpiar$
declare
  v_borradas integer;
begin
  if not coalesce((select allow_test_clock from public.game_settings where id = true), false) then
    raise exception 'SOLO PARA PRUEBAS: este script se niega a correr porque el reloj de pruebas no está permitido en este proyecto (¿es producción?). No se hizo nada.';
  end if;

  delete from auth.users u
  where u.email ~ '^temporada-test-[0-9]{3}@prueba\.local$'
    and coalesce(u.raw_user_meta_data ->> 'full_name', '') ~ '^Prueba Temporada [0-9]{3}$'
    and u.last_sign_in_at is null;
  get diagnostics v_borradas = row_count;
  raise notice 'Se borraron % cuentas de prueba de temporada.', v_borradas;
end
$limpiar$;

select
  (select count(*) from auth.users where email like 'temporada-test-%@prueba.local') as pruebas_que_quedan,
  (select count(*) from auth.users where email not like 'temporada-test-%@prueba.local') as cuentas_reales;
