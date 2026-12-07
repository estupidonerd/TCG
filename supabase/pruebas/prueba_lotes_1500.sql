-- ============================================================================
-- PRUEBA DE LOTES DE CÓDIGOS (migración 20261002000000_code_batch_functions).
-- Para el SQL Editor de PRUEBAS. NO DEJA DATOS: todo el trabajo corre dentro de
-- un bloque que siempre se deshace (rollback interno provocado a propósito).
-- Al final muestra una tabla con cada comprobación y si salió bien.
--
-- Por qué así y no con un ROLLBACK al final: el SQL Editor de Supabase solo
-- muestra la tabla de la última instrucción; si la última fuera ROLLBACK, no
-- se vería ningún resultado. La función de prueba vive en pg_temp (temporal,
-- desaparece sola al cerrar la sesión) y no toca nada que quede.
--
-- Qué hace (y deshace): crea un lote de 1500 códigos con una etiqueta única
-- (100 agotados, 200 con un uso, 1200 sin usar, 50 inhabilitados), comprueba
-- admin_code_batch_stats() contra un conteo directo, comprueba
-- admin_delete_code_batch() (1200 borrados, 300 inhabilitados, otros lotes
-- intactos) y los permisos.
-- ============================================================================

create or replace function pg_temp.prueba_lotes_1500()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $$
declare
  v_label text := 'PRUEBA-LOTE-1500-' || upper(substr(md5(random()::text), 1, 6));
  v_pack uuid;
  v_otros_antes bigint;
  v_stats jsonb;
  v_lote jsonb;
  v_del jsonb;
  v_del2 jsonb;
  v_quedan integer;
  v_activos integer;
  v_otros_despues bigint;
  v_directo record;
  r text[] := '{}';   -- filas: prueba|esperado|obtenido
begin
  select id into v_pack from public.pack_types order by name limit 1;
  if v_pack is null then
    raise exception 'No hay ningún tipo de sobre en esta base: crea uno antes de la prueba.';
  end if;

  begin
    select count(*) into v_otros_antes from public.codes where batch_label is distinct from v_label;

    insert into public.codes (code, pack_type_id, max_uses, uses_count, batch_label, is_active, created_at)
    select substr(v_label, 18, 4) || '-' || lpad(g::text, 4, '0') || '-' || substr(v_label, 22, 2) || 'ZZ',
           v_pack, 2,
           case when g <= 100 then 2 when g <= 300 then 1 else 0 end,
           v_label, g > 50, now() + (g || ' milliseconds')::interval
    from generate_series(1, 1500) g;

    -- Estadísticas de la función vs. conteo directo
    v_stats := public.admin_code_batch_stats();
    select x into v_lote from jsonb_array_elements(v_stats) x where x ->> 'batch_label' = v_label;
    select count(*) as total, count(*) filter (where uses_count >= max_uses) as agotados,
           count(*) filter (where is_active) as activos, sum(max_uses) as max_usos, sum(uses_count) as usos
      into v_directo
    from public.codes where batch_label = v_label;

    r := r || array[
      'Estadísticas: códigos del lote|1500|' || coalesce(v_lote ->> 'total_codes', 'NO APARECE'),
      'Estadísticas: agotados|100|' || coalesce(v_lote ->> 'fully_redeemed_codes', '-'),
      'Estadísticas: activos|1450|' || coalesce(v_lote ->> 'active_codes', '-'),
      'Estadísticas: usos máximos|3000|' || coalesce(v_lote ->> 'total_max_uses', '-'),
      'Estadísticas: usos consumidos|400|' || coalesce(v_lote ->> 'total_uses_count', '-'),
      'Estadísticas = conteo directo en la tabla|sí|' ||
        case when (v_lote ->> 'total_codes')::bigint = v_directo.total
              and (v_lote ->> 'fully_redeemed_codes')::bigint = v_directo.agotados
              and (v_lote ->> 'active_codes')::bigint = v_directo.activos
              and (v_lote ->> 'total_max_uses')::bigint = v_directo.max_usos
              and (v_lote ->> 'total_uses_count')::bigint = v_directo.usos
             then 'sí' else 'no' end
    ];

    -- Borrado del lote en una sola operación
    v_del := public.admin_delete_code_batch(v_label);
    select count(*), count(*) filter (where is_active) into v_quedan, v_activos
    from public.codes where batch_label = v_label;
    select count(*) into v_otros_despues from public.codes where batch_label is distinct from v_label;
    v_del2 := public.admin_delete_code_batch(v_label);

    r := r || array[
      'Borrado: códigos borrados (sin usar)|1200|' || (v_del ->> 'deleted_count'),
      'Borrado: códigos inhabilitados (ya canjeados)|300|' || (v_del ->> 'disabled_count'),
      'Borrado: quedan en el lote|300|' || v_quedan,
      'Borrado: de esos, activos|0|' || v_activos,
      'Borrado: otros lotes intactos|' || v_otros_antes || '|' || v_otros_despues,
      'Borrado repetido: borrados / inhabilitados|0 / 300|' || (v_del2 ->> 'deleted_count') || ' / ' || (v_del2 ->> 'disabled_count')
    ];

    -- Deshace TODO lo de arriba (rollback interno a propósito).
    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;  -- un error de verdad: se muestra tal cual
      end if;
  end;

  -- Permisos (no cambian nada)
  r := r || array[
    'Permisos: anon NO puede ejecutar ninguna de las dos|no|' ||
      case when has_function_privilege('anon', 'public.admin_code_batch_stats()', 'execute')
             or has_function_privilege('anon', 'public.admin_delete_code_batch(text)', 'execute') then 'sí' else 'no' end,
    'Permisos: authenticated NO puede ejecutar ninguna de las dos|no|' ||
      case when has_function_privilege('authenticated', 'public.admin_code_batch_stats()', 'execute')
             or has_function_privilege('authenticated', 'public.admin_delete_code_batch(text)', 'execute') then 'sí' else 'no' end,
    'Permisos: service_role sí puede ejecutar las dos|sí|' ||
      case when has_function_privilege('service_role', 'public.admin_code_batch_stats()', 'execute')
            and has_function_privilege('service_role', 'public.admin_delete_code_batch(text)', 'execute') then 'sí' else 'no' end,
    'Sin datos: códigos de prueba que quedaron|0|' || (select count(*) from public.codes where batch_label = v_label)
  ];

  return query
  select i::integer,
         split_part(r[i], '|', 1),
         split_part(r[i], '|', 2),
         split_part(r[i], '|', 3),
         case when split_part(r[i], '|', 2) = split_part(r[i], '|', 3) then 'OK' else 'FALLA' end
  from generate_subscripts(r, 1) as i
  order by i;
end;
$$;

select * from pg_temp.prueba_lotes_1500();
