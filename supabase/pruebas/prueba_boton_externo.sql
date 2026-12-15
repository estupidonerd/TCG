-- ============================================================================
-- PRUEBA: el botón externo de la Tienda (migración 20261026000000_shop_external_link).
-- Para el SQL Editor de PRUEBAS. NO DEJA DATOS: todo corre dentro de un bloque que siempre se
-- deshace (rollback interno provocado a propósito), así que si ya pusiste un botón en el admin,
-- sigue igual al terminar.
--
--   1. Las dos columnas existen, son de texto y aceptan nulo; no se tocó ninguna columna anterior.
--   2. La restricción: las dos nulas o las dos válidas. Rechaza solo texto, solo dirección, texto vacío
--      o de espacios, texto de 25 caracteres, http://, https:// sin nada, direcciones con espacios,
--      ftp:// y javascript:, y direcciones de más de 500 caracteres. Acepta el mínimo, el máximo de
--      texto (24, también con emojis y tildes) y una dirección de 500 exactos.
--   3. Quién lee y quién escribe: anon y authenticated leen las columnas (el botón lo ve todo el que
--      entra a la Tienda); ninguno de los dos puede cambiarlas.
-- ============================================================================

create or replace function pg_temp.como(p_rol text, p_sql text)
returns text
language plpgsql
as $fn$
declare
  v text;
begin
  execute 'set local role ' || p_rol;
  begin
    execute 'select (' || p_sql || ')::text' into v;
  exception when others then
    execute 'reset role';
    return '__error: ' || sqlerrm;
  end;
  execute 'reset role';
  return coalesce(v, 'nulo');
end;
$fn$;

-- Intenta una actualización y devuelve «aceptada» o «rechazada por la restricción» (u otro error).
create or replace function pg_temp.intento(p_set text)
returns text
language plpgsql
as $fn$
begin
  execute 'update public.game_settings set ' || p_set || ' where id = true';
  return 'aceptada';
exception
  when check_violation then return 'rechazada';
  when others then return 'otro error: ' || sqlerrm;
end;
$fn$;

create or replace function pg_temp.prueba_boton()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $fn$
declare
  r text[] := '{}';
  v_label_antes text;
  v_url_antes text;
  v_largo text := 'https://ejemplo.test/' || repeat('a', 500);
  v_txt text;
begin
  select shop_link_label, shop_link_url into v_label_antes, v_url_antes from public.game_settings where id = true;

  begin
    -- Parte limpia: sin botón.
    update public.game_settings set shop_link_label = null, shop_link_url = null where id = true;

    -- ===== 1. Las columnas =====
    r := r || ('Las dos columnas existen, son de texto y aceptan nulo|2 · 2 · 2|' ||
      (select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'game_settings' and column_name in ('shop_link_label', 'shop_link_url')) || ' · ' ||
      (select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'game_settings' and column_name in ('shop_link_label', 'shop_link_url') and data_type = 'text') || ' · ' ||
      (select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'game_settings' and column_name in ('shop_link_label', 'shop_link_url') and is_nullable = 'YES'));
    r := r || ('Las columnas de antes siguen (la pestaña de Arcade, el reloj de pruebas, el ciclo de la legendaria)|4|' ||
      (select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'game_settings'
        and column_name in ('challenges_tab_label', 'challenges_tabs_enabled', 'test_clock_offset_minutes', 'legendary_cycle_start')));
    r := r || ('Existe la restricción game_settings_shop_link_valid|1|' ||
      (select count(*) from pg_constraint where conname = 'game_settings_shop_link_valid' and conrelid = 'public.game_settings'::regclass));

    -- ===== 2. La restricción =====
    r := r || ('Sin botón (las dos nulas) es válido|aceptada|' || pg_temp.intento('shop_link_label = null, shop_link_url = null'));
    r := r || ('Solo el texto, sin dirección, se rechaza|rechazada|' || pg_temp.intento($$shop_link_label = 'Solo texto', shop_link_url = null$$));
    r := r || ('Solo la dirección, sin texto, se rechaza|rechazada|' || pg_temp.intento($$shop_link_label = null, shop_link_url = 'https://ejemplo.test'$$));
    r := r || ('Texto vacío se rechaza|rechazada|' || pg_temp.intento($$shop_link_label = '', shop_link_url = 'https://ejemplo.test'$$));
    r := r || ('Texto de solo espacios se rechaza|rechazada|' || pg_temp.intento($$shop_link_label = '   ', shop_link_url = 'https://ejemplo.test'$$));
    r := r || ('Texto de 25 caracteres se rechaza|rechazada|' || pg_temp.intento($$shop_link_label = 'Texto de veinticinco carac', shop_link_url = 'https://ejemplo.test'$$));
    r := r || ('Dirección con http:// (sin la s) se rechaza|rechazada|' || pg_temp.intento($$shop_link_label = 'Apoyo', shop_link_url = 'http://ejemplo.test'$$));
    r := r || ('Dirección «https://» sin nada después se rechaza|rechazada|' || pg_temp.intento($$shop_link_label = 'Apoyo', shop_link_url = 'https://'$$));
    r := r || ('Dirección con espacios se rechaza|rechazada|' || pg_temp.intento($$shop_link_label = 'Apoyo', shop_link_url = 'https://ejemplo test'$$));
    r := r || ('Dirección con un salto de línea se rechaza|rechazada|' || pg_temp.intento($$shop_link_label = 'Apoyo', shop_link_url = E'https://ejemplo.test\nx'$$));
    r := r || ('Dirección ftp:// se rechaza|rechazada|' || pg_temp.intento($$shop_link_label = 'Apoyo', shop_link_url = 'ftp://ejemplo.test'$$));
    r := r || ('Dirección javascript: se rechaza|rechazada|' || pg_temp.intento($$shop_link_label = 'Apoyo', shop_link_url = 'javascript:alert(1)'$$));
    r := r || ('Dirección en mayúsculas HTTPS:// se rechaza (tiene que empezar por https:// tal cual)|rechazada|' || pg_temp.intento($$shop_link_label = 'Apoyo', shop_link_url = 'HTTPS://ejemplo.test'$$));
    r := r || ('Dirección de 501 caracteres se rechaza|rechazada|' || pg_temp.intento('shop_link_label = ''Apoyo'', shop_link_url = ' || quote_literal('https://' || repeat('a', 493))));
    r := r || ('Dirección de más de 500 (con ruta larga) se rechaza|rechazada|' || pg_temp.intento('shop_link_label = ''Apoyo'', shop_link_url = ' || quote_literal(v_largo)));
    r := r || ('Nada de lo rechazado cambió la fila: sigue sin botón|nulo · nulo|' ||
      (select coalesce(shop_link_label, 'nulo') || ' · ' || coalesce(shop_link_url, 'nulo') from public.game_settings where id = true));

    r := r || ('El mínimo es válido (1 carácter y https://a.b)|aceptada|' || pg_temp.intento($$shop_link_label = 'A', shop_link_url = 'https://a.b'$$));
    r := r || ('24 caracteres justos son válidos|aceptada|' || pg_temp.intento($$shop_link_label = 'Texto de veinticuatro ca', shop_link_url = 'https://ejemplo.test/ruta?x=1#y'$$));
    r := r || ('24 caracteres con tildes y emojis (cuentan como caracteres, no bytes)|aceptada|' || pg_temp.intento($$shop_link_label = 'Apóyanos en Patreon ✨🎉', shop_link_url = 'https://ejemplo.test'$$));
    r := r || ('Una dirección de 500 exactos es válida|aceptada|' || pg_temp.intento('shop_link_label = ''Apoyo'', shop_link_url = ' || quote_literal('https://' || repeat('a', 492))));
    r := r || ('Una dirección con puerto, ruta, query y hash es válida|aceptada|' ||
      pg_temp.intento($$shop_link_label = 'Apoyo', shop_link_url = 'https://ejemplo.test:8443/a/b?c=d&e=f#g'$$));
    r := r || ('Quitar el botón (las dos a nulo) vuelve a ser válido|aceptada|' || pg_temp.intento('shop_link_label = null, shop_link_url = null'));

    -- ===== 3. Quién lee y quién escribe =====
    perform pg_temp.intento($$shop_link_label = 'Apoyo', shop_link_url = 'https://ejemplo.test/apoyo'$$);
    r := r || ('anon lee el texto y la dirección (el botón lo ve todo el que entra)|Apoyo · https://ejemplo.test/apoyo|' ||
      pg_temp.como('anon', $$select shop_link_label || ' · ' || shop_link_url from public.game_settings where id = true$$));
    r := r || ('authenticated también los lee|Apoyo · https://ejemplo.test/apoyo|' ||
      pg_temp.como('authenticated', $$select shop_link_label || ' · ' || shop_link_url from public.game_settings where id = true$$));
    -- Ni anon ni un jugador pueden cambiarlos: o falla el permiso o la política deja 0 filas.
    v_txt := pg_temp.como('anon', $$with u as (update public.game_settings set shop_link_label = 'Hackeado' where id = true returning 1) select count(*) from u$$);
    r := r || ('anon no puede cambiar el texto (permiso denegado o 0 filas)|sí|' || case when v_txt like '__error%' or v_txt = '0' then 'sí' else 'no (' || v_txt || ')' end);
    v_txt := pg_temp.como('authenticated', $$with u as (update public.game_settings set shop_link_url = 'https://malo.test' where id = true returning 1) select count(*) from u$$);
    r := r || ('Un jugador (authenticated) no puede cambiar la dirección (permiso denegado o 0 filas)|sí|' || case when v_txt like '__error%' or v_txt = '0' then 'sí' else 'no (' || v_txt || ')' end);
    r := r || ('…y la fila sigue como estaba|Apoyo · https://ejemplo.test/apoyo|' ||
      (select shop_link_label || ' · ' || shop_link_url from public.game_settings where id = true));
    r := r || ('La tabla sigue siendo de una sola fila|1|' || (select count(*) from public.game_settings));

    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;
      end if;
  end;

  -- No quedó nada.
  r := r || ('El botón quedó como estaba antes de la prueba|' || coalesce(v_label_antes, 'nulo') || ' · ' || coalesce(v_url_antes, 'nulo') || '|' ||
    (select coalesce(shop_link_label, 'nulo') || ' · ' || coalesce(shop_link_url, 'nulo') from public.game_settings where id = true));

  return query
  select i::integer,
         split_part(r[i], '|', 1),
         split_part(r[i], '|', 2),
         split_part(r[i], '|', 3),
         case when split_part(r[i], '|', 2) = split_part(r[i], '|', 3) then 'OK' else 'FALLA' end
  from generate_subscripts(r, 1) as i
  order by i;
end;
$fn$;

select * from pg_temp.prueba_boton();
