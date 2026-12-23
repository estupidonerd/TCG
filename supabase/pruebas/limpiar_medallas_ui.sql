-- ============================================================================
-- ⚠️  SOLO PARA EL PROYECTO DE PRUEBAS. NO LO CORRAS EN PRODUCCIÓN.
--     Se detiene solo si el reloj de pruebas no está permitido (en producción no lo está).
--
-- LIMPIAR lo que dejó preparar_medallas_ui.sql: la familia «Prueba UI», sus niveles y esas medallas otorgadas (si
-- destacaste una, tu destacada queda vacía). No toca nada más. Se puede correr más de una vez.
-- ============================================================================

do $limpiar$
declare
  v_permitido boolean;
begin
  select allow_test_clock into v_permitido from public.game_settings where id = true;
  if not coalesce(v_permitido, false) then
    raise exception 'El reloj de pruebas está desactivado: este script solo es para el proyecto de Pruebas.';
  end if;

  delete from public.user_medals where medal_id in (
    select m.id from public.medals m join public.medal_families f on f.id = m.family_id where f.name = 'Prueba UI');
  delete from public.medals where family_id in (select id from public.medal_families where name = 'Prueba UI');
  delete from public.medal_families where name = 'Prueba UI';
end
$limpiar$;

select (select count(*) from public.medal_families) as familias,
       (select count(*) from public.medals) as medallas,
       (select count(*) from public.medal_families where name = 'Prueba UI') as de_prueba;
