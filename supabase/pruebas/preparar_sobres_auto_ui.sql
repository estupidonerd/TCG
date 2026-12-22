-- ============================================================================
-- ⚠️  SOLO PARA EL PROYECTO DE PRUEBAS. NO LO CORRAS EN PRODUCCIÓN.
--     Les daría sobres de verdad a TODAS las cuentas.
--     Se detiene solo si el reloj de pruebas no está permitido (en producción no lo está).
--
-- PREPARAR LA PRUEBA EN PANTALLA de los sobres automáticos (día 1, sin admin todavía).
-- Crea dos reglas temporales que les llegan a todas las cuentas de Pruebas:
--   * «[PRUEBA] Cada 7 días»: 2 sobres de inmediato y 2 más cada 7 días.
--   * «[PRUEBA] Mensual, día 15»: 1 sobre cada día 15, ninguno todavía. Sin sobres listos no tiene tarjeta. La
--     pantalla muestra una sola línea de fecha: la más cercana entre las dos.
-- Correrlo dos veces no duplica nada. Para quitar todo: limpiar_sobres_auto_ui.sql.
-- ============================================================================

do $preparar$
declare
  v_permitido boolean;
  v_admin uuid;
  v_tipo_a uuid;
  v_tipo_b uuid;
begin
  select allow_test_clock into v_permitido from public.game_settings where id = true;
  if not coalesce(v_permitido, false) then
    raise exception 'El reloj de pruebas está desactivado: este script solo es para el proyecto de Pruebas.';
  end if;
  select id into v_admin from public.profiles where is_admin order by created_at limit 1;

  -- Tipos de sobre sin archivar y con cartas. Para la primera, de preferencia uno sin imagen propia (así se ve el
  -- sobre genérico); para la segunda, uno con imagen propia.
  select pt.id into v_tipo_a from public.pack_types pt
  where pt.archived_at is null
    and exists (select 1 from public.cards c where c.is_active and not c.is_medal_reward and c.set_id = any (pt.allowed_set_ids))
  order by (pt.image_url is not null), pt.name limit 1;
  select pt.id into v_tipo_b from public.pack_types pt
  where pt.archived_at is null
    and exists (select 1 from public.cards c where c.is_active and not c.is_medal_reward and c.set_id = any (pt.allowed_set_ids))
  order by (pt.image_url is null), pt.name limit 1;
  if v_tipo_a is null then
    raise exception 'No hay ningún tipo de sobre activo con cartas.';
  end if;

  perform public.admin_save_pack_rule(v_admin, '00000000-0000-4000-8000-0000000a0001', jsonb_build_object(
    'name', '[PRUEBA] Cada 7 días', 'pack_type_id', v_tipo_a, 'audience', 'everyone', 'cadence', 'every_days', 'every_days', 7,
    'quantity', 2, 'first_immediately', true, 'apply_to_existing', true));
  perform public.admin_save_pack_rule(v_admin, '00000000-0000-4000-8000-0000000a0002', jsonb_build_object(
    'name', '[PRUEBA] Mensual, día 15', 'pack_type_id', v_tipo_b, 'audience', 'everyone', 'cadence', 'monthly', 'day_of_month', 15,
    'apply_to_existing', true));
end
$preparar$;

select r.name as regla, pt.name as tipo_de_sobre, case when pt.image_url is null then 'genérico' else 'propia' end as imagen,
       count(s.id) as jugadores, coalesce(sum(s.stored_count), 0) as sobres_listos,
       to_char(min(s.next_due_at) at time zone 'America/Bogota', 'YYYY-MM-DD HH24:MI') as proximo_en_bogota
from public.pack_rules r
join public.pack_types pt on pt.id = r.pack_type_id
left join public.pack_rule_players s on s.rule_id = r.id and s.removed_at is null
where r.name like '[PRUEBA]%'
group by r.name, pt.name, pt.image_url
order by r.name;
