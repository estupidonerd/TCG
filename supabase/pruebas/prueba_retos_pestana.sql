-- ============================================================================
-- PRUEBA: sección de retos (migraciones 20261010000000_challenges_tab,
-- 20261011000000_challenge_banner_colors y 20261012000000_challenge_banner_layout).
-- Para el SQL Editor de PRUEBAS.
-- NO DEJA DATOS: todo corre dentro de un bloque que siempre se deshace
-- (rollback interno provocado a propósito) y al final se comprueba que los
-- banners y game_settings quedaron como estaban. Muestra una tabla con cada
-- comprobación.
--
--   1. Las seis ranuras existen y la clave solo admite las seis conocidas.
--   2. Límites: título 80, subtítulo 160, show_alt nunca null.
--   3. game_settings: el nombre del menú (1 a 24 caracteres, no solo espacios) y el
--      JSON de pestañas (las seis claves, cada una true o false, ninguna más).
--   3b. Colores del título y del subtítulo: por defecto blanco, solo #rrggbb.
--   3c. Disposición del contenido: dos casillas por banner, desactivadas por defecto.
--   4. Permisos: anon nada; authenticated solo lee challenge_banners (una sola
--      política); service_role todo; las columnas nuevas de game_settings las lee
--      cualquiera, pero ningún jugador las cambia.
-- ============================================================================

create or replace function pg_temp.prueba_retos_pestana()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $$
declare
  v_label0 text;
  v_tabs0 jsonb;
  v_titulos0 integer;
  v_msg text;
  v_cur text;
  f text;
  rol text;
  r text[] := '{}';
begin
  select challenges_tab_label, challenges_tabs_enabled into v_label0, v_tabs0
  from public.game_settings where id = true;
  select count(*) into v_titulos0 from public.challenge_banners where title is not null or subtitle is not null
    or image_url is not null or alt_image_url is not null or show_alt;

  begin
    -- 1. Las seis ranuras.
    r := r || ('Hay seis ranuras|cycle,daily,forge,season,shop,weekly|' || (select string_agg(slot, ',' order by slot) from public.challenge_banners));
    foreach f in array array[
      'insert into public.challenge_banners (slot) values (''otra'')',
      'insert into public.challenge_banners (slot) values (''daily'')'
    ] loop
      begin execute f; v_msg := 'no falló'; exception when others then v_msg := 'falla'; end;
      r := r || ('Restricción: ' || f || '|falla|' || v_msg);
    end loop;

    -- 2. Límites de texto.
    foreach f in array array[
      'update public.challenge_banners set title = repeat(''x'', 80) where slot = ''daily''',
      'update public.challenge_banners set title = repeat(''x'', 81) where slot = ''daily''',
      'update public.challenge_banners set subtitle = repeat(''x'', 160) where slot = ''daily''',
      'update public.challenge_banners set subtitle = repeat(''x'', 161) where slot = ''daily''',
      'update public.challenge_banners set show_alt = null where slot = ''daily'''
    ] loop
      begin execute f; v_msg := 'no falló'; exception when check_violation or not_null_violation then v_msg := 'falla'; end;
      r := r || ('Límite: ' || split_part(split_part(f, ' set ', 2), ' where', 1) || '|' || case when f like '%x'', 80%' or f like '%x'', 160%' then 'no falló' else 'falla' end || '|' || v_msg);
    end loop;

    -- 3. game_settings.
    foreach f in array array[
      'update public.game_settings set challenges_tabs_enabled = ''{"daily": true}''::jsonb',
      'update public.game_settings set challenges_tabs_enabled = challenges_tabs_enabled || ''{"extra": true}''::jsonb',
      'update public.game_settings set challenges_tabs_enabled = challenges_tabs_enabled || ''{"daily": "si"}''::jsonb',
      'update public.game_settings set challenges_tabs_enabled = ''[]''::jsonb',
      'update public.game_settings set challenges_tabs_enabled = ''{"daily":true,"weekly":true,"cycle":true,"season":true,"shop":true,"forge":true}''::jsonb',
      'update public.game_settings set challenges_tab_label = repeat(''a'', 24)',
      'update public.game_settings set challenges_tab_label = repeat(''a'', 25)',
      'update public.game_settings set challenges_tab_label = ''''',
      'update public.game_settings set challenges_tab_label = ''   '''
    ] loop
      begin execute f; v_msg := 'no falló'; exception when check_violation then v_msg := 'falla'; end;
      r := r || ('game_settings: ' || case
          when f like '%{"daily": true}%' then 'pestañas con una sola clave'
          when f like '%"extra"%' then 'pestañas con una clave que no existe'
          when f like '%"si"%' then 'pestaña con texto en vez de true/false'
          when f like '%''[]''%' then 'pestañas que no son un objeto'
          when f like '%"forge":true%' then 'las seis pestañas en true'
          when f like '%repeat(''a'', 24)%' then 'nombre de 24 caracteres'
          when f like '%repeat(''a'', 25)%' then 'nombre de 25 caracteres'
          when f like '%= ''''' then 'nombre vacío'
          else 'nombre de solo espacios' end
        || '|' || case when f like '%"forge":true%' or f like '%repeat(''a'', 24)%' then 'no falló' else 'falla' end || '|' || v_msg);
    end loop;

    -- 3b. Colores del título y del subtítulo (migración 20261011000000_challenge_banner_colors).
    r := r || ('Colores: valor por defecto de las dos columnas|#FFFFFF y #FFFFFF|' || (select string_agg(replace(replace(column_default, '::text', ''), '''', ''), ' y ' order by column_name desc) from information_schema.columns where table_schema = 'public' and table_name = 'challenge_banners' and column_name in ('title_color', 'subtitle_color')));
    r := r || ('Colores: todos los banners tienen un #rrggbb válido|0|' || (select count(*) from public.challenge_banners where title_color !~ '^#[0-9A-Fa-f]{6}$' or subtitle_color !~ '^#[0-9A-Fa-f]{6}$'));
    foreach f in array array[
      'update public.challenge_banners set title_color = ''#ff3333'' where slot = ''daily''',
      'update public.challenge_banners set subtitle_color = ''#8100CC'' where slot = ''daily''',
      'update public.challenge_banners set title_color = ''rojo'' where slot = ''daily''',
      'update public.challenge_banners set title_color = ''#FFF'' where slot = ''daily''',
      'update public.challenge_banners set title_color = ''FF3333'' where slot = ''daily''',
      'update public.challenge_banners set subtitle_color = ''#FF33333'' where slot = ''daily''',
      'update public.challenge_banners set subtitle_color = '''' where slot = ''daily''',
      'update public.challenge_banners set subtitle_color = null where slot = ''daily'''
    ] loop
      begin execute f; v_msg := 'no falló'; exception when check_violation or not_null_violation then v_msg := 'falla'; end;
      r := r || ('Color: ' || split_part(split_part(f, ' set ', 2), ' where', 1) || '|' || case when f like '%#ff3333%' or f like '%#8100CC%' then 'no falló' else 'falla' end || '|' || v_msg);
    end loop;

    -- 3c. Disposición del contenido (migración 20261012000000_challenge_banner_layout).
    r := r || ('Disposición: valor por defecto de las dos casillas|false y false|' || (select string_agg(column_default, ' y ' order by column_name desc) from information_schema.columns where table_schema = 'public' and table_name = 'challenge_banners' and column_name in ('content_below', 'alt_content_below')));
    foreach f in array array[
      'update public.challenge_banners set content_below = true where slot = ''daily''',
      'update public.challenge_banners set alt_content_below = true where slot = ''daily''',
      'update public.challenge_banners set content_below = null where slot = ''daily''',
      'update public.challenge_banners set alt_content_below = null where slot = ''daily'''
    ] loop
      begin execute f; v_msg := 'no falló'; exception when check_violation or not_null_violation then v_msg := 'falla'; end;
      r := r || ('Disposición: ' || split_part(split_part(f, ' set ', 2), ' where', 1) || '|' || case when f like '%true%' then 'no falló' else 'falla' end || '|' || v_msg);
    end loop;

    -- 4. Permisos.
    r := r || ('challenge_banners: RLS activado y una sola política (lectura para authenticated)|sí, 1|' ||
      case when (select relrowsecurity from pg_class where oid = 'public.challenge_banners'::regclass) then 'sí' else 'no' end || ', ' ||
      (select count(*) from pg_policies where schemaname = 'public' and tablename = 'challenge_banners' and cmd = 'SELECT' and roles = '{authenticated}'));
    r := r || ('challenge_banners: anon sin ningún permiso|no|' || case when has_table_privilege('anon', 'public.challenge_banners', 'select,insert,update,delete') then 'sí' else 'no' end);
    r := r || ('challenge_banners: authenticated solo SELECT|sí, no, no, no|' ||
      case when has_table_privilege('authenticated', 'public.challenge_banners', 'select') then 'sí' else 'no' end || ', ' ||
      case when has_table_privilege('authenticated', 'public.challenge_banners', 'insert') then 'sí' else 'no' end || ', ' ||
      case when has_table_privilege('authenticated', 'public.challenge_banners', 'update') then 'sí' else 'no' end || ', ' ||
      case when has_table_privilege('authenticated', 'public.challenge_banners', 'delete') then 'sí' else 'no' end);
    r := r || ('challenge_banners: service_role con todo|sí|' || case when has_table_privilege('service_role', 'public.challenge_banners', 'select,insert,update,delete') then 'sí' else 'no' end);
    foreach rol in array array['anon', 'authenticated'] loop
      execute 'set local role ' || rol;
      begin
        perform challenges_tab_label, challenges_tabs_enabled from public.game_settings;
        v_msg := 'pudo leer';
      exception when insufficient_privilege then v_msg := 'no pudo';
      end;
      execute 'reset role';
      r := r || (rol || ' lee el nombre y las pestañas en game_settings|pudo leer|' || v_msg);
      execute 'set local role ' || rol;
      begin
        perform 1 from public.challenge_banners;
        v_msg := 'pudo leer';
      exception when insufficient_privilege then v_msg := 'no pudo';
      end;
      execute 'reset role';
      r := r || (rol || ' lee challenge_banners|' || case when rol = 'anon' then 'no pudo' else 'pudo leer' end || '|' || v_msg);
      select challenges_tab_label into v_cur from public.game_settings where id = true;
      execute 'set local role ' || rol;
      begin
        update public.game_settings set challenges_tab_label = 'cambiado por ' || rol;
      exception when insufficient_privilege then null;
      end;
      execute 'reset role';
      r := r || (rol || ' no logra cambiar game_settings|' || v_cur || '|' || (select challenges_tab_label from public.game_settings where id = true));
      execute 'set local role ' || rol;
      begin
        update public.challenge_banners set title = 'x';
      exception when insufficient_privilege then null;
      end;
      execute 'reset role';
      r := r || (rol || ' no logra cambiar challenge_banners|0|' || (select count(*) from public.challenge_banners where title = 'x'));
    end loop;

    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;  -- un error de verdad: se muestra tal cual
      end if;
  end;

  -- No quedó nada cambiado.
  r := r || ('Sin datos: game_settings quedó como estaba|sí|' || case when (select challenges_tab_label from public.game_settings where id = true) = v_label0
    and (select challenges_tabs_enabled from public.game_settings where id = true) = v_tabs0 then 'sí' else 'no' end);
  r := r || ('Sin datos: los banners quedaron como estaban|' || v_titulos0 || '|' || (select count(*) from public.challenge_banners where title is not null or subtitle is not null
    or image_url is not null or alt_image_url is not null or show_alt));
  r := r || ('Sin datos: siguen las seis ranuras|6|' || (select count(*) from public.challenge_banners));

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

select * from pg_temp.prueba_retos_pestana();
