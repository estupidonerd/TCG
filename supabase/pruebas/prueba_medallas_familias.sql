-- ============================================================================
-- PRUEBA: medallas por familias (1.3.C, migración 20261115000000_medal_families).
-- Para el SQL Editor de PRUEBAS. NO DEJA DATOS: todo corre dentro de un bloque que siempre se deshace (rollback interno
-- provocado a propósito). Dentro de ese bloque apaga las medallas reales y aparta los títulos reales (así no importa
-- cómo los hayas renombrado), y crea cuentas, cartas, títulos y familias de mentira.
--
--   1. Lo que ya existía quedó en familias.
--   2. El nombre automático: números por grupo, títulos, insertar un nivel, nombre manual, nivel desactivado.
--   3. Validaciones de familias y niveles.
--   4. Entrega: desactivado, retroactivo al agregar un nivel, cambiar un umbral, familia apagada, manuales.
--   5. Títulos: guardar, recalcular, colores, marcas y borrar.
--   6. Lo que ve el jugador y los permisos.
-- ============================================================================

create or replace function pg_temp.como(p_uid uuid, p_sql text)
returns jsonb
language plpgsql
as $$
declare
  v jsonb;
begin
  perform set_config('request.jwt.claim.sub', p_uid::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  begin
    execute 'set local role authenticated';
    execute 'select to_jsonb(' || p_sql || ')' into v;
    execute 'reset role';
    return v;
  exception when others then
    execute 'reset role';
    return jsonb_build_object('__error', sqlerrm);
  end;
end;
$$;

-- Ejecuta algo con el rol pedido (anon o authenticated) y devuelve el error o «sin error».
create or replace function pg_temp.con_rol(p_rol text, p_sql text)
returns text
language plpgsql
as $$
begin
  begin
    execute format('set local role %I', p_rol);
    execute p_sql;
    execute 'reset role';
    return 'sin error';
  exception when others then
    execute 'reset role';
    return sqlerrm;
  end;
end;
$$;

create or replace function pg_temp.err(p_sql text)
returns text
language plpgsql
as $$
declare
  v text;
begin
  execute 'select (' || p_sql || ')::text' into v;
  return 'sin error';
exception when others then
  return sqlerrm;
end;
$$;

-- Los niveles de una familia tal como los mandaría el formulario.
create or replace function pg_temp.niveles(p_family uuid)
returns jsonb
language sql
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'value', level_value, 'starts_title_id', starts_title_id,
                  'manual_name', manual_name, 'description', description, 'reward_card_id', reward_card_id,
                  'is_active', level_active) order by level_order), '[]'::jsonb)
  from public.medals where family_id = p_family;
$$;

-- Guarda una familia cambiando lo que venga en p_cambios (y con p_niveles si se pasan).
create or replace function pg_temp.guardar(p_family uuid, p_cambios jsonb default '{}', p_niveles jsonb default null)
returns uuid
language sql
as $$
  select public.admin_save_medal_family(p_family,
    jsonb_build_object('name', f.name, 'icon_url', f.icon_url, 'rule_type', f.rule_type, 'rule_params', f.rule_params,
                       'is_active', f.is_active, 'sort_order', f.sort_order,
                       'levels', coalesce(p_niveles, pg_temp.niveles(p_family))) || p_cambios)
  from public.medal_families f where f.id = p_family;
$$;

-- Cambia un campo de los niveles que tienen ese valor.
create or replace function pg_temp.cambiar(p_family uuid, p_valor integer, p_cambios jsonb)
returns uuid
language sql
as $$
  select pg_temp.guardar(p_family, '{}', (
    select jsonb_agg(case when (n ->> 'value')::integer = p_valor then n || p_cambios else n end)
    from jsonb_array_elements(pg_temp.niveles(p_family)) n));
$$;

create or replace function pg_temp.agregar(p_family uuid, p_nivel jsonb)
returns uuid
language sql
as $$ select pg_temp.guardar(p_family, '{}', pg_temp.niveles(p_family) || jsonb_build_array(p_nivel)); $$;

create or replace function pg_temp.nombres(p_family uuid)
returns text
language sql
as $$ select string_agg(name, ', ' order by level_order) from public.medals where family_id = p_family; $$;

create or replace function pg_temp.nivel(p_family uuid, p_valor integer)
returns uuid
language sql
as $$ select id from public.medals where family_id = p_family and level_value = p_valor; $$;

-- Qué niveles de una familia tiene un jugador (sus umbrales).
create or replace function pg_temp.tiene(p_uid uuid, p_family uuid)
returns text
language sql
as $$
  select coalesce(string_agg(m.level_value::text, ',' order by m.level_value), 'ninguno')
  from public.user_medals um join public.medals m on m.id = um.medal_id
  where um.user_id = p_uid and m.family_id = p_family;
$$;

create or replace function pg_temp.prueba_familias()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $$
declare
  v_s text := substr(md5(random()::text), 1, 6);
  ua uuid := gen_random_uuid(); ub uuid := gen_random_uuid(); uc uuid := gen_random_uuid();
  s1 uuid := gen_random_uuid();
  c uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  t_base uuid; t_gran uuid; t_exp uuid; t_libre uuid;
  f_forja uuid; f_col uuid; f_man uuid; f_tw uuid;
  m_suelta uuid; m_id uuid;
  v_antes_familias integer; v_antes_titulos text; v_antes_otorgadas integer;
  j jsonb; txt text;
  r text[] := '{}';
begin
  select count(*) into v_antes_familias from public.medal_families;
  select string_agg(name, ',' order by id) into v_antes_titulos from public.medal_titles;

  begin
    -- ======================== 1. LO QUE YA EXISTÍA ========================
    r := r || ('Toda medalla tiene familia y título calculado|0|' ||
               (select count(*) from public.medals where family_id is null or title_id is null));
    r := r || ('Coleccionista es una familia de card_count con sus tres niveles|3 · threshold|' ||
               (select count(*) from public.medals m join public.medal_families f on f.id = m.family_id where f.slug = 'coleccionista') || ' · ' ||
               coalesce((select level_field from public.medal_families where slug = 'coleccionista'), 'ninguno'));
    r := r || ('Los umbrales de Coleccionista siguen siendo sus reglas|25 · 50 · 100|' ||
               (select string_agg(m.auto_rule ->> 'threshold', ' · ' order by m.level_order)
                from public.medals m join public.medal_families f on f.id = m.family_id where f.slug = 'coleccionista'));
    r := r || ('Hay un solo «Sin título», sin marca|1 · 0|' || (select count(*) from public.medal_titles where is_base) || ' · ' ||
               (select count(*) from public.medal_titles where is_base and mark_url is not null));

    -- ===== Datos de mentira (todo se deshace al final) =====
    update public.medals set is_active = false, level_active = false;
    update public.medal_titles set name = 'x-' || substr(id::text, 1, 8) where not is_base;
    select id into t_base from public.medal_titles where is_base;
    update public.medal_titles set color_token = 'sin_tinte', color_hex = null, intensity = 100 where id = t_base;
    t_gran := public.admin_save_medal_title(null, '{"name":"Gran","color_token":"acierto","mark_url":"/marcas-titulos/gran.webp","sort_order":20}');
    t_exp := public.admin_save_medal_title(null, '{"name":"Experto","color_token":"rojo","mark_url":"/marcas-titulos/experto.webp","sort_order":30}');
    insert into auth.users (id, email, raw_user_meta_data) values
      (ua, 'fam-a-' || ua || '@example.invalid', '{"full_name":"Prueba A"}'),
      (ub, 'fam-b-' || ub || '@example.invalid', '{"full_name":"Prueba B"}'),
      (uc, 'fam-c-' || uc || '@example.invalid', '{"full_name":"Prueba C"}');
    insert into public.card_sets (id, name, slug, is_active, released_at) values (s1, 'FAM ' || v_s, 'fam-' || v_s, true, public.game_now());
    for i in 1..5 loop
      insert into public.cards (id, set_id, slug, name, rarity, power, sort_order, is_active)
      values (c[i], s1, 'fam-' || v_s || '-' || i, 'FAM ' || v_s || ' ' || i, 'comun', 1, 99800 + i, true);
    end loop;

    -- ======================== 2. EL NOMBRE AUTOMÁTICO ========================
    f_forja := public.admin_save_medal_family(null, jsonb_build_object('name', 'Forjador', 'rule_type', 'card_count',
      'levels', '[{"value":1000},{"value":1001},{"value":1002}]'::jsonb));
    r := r || ('Tres niveles sin título: el primero va sin número y los demás con II y III|Forjador, Forjador II, Forjador III|' || pg_temp.nombres(f_forja));
    perform pg_temp.guardar(f_forja, '{}', (
      select jsonb_agg(x || jsonb_build_object('value', case (x ->> 'value')::integer when 1000 then 1 when 1001 then 10 else 20 end))
      from jsonb_array_elements(pg_temp.niveles(f_forja)) x));
    r := r || ('Cambiar los umbrales a 1, 10 y 20 no cambia los nombres|Forjador, Forjador II, Forjador III|' || pg_temp.nombres(f_forja));
    perform pg_temp.agregar(f_forja, jsonb_build_object('value', 100, 'starts_title_id', t_gran));
    r := r || ('Un nivel en 100 que empieza Gran|Forjador, Forjador II, Forjador III, Gran Forjador|' || pg_temp.nombres(f_forja));
    perform pg_temp.agregar(f_forja, '{"value":150}');
    r := r || ('Un nivel en 150 sigue el grupo de Gran|Gran Forjador II|' || (select name from public.medals where id = pg_temp.nivel(f_forja, 150)));
    perform pg_temp.agregar(f_forja, jsonb_build_object('value', 200, 'starts_title_id', t_exp));
    r := r || ('Un nivel en 200 que empieza Experto|Forjador, Forjador II, Forjador III, Gran Forjador, Gran Forjador II, Experto Forjador|' || pg_temp.nombres(f_forja));
    perform pg_temp.agregar(f_forja, '{"value":15}');
    r := r || ('Insertar un nivel en 15 corre los números del primer grupo|Forjador, Forjador II, Forjador III, Forjador IV, Gran Forjador, Gran Forjador II, Experto Forjador|' || pg_temp.nombres(f_forja));
    r := r || ('…y el que era III (umbral 20) ahora es IV|Forjador IV|' || (select name from public.medals where id = pg_temp.nivel(f_forja, 20)));
    r := r || ('Cada nivel lleva su regla y su número de grupo|{"type": "card_count", "threshold": 150} · 2|' ||
               (select auto_rule::text || ' · ' || group_number from public.medals where id = pg_temp.nivel(f_forja, 150)));
    perform pg_temp.cambiar(f_forja, 10, '{"manual_name":"Aprendiz"}');
    r := r || ('Un nombre manual reemplaza solo el texto: el nivel conserva su número|Aprendiz · 2 · Forjador III|' ||
               (select name || ' · ' || group_number from public.medals where id = pg_temp.nivel(f_forja, 10)) || ' · ' ||
               (select name from public.medals where id = pg_temp.nivel(f_forja, 15)));
    perform pg_temp.cambiar(f_forja, 10, '{"manual_name":""}');
    r := r || ('Vaciar el nombre manual devuelve el automático|Forjador II|' || (select name from public.medals where id = pg_temp.nivel(f_forja, 10)));
    perform pg_temp.cambiar(f_forja, 10, '{"is_active":false}');
    r := r || ('Un nivel desactivado conserva su número: los siguientes no se renombran|Forjador II · Forjador III · false|' ||
               (select name from public.medals where id = pg_temp.nivel(f_forja, 10)) || ' · ' ||
               (select name from public.medals where id = pg_temp.nivel(f_forja, 15)) || ' · ' ||
               (select is_active::text from public.medals where id = pg_temp.nivel(f_forja, 10)));
    perform pg_temp.guardar(f_forja, '{"name":"Herrero"}');
    r := r || ('Renombrar la familia recalcula todos|Herrero, Herrero II, Herrero III, Herrero IV, Gran Herrero, Gran Herrero II, Experto Herrero|' || pg_temp.nombres(f_forja));

    -- ======================== 3. VALIDACIONES ========================
    r := r || ('Dos niveles con el mismo valor se rechazan|Hay dos niveles con el mismo valor.|' ||
               pg_temp.err(format('pg_temp.agregar(%L::uuid, ''{"value":20}''::jsonb)', f_forja)));
    r := r || ('Un título no puede empezar dos veces en la familia|Un título solo puede empezar una vez en la familia.|' ||
               pg_temp.err(format('pg_temp.agregar(%L::uuid, %L::jsonb)', f_forja, jsonb_build_object('value', 300, 'starts_title_id', t_gran)::text)));
    r := r || ('«Sin título» no se puede elegir como título que empieza|Ese título no existe.|' ||
               pg_temp.err(format('pg_temp.agregar(%L::uuid, %L::jsonb)', f_forja, jsonb_build_object('value', 300, 'starts_title_id', t_base)::text)));
    r := r || ('Un nivel sin valor se rechaza|Cada nivel necesita un número entero mayor que cero.|' ||
               pg_temp.err(format('pg_temp.agregar(%L::uuid, ''{}''::jsonb)', f_forja)));
    r := r || ('Guardar no borra niveles|Guardar no borra niveles: usa «Borrar nivel».|' ||
               pg_temp.err(format('pg_temp.guardar(%L::uuid, ''{}'', (select jsonb_agg(x) from jsonb_array_elements(pg_temp.niveles(%L::uuid)) x where (x ->> ''value'')::int <> 20))', f_forja, f_forja)));
    r := r || ('Un nombre de más de 60 letras se rechaza|sí|' ||
               case when pg_temp.err(format('pg_temp.guardar(%L::uuid, jsonb_build_object(''name'', repeat(''x'', 58)))', f_forja))
                    like 'Hay un nombre de medalla que pasa de 60 letras:%' then 'sí' else 'no' end);
    r := r || ('…y no deja nada a medias|Herrero|' || (select name from public.medal_families where id = f_forja));
    r := r || ('Una regla sin campo que varíe admite un solo nivel|Con ese tipo de regla la familia tiene un solo nivel.|' ||
               pg_temp.err('public.admin_save_medal_family(null, ''{"name":"X","rule_type":"time_window","rule_params":{"start":null,"end":null},"levels":[{},{}]}''::jsonb)'));
    r := r || ('Una familia sin niveles se rechaza|Agrega al menos un nivel.|' ||
               pg_temp.err('public.admin_save_medal_family(null, ''{"name":"X","levels":[]}''::jsonb)'));
    r := r || ('Un tipo de regla desconocido se rechaza|Ese tipo de regla no existe.|' ||
               pg_temp.err('public.admin_save_medal_family(null, ''{"name":"X","rule_type":"nada","levels":[{}]}''::jsonb)'));
    r := r || ('El ícono tiene que ser de la carpeta de medallas|El ícono tiene que ser un archivo subido a la carpeta de medallas.|' ||
               pg_temp.err('public.admin_save_medal_family(null, ''{"name":"X","icon_url":"https://ejemplo.test/x.png","levels":[{}]}''::jsonb)'));
    m_id := gen_random_uuid();
    perform pg_temp.guardar(f_forja, jsonb_build_object('icon_url', 'https://ejemplo.test/storage/v1/object/public/card-images/medals/' || m_id || '.png'));
    r := r || ('El ícono de la familia se copia a todos sus niveles|7 · 1|' ||
               (select count(icon_url) || ' · ' || count(distinct icon_url) from public.medals where family_id = f_forja));
    r := r || ('admin_save_medal no edita un nivel de una familia de varios|Esa medalla es un nivel de una familia: edítala desde su familia.|' ||
               pg_temp.err(format('public.admin_save_medal(%L::uuid, ''{"name":"X","is_automatic":false}''::jsonb)', pg_temp.nivel(f_forja, 1))));
    m_suelta := public.admin_save_medal(null, '{"name":"Suelta","is_automatic":false}');
    r := r || ('admin_save_medal crea la medalla en su propia familia de un nivel|Suelta · manual · 1|' ||
               (select f.name || ' · ' || coalesce(f.rule_type, 'manual') || ' · ' || (select count(*) from public.medals x where x.family_id = f.id)
                from public.medals m join public.medal_families f on f.id = m.family_id where m.id = m_suelta));

    -- ======================== 4. ENTREGA ========================
    f_col := public.admin_save_medal_family(null, jsonb_build_object('name', 'Juntador', 'rule_type', 'card_count',
      'levels', '[{"value":1},{"value":3}]'::jsonb));
    perform public.grant_cards_to_user(ua, jsonb_build_array(jsonb_build_object('card_id', c[1], 'quantity', 1)));
    r := r || ('Con 1 carta recibe el nivel de 1|1|' || pg_temp.tiene(ua, f_col));
    perform public.grant_cards_to_user(ua, jsonb_build_array(jsonb_build_object('card_id', c[2], 'quantity', 1), jsonb_build_object('card_id', c[3], 'quantity', 1)));
    r := r || ('Con 3 cartas recibe también el de 3|1,3|' || pg_temp.tiene(ua, f_col));
    perform public.grant_cards_to_user(ub, jsonb_build_array(jsonb_build_object('card_id', c[1], 'quantity', 1)));
    perform pg_temp.agregar(f_col, '{"value":2}');
    r := r || ('Agregar un nivel no lo otorga solo al guardar|1,3|' || pg_temp.tiene(ua, f_col));
    select count(*) into v_antes_otorgadas from public.user_medals um join public.medals m on m.id = um.medal_id where m.family_id = f_col;
    j := public.admin_reevaluate_medal_family(f_col);
    r := r || ('«Volver a evaluar» lo otorga a quien ya lo cumple, y a nadie más|1,2,3 · 1|' || pg_temp.tiene(ua, f_col) || ' · ' || pg_temp.tiene(ub, f_col));
    r := r || ('…y cuenta lo que de verdad otorgó (incluidas las cuentas reales), sin fallas|true · 0|' ||
               ((j ->> 'awarded')::int = (select count(*) from public.user_medals um join public.medals m on m.id = um.medal_id where m.family_id = f_col) - v_antes_otorgadas)::text ||
               ' · ' || (j ->> 'failed'));
    r := r || ('Volver a evaluar otra vez no otorga nada|0|' || (public.admin_reevaluate_medal_family(f_col) ->> 'awarded'));
    r := r || ('Los nombres tras insertar el nivel de 2|Juntador, Juntador II, Juntador III|' || pg_temp.nombres(f_col));
    perform pg_temp.agregar(f_col, '{"value":4}');
    perform public.grant_cards_to_user(ua, jsonb_build_array(jsonb_build_object('card_id', c[4], 'quantity', 1)));
    r := r || ('Un nivel nuevo también se otorga en la siguiente entrega de cartas|1,2,3,4|' || pg_temp.tiene(ua, f_col));
    perform pg_temp.cambiar(f_col, 4, '{"is_active":false}');
    r := r || ('Desactivar un nivel: quien lo tenía lo conserva|1,2,3,4|' || pg_temp.tiene(ua, f_col));
    perform public.grant_cards_to_user(ub, jsonb_build_array(jsonb_build_object('card_id', c[2], 'quantity', 1), jsonb_build_object('card_id', c[3], 'quantity', 1), jsonb_build_object('card_id', c[4], 'quantity', 1)));
    perform public.admin_reevaluate_medal_family(f_col);
    r := r || ('…y no se le entrega a nadie más, ni con «Volver a evaluar»|1,2,3|' || pg_temp.tiene(ub, f_col));
    perform pg_temp.cambiar(f_col, 4, '{"is_active":true, "value":5}');
    perform public.grant_cards_to_user(ub, jsonb_build_array(jsonb_build_object('card_id', c[5], 'quantity', 1)));
    r := r || ('Cambiar un umbral vale para la siguiente entrega (B llega a 5)|1,2,3,5|' || pg_temp.tiene(ub, f_col));
    perform pg_temp.guardar(f_col, '{"is_active":false}');
    r := r || ('Apagar la familia apaga sus niveles y conserva lo otorgado|0 · 1,2,3,5|' ||
               (select count(*) from public.medals where family_id = f_col and is_active) || ' · ' || pg_temp.tiene(ub, f_col));
    r := r || ('…y «Volver a evaluar» la rechaza|Esa familia está desactivada.|' || pg_temp.err(format('public.admin_reevaluate_medal_family(%L::uuid)', f_col)));
    perform public.grant_cards_to_user(uc, jsonb_build_array(jsonb_build_object('card_id', c[1], 'quantity', 1)));
    r := r || ('…ni se entrega con cartas nuevas|ninguno|' || pg_temp.tiene(uc, f_col));
    perform pg_temp.guardar(f_col, '{"is_active":true}');
    f_tw := public.admin_save_medal_family(null, '{"name":"Evento","rule_type":"time_window","rule_params":{"start":null,"end":null},"levels":[{}]}');
    r := r || ('Una familia de fechas se revisa con su botón|true|' ||
               ((public.admin_reevaluate_medal_family(f_tw) ->> 'awarded')::int >= 3)::text);
    f_man := public.admin_save_medal_family(null, jsonb_build_object('name', 'Artesano', 'levels', jsonb_build_array(
      jsonb_build_object('starts_title_id', t_gran, 'reward_card_id', c[5]))));
    r := r || ('Una familia manual de un nivel con título|Gran Artesano · false|' ||
               (select name || ' · ' || is_automatic::text from public.medals where family_id = f_man));
    r := r || ('Su carta de recompensa queda marcada|true|' || (select is_medal_reward::text from public.cards where id = c[5]));
    r := r || ('Una manual no se revisa|Las medallas manuales no se revisan: se otorgan a mano.|' ||
               pg_temp.err(format('public.admin_reevaluate_medal_family(%L::uuid)', f_man)));
    select id into m_id from public.medals where family_id = f_man;
    perform public.admin_give_medal(uc, m_id, null);

    -- ======================== 5. TÍTULOS ========================
    perform public.admin_save_medal_title(t_gran, '{"name":"Enorme","color_token":"violeta","mark_url":"/marcas-titulos/gran.webp"}');
    r := r || ('Renombrar un título recalcula todas las familias|Enorme Herrero · Enorme Artesano|' ||
               (select name from public.medals where id = pg_temp.nivel(f_forja, 100)) || ' · ' || (select name from public.medals where id = m_id));
    perform public.admin_save_medal_title(t_base, '{"name":"Otro","color_token":"custom","color_hex":"#112233","mark_url":"/marcas-titulos/gran.webp","intensity":60}');
    r := r || ('«Sin título» solo cambia de color e intensidad|Sin título · null · custom · #112233 · 60|' ||
               (select name || ' · ' || coalesce(mark_url, 'null') || ' · ' || color_token || ' · ' || color_hex || ' · ' || intensity
                from public.medal_titles where id = t_base));
    r := r || ('…y sus niveles siguen sin título en el nombre|Herrero|' || (select name from public.medals where id = pg_temp.nivel(f_forja, 1)));
    perform public.admin_save_medal_title(t_base, '{"color_token":"sin_tinte"}');
    r := r || ('Un color personalizado sin hex se rechaza|El color personalizado va como #RRGGBB.|' ||
               pg_temp.err(format('public.admin_save_medal_title(%L::uuid, ''{"name":"Experto","color_token":"custom"}''::jsonb)', t_exp)));
    r := r || ('Un color fuera de la lista se rechaza|Elige un color de la lista.|' ||
               pg_temp.err(format('public.admin_save_medal_title(%L::uuid, ''{"name":"Experto","color_token":"verde"}''::jsonb)', t_exp)));
    r := r || ('«Sin tinte» es solo para «Sin título»|Elige un color de la lista.|' ||
               pg_temp.err(format('public.admin_save_medal_title(%L::uuid, ''{"name":"Experto","color_token":"sin_tinte"}''::jsonb)', t_exp)));
    r := r || ('Una marca SVG o de otro sitio se rechaza|La marca tiene que ser un archivo subido a la carpeta de medallas. · La marca tiene que ser un archivo subido a la carpeta de medallas.|' ||
               pg_temp.err(format('public.admin_save_medal_title(%L::uuid, ''{"name":"Experto","mark_url":"/marcas-titulos/x.svg"}''::jsonb)', t_exp)) || ' · ' ||
               pg_temp.err(format('public.admin_save_medal_title(%L::uuid, ''{"name":"Experto","mark_url":"https://ejemplo.test/x.png"}''::jsonb)', t_exp)));
    r := r || ('Dos títulos no se llaman igual|Ya hay un título con ese nombre.|' ||
               pg_temp.err('public.admin_save_medal_title(null, ''{"name":"experto"}''::jsonb)'));
    r := r || ('La intensidad va de 0 a 100|La intensidad va de 0 a 100.|' ||
               pg_temp.err(format('public.admin_save_medal_title(%L::uuid, ''{"name":"Experto","intensity":101}''::jsonb)', t_exp)));
    r := r || ('Un título en uso no se borra|Ese título lo usa una familia: quítalo de sus niveles primero.|' ||
               pg_temp.err(format('public.admin_delete_medal_title(%L::uuid)', t_gran)));
    r := r || ('«Sin título» no se borra|«Sin título» no se puede borrar.|' || pg_temp.err(format('public.admin_delete_medal_title(%L::uuid)', t_base)));
    t_libre := public.admin_save_medal_title(null, '{"name":"Libre"}');
    perform public.admin_delete_medal_title(t_libre);
    r := r || ('Un título sin usar sí se borra|0|' || (select count(*) from public.medal_titles where id = t_libre));

    -- ======================== 6. LO QUE VE EL JUGADOR ========================
    select x into j from jsonb_array_elements(pg_temp.como(uc, 'public.get_my_medals()') -> 'medals') x where (x ->> 'id')::uuid = m_id;
    r := r || ('get_my_medals: nombre, familia, número, marca y color|Enorme Artesano · Artesano · 1 · /marcas-titulos/gran.webp · violeta|' ||
               concat_ws(' · ', j ->> 'name', j ->> 'family_name', j ->> 'group_number', j ->> 'mark_url', j ->> 'color_token'));
    j := pg_temp.como(uc, 'public.get_my_medal_status()') -> 'unseen';
    r := r || ('La animación recibe la marca y el color del nivel|violeta|' ||
               coalesce((select x ->> 'color_token' from jsonb_array_elements(j) x where (x ->> 'id')::uuid = m_id), 'nada'));
    perform set_config('request.jwt.claim.sub', uc::text, true);
    perform public.set_featured_medal(m_id);
    j := pg_temp.como(ua, format('(select jsonb_agg(to_jsonb(f)) from public.get_featured_medals(array[%L]::uuid[]) f)', uc));
    r := r || ('get_featured_medals: otro jugador ve nombre y tinte de la destacada|Enorme Artesano · violeta · 100|' ||
               concat_ws(' · ', j -> 0 ->> 'name', j -> 0 ->> 'color_token', j -> 0 ->> 'intensity'));
    j := pg_temp.como(uc, 'public.get_my_medals()');
    r := r || ('Los niveles no ganados no aparecen ni por nombre|0|' ||
               (select count(*) from public.medals m where m.family_id = f_forja
                and not exists (select 1 from public.user_medals um where um.user_id = uc and um.medal_id = m.id)
                and exists (select 1 from jsonb_array_elements(j -> 'medals') x where x ->> 'name' = m.name)));

    r := r || ('anon no lee las tablas nuevas|permission denied for table medal_families · permission denied for table medal_titles|' ||
               pg_temp.con_rol('anon', 'select * from public.medal_families') || ' · ' || pg_temp.con_rol('anon', 'select * from public.medal_titles'));
    r := r || ('authenticated no lee las tablas nuevas|permission denied for table medal_families · permission denied for table medal_titles|' ||
               pg_temp.con_rol('authenticated', 'select * from public.medal_families') || ' · ' || pg_temp.con_rol('authenticated', 'select * from public.medal_titles'));
    r := r || ('…ni medals|permission denied for table medals|' || pg_temp.con_rol('authenticated', 'select name from public.medals'));
    r := r || ('…ni escriben|permission denied for table medal_families · permission denied for table medal_titles|' ||
               pg_temp.con_rol('authenticated', 'update public.medal_families set name = ''x''') || ' · ' ||
               pg_temp.con_rol('authenticated', 'delete from public.medal_titles'));
    select string_agg(p.proname, ', ' order by p.proname) into txt
    from pg_proc p
    where p.pronamespace = 'public'::regnamespace
      and p.proname in ('medal_rule_level_field', 'medal_family_recompute', 'medal_family_sync_from_level', 'admin_save_medal_family',
                        'admin_reevaluate_medal_family', 'admin_save_medal_title', 'admin_delete_medal_title')
      and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute')
           or not has_function_privilege('service_role', p.oid, 'execute'));
    r := r || ('Las funciones nuevas son solo del servidor|ninguna|' || coalesce(txt, 'ninguna'));

    -- Deshace TODO lo de arriba (rollback interno a propósito).
    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;
      end if;
  end;

  r := r || ('Sin datos: cuentas de prueba que quedaron|0|' || (select count(*) from auth.users where email like 'fam-%@example.invalid'));
  r := r || ('Sin datos: las familias y los títulos son los de antes|' || v_antes_familias || ' · ' || v_antes_titulos || '|' ||
             (select count(*) from public.medal_families) || ' · ' || (select string_agg(name, ',' order by id) from public.medal_titles));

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

select * from pg_temp.prueba_familias();
