-- ============================================================================
-- PRUEBA: borrar niveles, niveles en familias manuales y quitar la marca «carta de medalla» (1.3.D, migración
-- 20261116000000_medal_delete_levels). Para el SQL Editor de PRUEBAS. NO DEJA DATOS: todo corre dentro de un bloque que
-- siempre se deshace (rollback interno provocado a propósito). Dentro de ese bloque apaga las medallas reales y aparta
-- los títulos reales, y crea cuentas, cartas, títulos y familias de mentira.
--
--   1. Borrar sin jugadores: un nivel intermedio corre los números.
--   2. El título pasa al nivel siguiente, salvo que ese ya empiece otro.
--   3. Borrar con jugadores: pide el nombre; destacada, aviso pendiente y carta de recompensa.
--   4. El único nivel: se va la medalla y su familia.
--   5. Manuales: varios niveles y dar a mano solo el elegido.
--   6. Quitar la marca de carta de medalla.
--   7. Permisos.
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

create or replace function pg_temp.borrar(p_id uuid, p_nombre text default null)
returns text
language sql
as $$ select pg_temp.err(format('public.admin_delete_medal_level(%L::uuid, %L::text)', p_id, p_nombre)); $$;

create or replace function pg_temp.nombre(p_id uuid)
returns text
language sql
as $$ select coalesce((select name from public.medals where id = p_id), 'borrado'); $$;

create or replace function pg_temp.prueba_borrar()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $$
declare
  v_s text := substr(md5(random()::text), 1, 6);
  ua uuid := gen_random_uuid(); ub uuid := gen_random_uuid(); uc uuid := gen_random_uuid();
  s1 uuid := gen_random_uuid();
  c uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  t_gran uuid; t_exp uuid;
  f_forja uuid; f_man uuid; f_una uuid;
  m_id uuid; m_otro uuid; m_uno uuid; m_dos uuid; m_tres uuid;
  v_antes_familias integer; v_antes_niveles integer; v_antes_otorgadas integer; v_antes_titulos text;
  j jsonb; txt text;
  r text[] := '{}';
begin
  select count(*) into v_antes_familias from public.medal_families;
  select count(*) into v_antes_niveles from public.medals;
  select count(*) into v_antes_otorgadas from public.user_medals;
  select string_agg(name, ',' order by id) into v_antes_titulos from public.medal_titles;

  begin
    -- ===== Datos de mentira (todo se deshace al final) =====
    update public.medals set is_active = false, level_active = false;
    update public.medal_titles set name = 'x-' || substr(id::text, 1, 8) where not is_base;
    t_gran := public.admin_save_medal_title(null, '{"name":"Gran","color_token":"acierto","sort_order":20}');
    t_exp := public.admin_save_medal_title(null, '{"name":"Experto","color_token":"rojo","sort_order":30}');
    insert into auth.users (id, email, raw_user_meta_data) values
      (ua, 'borrar-a-' || ua || '@example.invalid', '{"full_name":"Prueba A"}'),
      (ub, 'borrar-b-' || ub || '@example.invalid', '{"full_name":"Prueba B"}'),
      (uc, 'borrar-c-' || uc || '@example.invalid', '{"full_name":"Prueba C"}');
    insert into public.card_sets (id, name, slug, is_active, released_at) values (s1, 'DEL ' || v_s, 'del-' || v_s, true, public.game_now());
    for i in 1..3 loop
      insert into public.cards (id, set_id, slug, name, rarity, power, sort_order, is_active)
      values (c[i], s1, 'del-' || v_s || '-' || i, 'DEL ' || v_s || ' ' || i, 'comun', 1, 99700 + i, true);
    end loop;

    -- ======================== 1. SIN JUGADORES ========================
    f_forja := public.admin_save_medal_family(null, jsonb_build_object('name', 'Forjador', 'rule_type', 'card_count', 'levels',
      jsonb_build_array(
        jsonb_build_object('value', 1001), jsonb_build_object('value', 1010), jsonb_build_object('value', 1020),
        jsonb_build_object('value', 1100, 'starts_title_id', t_gran), jsonb_build_object('value', 1150),
        jsonb_build_object('value', 1200, 'starts_title_id', t_exp))));
    r := r || ('Punto de partida|Forjador, Forjador II, Forjador III, Gran Forjador, Gran Forjador II, Experto Forjador|' || pg_temp.nombres(f_forja));
    m_id := pg_temp.nivel(f_forja, 1010);
    r := r || ('Un nivel intermedio sin jugadores se borra sin escribir nada|sin error|' || pg_temp.borrar(m_id));
    r := r || ('…y los números siguientes se corren|Forjador, Forjador II, Gran Forjador, Gran Forjador II, Experto Forjador|' || pg_temp.nombres(f_forja));
    r := r || ('Borrar un nivel que no existe|Ese nivel no existe.|' || pg_temp.borrar(m_id));
    r := r || ('Guardar la familia sin un nivel no lo borra|Guardar no borra niveles: usa «Borrar nivel».|' ||
               pg_temp.err(format('pg_temp.guardar(%L::uuid, ''{}'', (select jsonb_agg(x) from jsonb_array_elements(pg_temp.niveles(%L::uuid)) x where (x ->> ''value'')::int <> 1020))', f_forja, f_forja)));

    -- ======================== 2. EL TÍTULO ========================
    m_id := pg_temp.nivel(f_forja, 1100);
    perform public.admin_delete_medal_level(m_id);
    r := r || ('Borrar el nivel que empieza Gran pasa el título al siguiente|Forjador, Forjador II, Gran Forjador, Experto Forjador|' || pg_temp.nombres(f_forja));
    r := r || ('…y el siguiente queda como el que lo empieza|true|' ||
               (select (starts_title_id = t_gran)::text from public.medals where id = pg_temp.nivel(f_forja, 1150)));
    perform public.admin_delete_medal_level(pg_temp.nivel(f_forja, 1150));
    r := r || ('Si el siguiente ya empieza otro título, no se le pasa|Forjador, Forjador II, Experto Forjador|' || pg_temp.nombres(f_forja));
    r := r || ('…y Experto sigue empezando ahí|true|' ||
               (select (starts_title_id = t_exp)::text from public.medals where id = pg_temp.nivel(f_forja, 1200)));
    perform public.admin_delete_medal_level(pg_temp.nivel(f_forja, 1200));
    r := r || ('El último nivel de la lista se borra sin tocar los demás|Forjador, Forjador II|' || pg_temp.nombres(f_forja));

    -- ======================== 3. CON JUGADORES ========================
    perform pg_temp.cambiar(f_forja, 1001, jsonb_build_object('reward_card_id', c[1]));
    m_id := pg_temp.nivel(f_forja, 1001);
    m_otro := pg_temp.nivel(f_forja, 1020);
    perform public.award_medal(ua, m_id);
    perform public.award_medal(ub, m_id);
    perform public.award_medal(ub, m_otro);
    perform set_config('request.jwt.claim.sub', ua::text, true);
    perform public.set_featured_medal(m_id);
    perform set_config('request.jwt.claim.sub', ub::text, true);
    perform public.set_featured_medal(m_otro);
    j := pg_temp.como(ua, 'public.get_my_medal_status()') -> 'unseen';
    r := r || ('Antes de borrar, A tiene el aviso pendiente|1|' ||
               (select count(*) from jsonb_array_elements(j) x where (x ->> 'id')::uuid = m_id));
    r := r || ('Con jugadores, sin el nombre no se borra|Alguien tiene ese nivel: para borrarlo escribe su nombre tal como aparece.|' || pg_temp.borrar(m_id));
    r := r || ('…ni con otro nombre|Alguien tiene ese nivel: para borrarlo escribe su nombre tal como aparece.|' || pg_temp.borrar(m_id, 'forjador'));
    r := r || ('…y sigue todo en su sitio|2 · Forjador|' || (select count(*) from public.user_medals where medal_id = m_id) || ' · ' || pg_temp.nombre(m_id));
    j := public.admin_delete_medal_level(m_id, 'Forjador');
    r := r || ('Con el nombre exacto se borra y dice cuántos lo tenían|2 · false · borrado|' ||
               (j ->> 'holders') || ' · ' || (j ->> 'family_deleted') || ' · ' || pg_temp.nombre(m_id));
    r := r || ('Nadie conserva la entrega|0|' || (select count(*) from public.user_medals where medal_id = m_id));
    r := r || ('A queda sin destacada y B conserva la suya|null · true|' ||
               coalesce((select featured_medal_id::text from public.profiles where id = ua), 'null') || ' · ' ||
               (select (featured_medal_id = m_otro)::text from public.profiles where id = ub));
    j := pg_temp.como(ua, 'public.get_my_medal_status()') -> 'unseen';
    r := r || ('El aviso pendiente desaparece|0|' || jsonb_array_length(coalesce(j, '[]'::jsonb)));
    r := r || ('Cerrar un aviso que ya no existe no da error|sin error|' ||
               coalesce(pg_temp.como(ua, format('(select public.mark_medal_seen(%L::uuid))', m_id)) ->> '__error', 'sin error'));
    r := r || ('El nivel que queda se renumera y se llama como el primero|Forjador|' || pg_temp.nombre(m_otro));
    r := r || ('La carta de recompensa sigue marcada como carta de medalla|true · true|' ||
               (select is_medal_reward::text from public.cards where id = c[1]) || ' · ' || public.is_card_secret(c[1])::text);
    r := r || ('…y las copias entregadas se quedan|1 · 1|' ||
               coalesce((select quantity from public.user_cards where user_id = ua and card_id = c[1]), 0) || ' · ' ||
               coalesce((select quantity from public.user_cards where user_id = ub and card_id = c[1]), 0));

    -- ======================== 4. EL ÚNICO NIVEL ========================
    f_una := public.admin_save_medal_family(null, '{"name":"Solitaria","levels":[{}]}');
    select id into m_id from public.medals where family_id = f_una;
    perform public.admin_give_medal(uc, m_id, null);
    j := public.admin_delete_medal_level(m_id, 'Solitaria');
    r := r || ('Borrar el único nivel borra la medalla y su familia|true · 0 · 0|' || (j ->> 'family_deleted') || ' · ' ||
               (select count(*) from public.medals where family_id = f_una) || ' · ' || (select count(*) from public.medal_families where id = f_una));

    -- ======================== 5. MANUALES ========================
    f_man := public.admin_save_medal_family(null, '{"name":"Artesano","levels":[{}]}');
    select id into m_uno from public.medals where family_id = f_man;
    update public.medals set level_value = null where id = m_uno;  -- como las manuales que ya existen
    perform pg_temp.agregar(f_man, jsonb_build_object('starts_title_id', t_gran));
    select id into m_dos from public.medals where family_id = f_man and id <> m_uno;
    r := r || ('Una manual admite un segundo nivel|Artesano, Gran Artesano|' || pg_temp.nombres(f_man));
    perform pg_temp.agregar(f_man, '{}');
    select id into m_tres from public.medals where family_id = f_man and id not in (m_uno, m_dos);
    r := r || ('…y un tercero, numerados en el orden en que se agregan|Artesano, Gran Artesano, Gran Artesano II · 1,2,3|' ||
               pg_temp.nombres(f_man) || ' · ' || (select string_agg(level_value::text, ',' order by level_order) from public.medals where family_id = f_man));
    r := r || ('Siguen siendo manuales, sin regla|0|' || (select count(*) from public.medals where family_id = f_man and (is_automatic or auto_rule is not null)));
    perform pg_temp.guardar(f_man);
    r := r || ('Guardar otra vez no cambia el orden|Artesano, Gran Artesano, Gran Artesano II|' || pg_temp.nombres(f_man));
    perform public.admin_give_medal(uc, m_dos, null);
    r := r || ('Dar a mano «Gran Artesano» entrega SOLO ese nivel|Gran Artesano|' ||
               coalesce((select string_agg(m.name, ', ' order by m.level_order) from public.user_medals um
                         join public.medals m on m.id = um.medal_id where um.user_id = uc and m.family_id = f_man), 'ninguno'));
    perform public.admin_delete_medal_level(m_uno);
    r := r || ('Borrar el primero de una manual: el título y el número del resto se conservan|Gran Artesano, Gran Artesano II|' || pg_temp.nombres(f_man));
    perform pg_temp.agregar(f_man, '{}');
    r := r || ('Uno nuevo va después del último|Gran Artesano, Gran Artesano II, Gran Artesano III|' || pg_temp.nombres(f_man));
    r := r || ('Una regla sin campo que varíe sigue admitiendo un solo nivel|Con ese tipo de regla la familia tiene un solo nivel.|' ||
               pg_temp.err('public.admin_save_medal_family(null, ''{"name":"X","rule_type":"time_window","rule_params":{"start":null,"end":null},"levels":[{},{}]}''::jsonb)'));

    -- ======================== 6. QUITAR LA MARCA ========================
    perform pg_temp.guardar(f_man, '{}', (
      select jsonb_agg(case when (x ->> 'id')::uuid = m_dos then x || jsonb_build_object('reward_card_id', c[2]) else x end)
      from jsonb_array_elements(pg_temp.niveles(f_man)) x));
    r := r || ('Quitar la marca a una carta que una medalla usa se rechaza|Esa carta todavía es la recompensa de una medalla: quítasela primero.|' ||
               pg_temp.err(format('public.admin_release_medal_card(%L::uuid)', c[2])));
    r := r || ('…y sigue marcada|true|' || (select is_medal_reward::text from public.cards where id = c[2]));
    txt := pg_temp.err(format('public.admin_release_medal_card(%L::uuid)', c[1]));
    r := r || ('A una que ninguna usa sí se le quita|sin error · false · false|' || txt || ' · ' ||
               (select is_medal_reward::text from public.cards where id = c[1]) || ' · ' || public.is_card_secret(c[1])::text);
    r := r || ('Una carta sin marca no se toca ni da error|sin error|' || pg_temp.err(format('public.admin_release_medal_card(%L::uuid)', c[3])));
    r := r || ('Una carta que no existe|Esa carta no existe.|' || pg_temp.err(format('public.admin_release_medal_card(%L::uuid)', gen_random_uuid())));

    -- ======================== 7. PERMISOS ========================
    foreach txt in array array['anon', 'authenticated'] loop
      perform set_config('request.jwt.claim.sub', case when txt = 'anon' then '' else ua::text end, true);
      perform set_config('request.jwt.claims', '', true);
      r := r || (txt || ' no puede borrar niveles|permission denied for function admin_delete_medal_level|' ||
                 pg_temp.con_rol(txt, format('select public.admin_delete_medal_level(%L::uuid, %L)', m_dos, 'Gran Artesano')));
      r := r || (txt || ' no puede quitar la marca|permission denied for function admin_release_medal_card|' ||
                 pg_temp.con_rol(txt, format('select public.admin_release_medal_card(%L::uuid)', c[2])));
    end loop;
    r := r || ('…y nada se borró|Gran Artesano · true|' || pg_temp.nombre(m_dos) || ' · ' || (select is_medal_reward::text from public.cards where id = c[2]));

    -- Deshace TODO lo de arriba (rollback interno a propósito).
    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;
      end if;
  end;

  r := r || ('Sin datos: cuentas de prueba que quedaron|0|' || (select count(*) from auth.users where email like 'borrar-%@example.invalid'));
  r := r || ('Sin datos: familias, niveles, entregas y títulos son los de antes|' ||
             v_antes_familias || ' · ' || v_antes_niveles || ' · ' || v_antes_otorgadas || ' · ' || v_antes_titulos || '|' ||
             (select count(*) from public.medal_families) || ' · ' || (select count(*) from public.medals) || ' · ' ||
             (select count(*) from public.user_medals) || ' · ' || (select string_agg(name, ',' order by id) from public.medal_titles));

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

select * from pg_temp.prueba_borrar();
