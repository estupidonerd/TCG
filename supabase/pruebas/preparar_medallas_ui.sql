-- ============================================================================
-- ⚠️  SOLO PARA EL PROYECTO DE PRUEBAS. NO LO CORRAS EN PRODUCCIÓN.
--     Les daría medallas de mentira a las cuentas de admin.
--     Se detiene solo si el reloj de pruebas no está permitido (en producción no lo está).
--
-- PREPARAR LA PRUEBA EN PANTALLA de las medallas por familias (día 1, sin admin todavía).
-- Crea la familia «Prueba UI» con un nivel por cada título (y dos con número) y se los da a las cuentas de admin. Usa el
-- ícono de una familia que ya tenga uno. El nivel más alto queda sin ver, así aparece la animación de entrega una vez.
-- Los umbrales son enormes: nadie más los gana solo. Correrlo dos veces no duplica nada.
-- Para quitar todo: limpiar_medallas_ui.sql.
-- ============================================================================

do $preparar$
declare
  v_permitido boolean;
  v_icono text;
  v_familia uuid;
  v_titulos uuid[];
  v_niveles jsonb;
begin
  select allow_test_clock into v_permitido from public.game_settings where id = true;
  if not coalesce(v_permitido, false) then
    raise exception 'El reloj de pruebas está desactivado: este script solo es para el proyecto de Pruebas.';
  end if;

  select id into v_familia from public.medal_families where name = 'Prueba UI';
  if v_familia is null then
    select icon_url into v_icono from public.medal_families where icon_url is not null order by sort_order, created_at limit 1;
    if v_icono is null then
      raise exception 'Ninguna medalla tiene ícono: sube uno en /admin/medallas y vuelve a correr esto.';
    end if;
    select array_agg(id order by sort_order, created_at) into v_titulos from public.medal_titles where not is_base;

    -- Dos niveles sin título (el segundo lleva «II»), uno por cada título y uno más en el último grupo.
    v_niveles := jsonb_build_array(jsonb_build_object('value', 900001), jsonb_build_object('value', 900002))
      || (select jsonb_agg(jsonb_build_object('value', 900002 + i, 'starts_title_id', v_titulos[i]) order by i)
          from generate_subscripts(v_titulos, 1) i)
      || jsonb_build_array(jsonb_build_object('value', 999999));

    v_familia := public.admin_save_medal_family(null, jsonb_build_object(
      'name', 'Prueba UI', 'icon_url', v_icono, 'rule_type', 'card_count', 'sort_order', 900, 'levels', v_niveles));
  end if;

  insert into public.user_medals (user_id, medal_id, awarded_at, seen_at)
  select p.id, m.id,
         public.game_now() - make_interval(days => (select max(level_order) from public.medals where family_id = v_familia) - m.level_order),
         case when m.level_order = (select max(level_order) from public.medals where family_id = v_familia) then null else public.game_now() end
  from public.profiles p cross join public.medals m
  where p.is_admin and m.family_id = v_familia
  on conflict (user_id, medal_id) do nothing;
end
$preparar$;

select m.level_order as nivel, m.name as medalla,
       (select count(*) from public.user_medals um where um.medal_id = m.id) as cuentas
from public.medals m join public.medal_families f on f.id = m.family_id
where f.name = 'Prueba UI'
order by m.level_order;
