-- ============================================================================
-- PRUEBA: línea del contenido en los banners de Arcade (migración
-- 20261126000000_banner_content_line). Para el SQL Editor de PRUEBAS.
-- NO DEJA DATOS: todo corre dentro de un bloque que siempre se deshace. No toca
-- las líneas que ya hayas ajustado.
-- ============================================================================

create or replace function pg_temp.prueba_banner_linea()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $$
declare
  v_antes text;
  v_msg text;
  v_columna text;
  v_valor text;
  r text[] := '{}';
begin
  select string_agg(slot || ':' || content_line || ':' || alt_content_line, ',' order by slot) into v_antes
  from public.challenge_banners;

  r := r || ('Las dos columnas son numeric, no nulas, con 4 por defecto|alt_content_line numeric NO 4, content_line numeric NO 4|' ||
    (select string_agg(column_name || ' ' || data_type || ' ' || is_nullable || ' ' || column_default, ', ' order by column_name)
     from information_schema.columns
     where table_schema = 'public' and table_name = 'challenge_banners' and column_name in ('content_line', 'alt_content_line')));

  begin
    foreach v_columna in array array['content_line', 'alt_content_line'] loop
      foreach v_valor in array array['1', '2.25', '4', '10', '0', '0.75', '10.25', '-4', 'null'] loop
        begin
          execute format('update public.challenge_banners set %I = %s where slot = %L', v_columna, v_valor, 'daily');
          v_msg := 'se acepta';
        exception when check_violation or not_null_violation then
          v_msg := 'falla';
        end;
        r := r || (v_columna || ' = ' || v_valor || '|' || case when v_valor in ('1', '2.25', '4', '10') then 'se acepta' else 'falla' end || '|' || v_msg);
      end loop;
    end loop;
    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;
      end if;
  end;

  r := r || ('Permisos: anon nada; authenticated solo lee|no, sí, no|' ||
    case when has_table_privilege('anon', 'public.challenge_banners', 'select,insert,update,delete') then 'sí' else 'no' end || ', ' ||
    case when has_table_privilege('authenticated', 'public.challenge_banners', 'select') then 'sí' else 'no' end || ', ' ||
    case when has_table_privilege('authenticated', 'public.challenge_banners', 'insert,update,delete') then 'sí' else 'no' end);
  r := r || ('Sin datos: las líneas quedaron como estaban|' || v_antes || '|' ||
    (select string_agg(slot || ':' || content_line || ':' || alt_content_line, ',' order by slot) from public.challenge_banners));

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

select * from pg_temp.prueba_banner_linea();
