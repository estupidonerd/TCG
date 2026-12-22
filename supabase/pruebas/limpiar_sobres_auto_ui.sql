-- ============================================================================
-- ⚠️  SOLO PARA EL PROYECTO DE PRUEBAS. NO LO CORRAS EN PRODUCCIÓN.
--     Se detiene solo si el reloj de pruebas no está permitido (en producción no lo está).
--
-- LIMPIAR lo que dejó preparar_sobres_auto_ui.sql: las reglas «[PRUEBA] …», sus programaciones y su registro de
-- sobres reclamados. NO toca las cartas ya entregadas (se quedan en las colecciones) ni el reloj de pruebas
-- (vuélvelo a su valor desde /admin/ajustes). Se puede correr más de una vez.
-- ============================================================================

do $limpiar$
declare
  v_permitido boolean;
begin
  select allow_test_clock into v_permitido from public.game_settings where id = true;
  if not coalesce(v_permitido, false) then
    raise exception 'El reloj de pruebas está desactivado: este script solo es para el proyecto de Pruebas.';
  end if;

  -- El registro de reclamos se borra en cascada con las programaciones.
  delete from public.pack_rule_players where rule_id in (select id from public.pack_rules where name like '[PRUEBA]%');
  delete from public.pack_rules where name like '[PRUEBA]%';
end
$limpiar$;

select (select count(*) from public.pack_rules) as reglas,
       (select count(*) from public.pack_rule_players) as programaciones,
       (select count(*) from public.pack_rule_claims) as reclamos,
       (select test_clock_offset_minutes from public.game_settings where id = true) as reloj_desplazado_minutos;
