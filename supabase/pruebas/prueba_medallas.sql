-- ============================================================================
-- PRUEBA: medallas (1.3, migraciones 20261108000000_medals y 20261109000000_medals_hooks).
-- Para el SQL Editor de PRUEBAS. NO DEJA DATOS: todo corre dentro de un bloque que siempre se deshace (rollback interno
-- provocado a propósito). Crea cuentas, expansiones, cartas, sobres y medallas de mentira dentro de ese bloque; apaga las
-- cartas reales y las medallas de la semilla SOLO dentro del bloque para que nada de lo real interfiera.
--
--   1. La semilla (7 medallas) y las reglas: el validador y el despachador (cartas distintas, cartas específicas, ventana
--      de tiempo con el día final completo en hora de Colombia, tipo desconocido).
--   2. El admin: crear y editar, validaciones, la carta de recompensa se marca sola (y se desmarca), medallas manuales
--      (otorgar con nota y carta, quitar), «Volver a evaluar ahora».
--   3. El evaluador: se dispara al entregar cartas (grant_cards_to_user), al abrir un sobre (open_pack_for_user) y al
--      aceptar un intercambio (las dos partes); otorga una sola vez; entrega la carta de recompensa también inactiva;
--      la recursión (la carta de una medalla completa otra) se corta sin repetir ni colgarse; un fallo del evaluador
--      nunca deshace la entrega que lo disparó.
--   4. Cartas de medalla: cuentan como secretas, nunca salen en sobres ni en el premio por defecto de las temporadas, no
--      las ve quien no las tiene, no cuentan en los anillos hasta conseguirlas.
--   5. Medallas desactivadas: no se entregan por ningún camino y quien ya las tiene las conserva.
--   6. La medalla destacada y lo que ve cada jugador (get_my_medals, get_my_medal_status, mark_medal_seen,
--      get_featured_medals): solo lo propio; lo ajeno solo por la función de destacadas.
--   7. Permisos y RLS (y 8, al final): nadie del navegador escribe y NADIE lo lee: ni anon ni authenticated leen medals (ni nombre, ni
--      descripción, ni ícono, ni la regla ni la carta de recompensa) ni user_medals (ni la nota); un jugador solo ve lo que
--      ganó, por funciones. Y 4b: las cartas de medalla activas no salen por ningún sorteo (sobres y reserva, carta misteriosa,
--      sobres de la tienda, carta de la semana, forja con resultado, variante y consuelo, premios de temporada por defecto).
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

-- Ejecuta una llamada como jugador (sin leer su resultado: sirve para funciones void). Devuelve el error o «sin error».
create or replace function pg_temp.exec_as(p_uid uuid, p_sql text)
returns text
language plpgsql
as $$
begin
  perform set_config('request.jwt.claim.sub', p_uid::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  begin
    execute 'set local role authenticated';
    execute 'select ' || p_sql;
    execute 'reset role';
    return 'sin error';
  exception when others then
    execute 'reset role';
    return sqlerrm;
  end;
end;
$$;

-- Igual pero como un navegador sin sesión (rol anon).
create or replace function pg_temp.exec_anon(p_sql text)
returns text
language plpgsql
as $$
begin
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claims', '', true);
  begin
    execute 'set local role anon';
    execute p_sql;
    execute 'reset role';
    return 'sin error';
  exception when others then
    execute 'reset role';
    return sqlerrm;
  end;
end;
$$;

-- Ejecuta una consulta cualquiera como jugador y devuelve el error o «sin error».
create or replace function pg_temp.sql_as(p_uid uuid, p_sql text)
returns text
language plpgsql
as $$
begin
  perform set_config('request.jwt.claim.sub', p_uid::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  begin
    execute 'set local role authenticated';
    execute p_sql;
    execute 'reset role';
    return 'sin error';
  exception when others then
    execute 'reset role';
    return sqlerrm;
  end;
end;
$$;

-- Llama como un navegador SIN sesión (auth.uid() nulo), con el rol authenticated. Devuelve el error o «sin error».
create or replace function pg_temp.sin_sesion(p_sql text)
returns text
language plpgsql
as $$
begin
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claims', '', true);
  begin
    execute 'set local role authenticated';
    execute 'select ' || p_sql;
    execute 'reset role';
    return 'sin error';
  exception when others then
    execute 'reset role';
    return sqlerrm;
  end;
end;
$$;

-- Una consulta que devuelve un número, ejecutada como jugador.
create or replace function pg_temp.num_as(p_uid uuid, p_sql text)
returns text
language plpgsql
as $$
declare
  v text;
begin
  perform set_config('request.jwt.claim.sub', p_uid::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  begin
    execute 'set local role authenticated';
    execute p_sql into v;
    execute 'reset role';
    return v;
  exception when others then
    execute 'reset role';
    return 'ERROR: ' || sqlerrm;
  end;
end;
$$;

-- El mensaje de error de una llamada hecha como el dueño (postgres), o «sin error». NO deshace lo que hizo.
create or replace function pg_temp.err(p_sql text)
returns text
language plpgsql
as $$
begin
  begin
    execute 'select ' || p_sql;
    return 'sin error';
  exception when others then
    return sqlerrm;
  end;
end;
$$;

create or replace function pg_temp.qty(p_uid uuid, p_card uuid)
returns integer
language sql
as $$ select coalesce((select quantity from public.user_cards where user_id = p_uid and card_id = p_card), 0)::integer; $$;

create or replace function pg_temp.tiene(p_uid uuid, p_medal uuid)
returns integer
language sql
as $$ select count(*)::integer from public.user_medals where user_id = p_uid and medal_id = p_medal; $$;

create or replace function pg_temp.n_medallas(p_uid uuid)
returns integer
language sql
as $$ select count(*)::integer from public.user_medals where user_id = p_uid; $$;

-- Fuerza un resultado de la forja (pesos y topes), como lo hace prueba_forja.sql.
create or replace function pg_temp.forzar_forja(p_resultado text)
returns void
language plpgsql
as $$
begin
  update public.game_settings
  set forge_odds = jsonb_set(jsonb_set(forge_odds, '{weights}', jsonb_build_object(
        'fail', case when p_resultado = 'fail' then 1 else 0 end,
        'variant', case when p_resultado = 'variant' then 1 else 0 end,
        'rare', case when p_resultado = 'rare' then 1 else 0 end,
        'epic', case when p_resultado = 'epic' then 1 else 0 end)),
      '{caps}', jsonb_build_object(
        'rare', case when p_resultado = 'rare' then 40 else 0 end,
        'epic', case when p_resultado = 'epic' then 15 else 0 end));
end;
$$;

-- Las cartas que se ponen en la forja, listas para llamar a forge_cards.
create or replace function pg_temp.forja(p_uid uuid, p_card uuid, p_qty integer)
returns jsonb
language sql
as $$
  select pg_temp.como(p_uid, format('public.forge_cards(%L::jsonb)',
    jsonb_build_array(jsonb_build_object('card_id', p_card, 'quantity', p_qty))::text));
$$;

-- Guarda una medalla con admin_save_medal y devuelve su id.
create or replace function pg_temp.crear(p_data jsonb)
returns uuid
language sql
as $$ select public.admin_save_medal(null, p_data); $$;

-- La medalla destacada de otros, como arreglo json (la función devuelve filas).
create or replace function pg_temp.destacadas(p_uid uuid, p_ids uuid[])
returns jsonb
language sql
as $$
  select pg_temp.como(p_uid, format('(select coalesce(jsonb_agg(to_jsonb(f)), ''[]''::jsonb) from public.get_featured_medals(%L::uuid[]) f)', p_ids));
$$;

create or replace function pg_temp.prueba_medallas()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $$
declare
  v_s text := substr(md5(random()::text), 1, 6);
  ua uuid := gen_random_uuid(); ub uuid := gen_random_uuid(); uc uuid := gen_random_uuid();
  ud uuid := gen_random_uuid(); ue uuid := gen_random_uuid(); uf uuid := gen_random_uuid(); ug uuid := gen_random_uuid();
  t1 uuid := gen_random_uuid(); t2 uuid := gen_random_uuid(); t3 uuid := gen_random_uuid(); t4 uuid := gen_random_uuid();
  s1 uuid := gen_random_uuid(); s2 uuid := gen_random_uuid(); s3 uuid := gen_random_uuid();
  a1 uuid := gen_random_uuid(); a2 uuid := gen_random_uuid(); a3 uuid := gen_random_uuid();
  a4 uuid := gen_random_uuid(); a5 uuid := gen_random_uuid(); a6 uuid := gen_random_uuid();
  rc1 uuid := gen_random_uuid(); rc3 uuid := gen_random_uuid(); rc4 uuid := gen_random_uuid(); nm uuid := gen_random_uuid();
  e1 uuid := gen_random_uuid(); e2 uuid := gen_random_uuid(); l1 uuid := gen_random_uuid(); l2 uuid := gen_random_uuid();
  r2 uuid := gen_random_uuid();
  m_rew uuid; m_chain uuid; m_cnt3 uuid; m_spec uuid; m_inact uuid; m_man uuid; m_manrew uuid; m_tw uuid;
  m_trc uuid; m_trd uuid; m_pe uuid; m_pl uuid; m_pr uuid; m_hold uuid; m_dup uuid; m_auto_man uuid;
  p_open uuid; p_med uuid; p_solo_med uuid;
  v_seed_ids uuid[];
  j jsonb; j2 jsonb; txt text; txt2 text; iv integer;
  v_trade uuid; v_w timestamptz;
  v_keys text; v_act_antes integer; v_med_antes integer;
  v_cnt integer; v_cnt2 integer; v_rc3_drawn integer; v_old_rc uuid;
  v_activas_antes integer;
  ux uuid := gen_random_uuid(); p_res uuid; vm uuid := gen_random_uuid(); vn uuid := gen_random_uuid();
  i_pk uuid; i_mis uuid; v_cod text;
  v_old_odds jsonb; v_fmin integer; v_fmax integer; v_fkeep integer; v_allow boolean; v_off integer;
  v_extra text;
  r text[] := '{}';
begin
  select count(*) into v_activas_antes from public.cards where is_active;
  select count(*) into v_med_antes from public.medals;

  begin
    -- ======================== 0. LA SEMILLA ========================
    -- Solo las siete de fábrica: en un proyecto donde ya se editó el catálogo hay medallas propias además de estas.
    r := r || ('Semilla: las 7 medallas, en su orden|Coleccionista, Coleccionista II, Coleccionista III, Beta, Artista, Gran artista, Patreon|' ||
               (select string_agg(name, ', ' order by sort_order) from public.medals where slug = any (array['coleccionista-i', 'coleccionista-ii', 'coleccionista-iii', 'beta', 'artista', 'gran-artista', 'patreon'])));
    r := r || ('Semilla: las 4 automáticas y las 3 manuales|4 · 3|' ||
               (select count(*) from public.medals where is_automatic and slug = any (array['coleccionista-i', 'coleccionista-ii', 'coleccionista-iii', 'beta', 'artista', 'gran-artista', 'patreon'])) || ' · ' || (select count(*) from public.medals where not is_automatic and slug = any (array['coleccionista-i', 'coleccionista-ii', 'coleccionista-iii', 'beta', 'artista', 'gran-artista', 'patreon'])));
    r := r || ('Semilla: Coleccionista I, II y III piden 25, 50 y 100 cartas distintas|25 · 50 · 100|' ||
               (select string_agg(auto_rule ->> 'threshold', ' · ' order by sort_order) from public.medals where auto_rule ->> 'type' = 'card_count' and slug = any (array['coleccionista-i', 'coleccionista-ii', 'coleccionista-iii', 'beta', 'artista', 'gran-artista', 'patreon'])));
    r := r || ('Semilla: Beta es un evento por tiempo limitado del 22 de octubre al 30 de noviembre de 2026|{"end": "2026-11-30", "type": "time_window", "start": "2026-10-22"}|' ||
               (select auto_rule::text from public.medals where slug = 'beta'));
    r := r || ('Semilla: todas activas y sin carta de recompensa|7 · 0|' ||
               (select count(*) from public.medals where is_active and slug = any (array['coleccionista-i', 'coleccionista-ii', 'coleccionista-iii', 'beta', 'artista', 'gran-artista', 'patreon'])) || ' · ' || (select count(*) from public.medals where reward_card_id is not null and slug = any (array['coleccionista-i', 'coleccionista-ii', 'coleccionista-iii', 'beta', 'artista', 'gran-artista', 'patreon'])));
    r := r || ('Semilla: ninguna carta marcada por una medalla de fábrica|0|' || (select count(*) from public.cards c where c.is_medal_reward
               and exists (select 1 from public.medals m where m.reward_card_id = c.id and m.slug = any (array['coleccionista-i', 'coleccionista-ii', 'coleccionista-iii', 'beta', 'artista', 'gran-artista', 'patreon']))));

    -- ===== Datos de mentira (todo se deshace al final) =====
    select array_agg(id) into v_seed_ids from public.medals;
    update public.medals set is_active = false;
    update public.cards set is_active = false;
    update public.card_sets set is_active = false;
    insert into auth.users (id, email, raw_user_meta_data) values
      (ua, 'med-a-' || ua || '@example.invalid', '{"full_name":"Prueba A"}'),
      (ub, 'med-b-' || ub || '@example.invalid', '{"full_name":"Prueba B"}'),
      (uc, 'med-c-' || uc || '@example.invalid', '{"full_name":"Prueba C"}'),
      (ud, 'med-d-' || ud || '@example.invalid', '{"full_name":"Prueba D"}'),
      (ue, 'med-e-' || ue || '@example.invalid', '{"full_name":"Prueba E"}'),
      (uf, 'med-f-' || uf || '@example.invalid', '{"full_name":"Prueba F"}'),
      (ug, 'med-g-' || ug || '@example.invalid', '{"full_name":"Prueba G"}'),
      (t1, 'med-t1-' || t1 || '@example.invalid', '{}'),
      (t2, 'med-t2-' || t2 || '@example.invalid', '{}'),
      (t3, 'med-t3-' || t3 || '@example.invalid', '{}'),
      (t4, 'med-t4-' || t4 || '@example.invalid', '{}');
    update public.profiles set trade_default = 'publicas' where id in (ua, ub, uc, ud, ue, uf);
    insert into public.card_sets (id, name, slug, is_active, released_at) values
      (s1, 'MED Uno ' || v_s, 'med-1-' || v_s, true, timestamptz '2020-01-01'),
      (s2, 'MED Dos ' || v_s, 'med-2-' || v_s, true, timestamptz '2020-02-01'),
      (s3, 'MED Premios ' || v_s, 'med-3-' || v_s, true, timestamptz '2020-03-01');
    insert into public.cards (id, set_id, slug, name, rarity, power, sort_order, is_active) values
      (a1, s1, 'med-' || v_s || '-a1', 'MED ' || v_s || ' A1', 'comun', 1, 99900, true),
      (a2, s1, 'med-' || v_s || '-a2', 'MED ' || v_s || ' A2', 'comun', 1, 99901, true),
      (a3, s1, 'med-' || v_s || '-a3', 'MED ' || v_s || ' A3', 'comun', 1, 99902, true),
      (a4, s1, 'med-' || v_s || '-a4', 'MED ' || v_s || ' A4', 'comun', 1, 99903, true),
      (a5, s1, 'med-' || v_s || '-a5', 'MED ' || v_s || ' A5', 'comun', 1, 99904, true),
      (a6, s1, 'med-' || v_s || '-a6', 'MED ' || v_s || ' A6', 'comun', 1, 99905, true),
      (rc1, s1, 'med-' || v_s || '-rc1', 'MED ' || v_s || ' RC1 inactiva', 'rara', 1, 99906, false),
      (rc4, s1, 'med-' || v_s || '-rc4', 'MED ' || v_s || ' RC4 inactiva', 'rara', 1, 99907, false),
      (nm, s2, 'med-' || v_s || '-nm', 'MED ' || v_s || ' NM', 'comun', 1, 99908, true),
      (rc3, s2, 'med-' || v_s || '-rc3', 'MED ' || v_s || ' RC3 de medalla', 'comun', 1, 99909, true),
      (e1, s3, 'med-' || v_s || '-e1', 'MED ' || v_s || ' E1', 'epica', 1, 99910, true),
      (e2, s3, 'med-' || v_s || '-e2', 'MED ' || v_s || ' E2 de medalla', 'epica', 1, 99911, true),
      (l1, s3, 'med-' || v_s || '-l1', 'MED ' || v_s || ' L1', 'legendaria', 1, 99912, true),
      (l2, s3, 'med-' || v_s || '-l2', 'MED ' || v_s || ' L2 de medalla', 'legendaria', 1, 99913, true),
      (r2, s3, 'med-' || v_s || '-r2', 'MED ' || v_s || ' R2 de medalla', 'rara', 1, 99914, true);
    insert into public.pack_types (name, cards_count, rarity_weights, allowed_set_ids)
      values ('MED Sobre abierto ' || v_s, 3, '{"comun":100}', array[s1]) returning id into p_open;
    insert into public.pack_types (name, cards_count, rarity_weights, allowed_set_ids)
      values ('MED Sobre con carta de medalla ' || v_s, 300, '{"comun":100}', array[s2]) returning id into p_med;
    insert into public.pack_types (name, cards_count, rarity_weights, allowed_set_ids)
      values ('MED Sobre solo medalla ' || v_s, 2, '{"comun":100}', array[s2]) returning id into p_solo_med;

    -- ======================== 1. EL VALIDADOR DE REGLAS ========================
    r := r || ('Regla válida: cartas distintas|true|' || public.medal_rule_valid('{"type":"card_count","threshold":25}'));
    r := r || ('Regla inválida: umbral 0, texto, decimal o ausente|false · false · false · false|' ||
               public.medal_rule_valid('{"type":"card_count","threshold":0}') || ' · ' ||
               public.medal_rule_valid('{"type":"card_count","threshold":"25"}') || ' · ' ||
               public.medal_rule_valid('{"type":"card_count","threshold":2.5}') || ' · ' ||
               public.medal_rule_valid('{"type":"card_count"}'));
    r := r || ('Regla válida: ventana con los dos extremos, uno solo, o ninguno|true · true · true · true|' ||
               public.medal_rule_valid('{"type":"time_window","start":"2026-10-22","end":"2026-11-30"}') || ' · ' ||
               public.medal_rule_valid('{"type":"time_window","start":null,"end":"2026-11-30"}') || ' · ' ||
               public.medal_rule_valid('{"type":"time_window","start":"2026-10-22"}') || ' · ' ||
               public.medal_rule_valid('{"type":"time_window"}'));
    r := r || ('Regla inválida: ventana con fecha imposible, mal escrita, número o inicio después del fin|false · false · false · false|' ||
               public.medal_rule_valid('{"type":"time_window","start":"2026-02-30"}') || ' · ' ||
               public.medal_rule_valid('{"type":"time_window","start":"22/10/2026"}') || ' · ' ||
               public.medal_rule_valid('{"type":"time_window","start":20261022}') || ' · ' ||
               public.medal_rule_valid('{"type":"time_window","start":"2026-12-01","end":"2026-11-30"}'));
    r := r || ('Regla válida: cartas específicas (una o varias)|true · true|' ||
               public.medal_rule_valid(jsonb_build_object('type', 'specific_cards', 'card_ids', jsonb_build_array(a1))) || ' · ' ||
               public.medal_rule_valid(jsonb_build_object('type', 'specific_cards', 'card_ids', jsonb_build_array(a1, a2, a3))));
    r := r || ('Regla inválida: lista vacía, sin lista, ids que no son uuid, repetidos o números|false · false · false · false · false|' ||
               public.medal_rule_valid('{"type":"specific_cards","card_ids":[]}') || ' · ' ||
               public.medal_rule_valid('{"type":"specific_cards"}') || ' · ' ||
               public.medal_rule_valid('{"type":"specific_cards","card_ids":["no-es-uuid"]}') || ' · ' ||
               public.medal_rule_valid(jsonb_build_object('type', 'specific_cards', 'card_ids', jsonb_build_array(a1, a1))) || ' · ' ||
               public.medal_rule_valid('{"type":"specific_cards","card_ids":[1,2]}'));
    r := r || ('Regla inválida: tipo desconocido, sin tipo, no es un objeto o nulo|false · false · false · false|' ||
               public.medal_rule_valid('{"type":"tipo_que_no_existe","threshold":3}') || ' · ' ||
               public.medal_rule_valid('{"threshold":3}') || ' · ' ||
               public.medal_rule_valid('[1,2]') || ' · ' ||
               coalesce(public.medal_rule_valid(null)::text, 'nulo'));
    r := r || ('Cuándo se revisa cada tipo|collection · collection · on_demand · none|' ||
               public.medal_rule_trigger('card_count') || ' · ' || public.medal_rule_trigger('specific_cards') || ' · ' ||
               public.medal_rule_trigger('time_window') || ' · ' || public.medal_rule_trigger('inventado'));

    -- ======================== 2. EL ADMIN: CREAR Y EDITAR ========================
    m_rew := pg_temp.crear(jsonb_build_object('name', 'Con carta inactiva ' || v_s, 'is_automatic', true,
              'auto_rule', jsonb_build_object('type', 'card_count', 'threshold', 1), 'reward_card_id', rc1, 'sort_order', 1));
    m_chain := pg_temp.crear(jsonb_build_object('name', 'Cadena ' || v_s, 'is_automatic', true,
              'auto_rule', jsonb_build_object('type', 'specific_cards', 'card_ids', jsonb_build_array(rc1)), 'sort_order', 2));
    m_cnt3 := pg_temp.crear(jsonb_build_object('name', 'Tres cartas ' || v_s, 'is_automatic', true,
              'auto_rule', jsonb_build_object('type', 'card_count', 'threshold', 3), 'sort_order', 3));
    m_spec := pg_temp.crear(jsonb_build_object('name', 'Dos específicas ' || v_s, 'is_automatic', true,
              'auto_rule', jsonb_build_object('type', 'specific_cards', 'card_ids', jsonb_build_array(a1, a2)), 'sort_order', 4));
    m_inact := pg_temp.crear(jsonb_build_object('name', 'Inactiva automática ' || v_s, 'is_automatic', true,
              'auto_rule', jsonb_build_object('type', 'card_count', 'threshold', 1), 'is_active', false, 'sort_order', 5));
    m_man := pg_temp.crear(jsonb_build_object('name', 'Manual ' || v_s, 'is_automatic', false, 'sort_order', 6));
    m_manrew := pg_temp.crear(jsonb_build_object('name', 'Manual con carta ' || v_s, 'is_automatic', false, 'reward_card_id', rc3, 'sort_order', 7));
    m_tw := pg_temp.crear(jsonb_build_object('name', 'Evento ' || v_s, 'is_automatic', true,
              'auto_rule', jsonb_build_object('type', 'time_window', 'start', '2026-10-22', 'end', '2026-11-30'),
              'reward_card_id', rc4, 'sort_order', 8));
    m_trc := pg_temp.crear(jsonb_build_object('name', 'Trueque C ' || v_s, 'is_automatic', true,
              'auto_rule', jsonb_build_object('type', 'specific_cards', 'card_ids', jsonb_build_array(a6)), 'sort_order', 9));
    m_trd := pg_temp.crear(jsonb_build_object('name', 'Trueque D ' || v_s, 'is_automatic', true,
              'auto_rule', jsonb_build_object('type', 'specific_cards', 'card_ids', jsonb_build_array(a5)), 'sort_order', 10));
    m_pe := pg_temp.crear(jsonb_build_object('name', 'Premio épica ' || v_s, 'is_automatic', false, 'reward_card_id', e2, 'sort_order', 11));
    m_pl := pg_temp.crear(jsonb_build_object('name', 'Premio legendaria ' || v_s, 'is_automatic', false, 'reward_card_id', l2, 'sort_order', 12));
    m_pr := pg_temp.crear(jsonb_build_object('name', 'Premio rara ' || v_s, 'is_automatic', false, 'reward_card_id', r2, 'sort_order', 13));
    m_hold := pg_temp.crear(jsonb_build_object('name', 'Se desactiva después ' || v_s, 'is_automatic', false, 'sort_order', 14));
    m_auto_man := pg_temp.crear(jsonb_build_object('name', 'Ñandú Épico ' || v_s, 'is_automatic', false, 'sort_order', 15));

    r := r || ('Crear: el slug sale del nombre sin tildes ni signos|nandu-epico-' || v_s || '|' || (select slug from public.medals where id = m_auto_man));
    m_dup := pg_temp.crear(jsonb_build_object('name', 'Manual ' || v_s, 'is_automatic', false));
    r := r || ('Crear: un nombre repetido recibe un sufijo único en el slug|ok|' ||
               (select case when d.slug <> o.slug and d.slug like o.slug || '-%' then 'ok' else d.slug end
                from public.medals d, public.medals o where d.id = m_dup and o.id = m_man));
    r := r || ('Crear: lo no indicado queda activo, con orden 0 si falta y manual sin regla|true · null|' ||
               (select is_active::text || ' · ' || coalesce(auto_rule::text, 'null') from public.medals where id = m_man));
    r := r || ('Crear: una manual ignora la regla que llegue|null|' ||
               coalesce((select auto_rule::text from public.medals where id =
                 pg_temp.crear(jsonb_build_object('name', 'Manual con regla ' || v_s, 'is_automatic', false, 'auto_rule', jsonb_build_object('type', 'card_count', 'threshold', 5)))), 'null'));
    r := r || ('Crear: el nombre vacío se rechaza|El nombre es obligatorio y puede tener hasta 60 letras.|' ||
               pg_temp.err('public.admin_save_medal(null, ''{"name":"  ","is_automatic":false}''::jsonb)'));
    r := r || ('Crear: un nombre de más de 60 letras se rechaza|El nombre es obligatorio y puede tener hasta 60 letras.|' ||
               pg_temp.err('public.admin_save_medal(null, jsonb_build_object(''name'', repeat(''x'', 61), ''is_automatic'', false))'));
    r := r || ('Crear: sin decir si es automática se rechaza|Elige si la medalla es automática o manual.|' ||
               pg_temp.err('public.admin_save_medal(null, ''{"name":"X"}''::jsonb)'));
    r := r || ('Crear: una automática con regla rota se rechaza|La regla de la medalla no es válida.|' ||
               pg_temp.err('public.admin_save_medal(null, ''{"name":"X","is_automatic":true,"auto_rule":{"type":"card_count","threshold":0}}''::jsonb)'));
    r := r || ('Crear: una automática sin regla se rechaza|La regla de la medalla no es válida.|' ||
               pg_temp.err('public.admin_save_medal(null, ''{"name":"X","is_automatic":true}''::jsonb)'));
    r := r || ('Crear: una regla con una carta que no existe se rechaza|Una de las cartas de la regla no existe.|' ||
               pg_temp.err('public.admin_save_medal(null, jsonb_build_object(''name'', ''X'', ''is_automatic'', true, ''auto_rule'', jsonb_build_object(''type'', ''specific_cards'', ''card_ids'', jsonb_build_array(gen_random_uuid()))))'));
    r := r || ('Crear: una carta de recompensa que no existe se rechaza|La carta de recompensa no existe.|' ||
               pg_temp.err('public.admin_save_medal(null, jsonb_build_object(''name'', ''X'', ''is_automatic'', false, ''reward_card_id'', gen_random_uuid()))'));
    r := r || ('Crear: un ícono que no es de la carpeta de medallas se rechaza|El ícono tiene que ser un archivo subido a la carpeta de medallas.|' ||
               pg_temp.err('public.admin_save_medal(null, ''{"name":"X","is_automatic":false,"icon_url":"https://ejemplo.test/otra/cosa.png"}''::jsonb)'));
    r := r || ('Crear: un ícono de la carpeta de medallas se acepta|sin error|' ||
               pg_temp.err('public.admin_save_medal(null, ''{"name":"Con ícono","is_automatic":false,"icon_url":"https://ejemplo.test/storage/v1/object/public/card-images/medals/' || gen_random_uuid() || '.png"}''::jsonb)'));
    r := r || ('Crear: un orden fuera de rango se rechaza|El orden tiene que ser un número entre 0 y 10000.|' ||
               pg_temp.err('public.admin_save_medal(null, ''{"name":"X","is_automatic":false,"sort_order":10001}''::jsonb)'));
    r := r || ('Editar: una medalla que no existe se rechaza|Esa medalla no existe.|' ||
               pg_temp.err('public.admin_save_medal(gen_random_uuid(), ''{"name":"X","is_automatic":false}''::jsonb)'));

    -- La carta de recompensa se marca sola y se desmarca cuando ninguna medalla la usa.
    r := r || ('Recompensa: la carta elegida queda marcada como carta de medalla|true · true · false|' ||
               (select is_medal_reward from public.cards where id = rc1) || ' · ' ||
               (select is_medal_reward from public.cards where id = rc3) || ' · ' ||
               (select is_medal_reward from public.cards where id = a1));
    perform public.admin_save_medal(m_manrew, jsonb_build_object('name', 'Manual con carta ' || v_s, 'is_automatic', false, 'reward_card_id', nm, 'sort_order', 7));
    r := r || ('Recompensa: al cambiarla se desmarca la anterior y se marca la nueva|false · true|' ||
               (select is_medal_reward from public.cards where id = rc3) || ' · ' || (select is_medal_reward from public.cards where id = nm));
    perform public.admin_save_medal(m_manrew, jsonb_build_object('name', 'Manual con carta ' || v_s, 'is_automatic', false, 'reward_card_id', rc3, 'sort_order', 7));
    perform public.admin_save_medal(m_man, jsonb_build_object('name', 'Manual ' || v_s, 'is_automatic', false, 'reward_card_id', rc3, 'sort_order', 6));
    perform public.admin_save_medal(m_manrew, jsonb_build_object('name', 'Manual con carta ' || v_s, 'is_automatic', false, 'sort_order', 7));
    r := r || ('Recompensa: si otra medalla sigue usando la carta, se queda marcada|true|' || (select is_medal_reward from public.cards where id = rc3));
    perform public.admin_save_medal(m_man, jsonb_build_object('name', 'Manual ' || v_s, 'is_automatic', false, 'sort_order', 6));
    r := r || ('Recompensa: cuando ninguna medalla la usa se desmarca (y sale en los sobres otra vez)|false|' || (select is_medal_reward from public.cards where id = rc3));
    perform public.admin_save_medal(m_manrew, jsonb_build_object('name', 'Manual con carta ' || v_s, 'is_automatic', false, 'reward_card_id', rc3, 'sort_order', 7));
    r := r || ('Recompensa: de nuevo marcada al volver a elegirla|true|' || (select is_medal_reward from public.cards where id = rc3));
    perform public.admin_save_medal(m_manrew, jsonb_build_object('name', 'Manual con carta nuevo ' || v_s, 'is_automatic', false, 'reward_card_id', rc3, 'sort_order', 7));
    r := r || ('Editar: se guardan todos los datos|Manual con carta nuevo ' || v_s || '|' || (select name from public.medals where id = m_manrew));
    r := r || ('Editar: el slug no cambia al renombrar|manual-con-carta-' || v_s || '|' || (select slug from public.medals where id = m_manrew));

    -- ======================== 3. EL DESPACHADOR: medal_rule_met ========================
    insert into public.user_cards (user_id, card_id, quantity, public_quantity) values (ua, a1, 5, 0);
    r := r || ('Cartas distintas: 5 copias de una sola carta cuentan como 1|false · true|' ||
               public.medal_rule_met(ua, '{"type":"card_count","threshold":2}') || ' · ' || public.medal_rule_met(ua, '{"type":"card_count","threshold":1}'));
    insert into public.user_cards (user_id, card_id, quantity, public_quantity) values (ua, rc1, 1, 0);
    r := r || ('Cartas distintas: cuentan también las inactivas|true · false|' ||
               public.medal_rule_met(ua, '{"type":"card_count","threshold":2}') || ' · ' || public.medal_rule_met(ua, '{"type":"card_count","threshold":3}'));
    r := r || ('Cartas específicas: tener solo una de dos no alcanza; las dos, sí|false · true|' ||
               public.medal_rule_met(ua, jsonb_build_object('type', 'specific_cards', 'card_ids', jsonb_build_array(a1, a2))) || ' · ' ||
               public.medal_rule_met(ua, jsonb_build_object('type', 'specific_cards', 'card_ids', jsonb_build_array(a1, rc1))));
    r := r || ('Cartas específicas: una carta que no tiene no cuenta|false|' ||
               public.medal_rule_met(ua, jsonb_build_object('type', 'specific_cards', 'card_ids', jsonb_build_array(nm))));
    delete from public.user_cards where user_id = ua;
    -- Ventana de tiempo, con el día final completo en hora de Colombia (UTC-5, sin horario de verano).
    update public.profiles set created_at = timestamptz '2026-10-22 00:00:00-05' where id = t1;
    update public.profiles set created_at = timestamptz '2026-10-21 23:59:59-05' where id = t2;
    update public.profiles set created_at = timestamptz '2026-11-30 23:59:59-05' where id = t3;
    update public.profiles set created_at = timestamptz '2026-12-01 00:00:00-05' where id = t4;
    r := r || ('Ventana: el primer segundo del día de inicio entra|true|' || public.medal_rule_met(t1, '{"type":"time_window","start":"2026-10-22","end":"2026-11-30"}'));
    r := r || ('Ventana: un segundo antes del inicio no entra|false|' || public.medal_rule_met(t2, '{"type":"time_window","start":"2026-10-22","end":"2026-11-30"}'));
    r := r || ('Ventana: las 23:59:59 del día final entran (el día final cuenta completo)|true|' || public.medal_rule_met(t3, '{"type":"time_window","start":"2026-10-22","end":"2026-11-30"}'));
    r := r || ('Ventana: las 00:00:00 del día siguiente al final no entran|false|' || public.medal_rule_met(t4, '{"type":"time_window","start":"2026-10-22","end":"2026-11-30"}'));
    r := r || ('Ventana: un extremo nulo no limita ese lado|true · false · true · false|' ||
               public.medal_rule_met(t2, '{"type":"time_window","start":null,"end":"2026-11-30"}') || ' · ' ||
               public.medal_rule_met(t4, '{"type":"time_window","start":null,"end":"2026-11-30"}') || ' · ' ||
               public.medal_rule_met(t4, '{"type":"time_window","start":"2026-10-22","end":null}') || ' · ' ||
               public.medal_rule_met(t2, '{"type":"time_window","start":"2026-10-22","end":null}'));
    r := r || ('Despachador: un tipo desconocido, una regla rota o un jugador nulo nunca se cumplen|false · false · false|' ||
               public.medal_rule_met(t1, '{"type":"inventado"}') || ' · ' || public.medal_rule_met(t1, '{"type":"card_count"}') || ' · ' ||
               public.medal_rule_met(null, '{"type":"card_count","threshold":1}'));

    -- ======================== 4. EL EVALUADOR ========================
    -- 4a. grant_cards_to_user: una carta cumple «1 carta distinta», entrega su carta inactiva y eso completa la cadena.
    perform public.grant_cards_to_user(ua, jsonb_build_array(jsonb_build_object('card_id', a1, 'quantity', 1)));
    r := r || ('Evaluador (grant_cards_to_user): la primera carta otorga la medalla de «1 carta»|1|' || pg_temp.tiene(ua, m_rew));
    r := r || ('…y le entrega la carta de recompensa aunque esté INACTIVA (1 copia)|1|' || pg_temp.qty(ua, rc1));
    r := r || ('…y esa carta recién llegada completa otra medalla en la misma llamada (recursión cortada)|1|' || pg_temp.tiene(ua, m_chain));
    r := r || ('…la medalla de 3 cartas todavía no (tiene 2 distintas)|0|' || pg_temp.tiene(ua, m_cnt3));
    r := r || ('…y no repitió nada: la variable de sesión del evaluador quedó apagada|off|' || coalesce(current_setting('app.medal_evaluating', true), 'nunca'));
    r := r || ('…las medallas desactivadas no se entregan aunque cumpla la regla|0|' || pg_temp.tiene(ua, m_inact));
    perform public.grant_cards_to_user(ua, jsonb_build_array(jsonb_build_object('card_id', a2, 'quantity', 1)));
    r := r || ('Con la tercera carta distinta llega la de 3 cartas y la de «las dos específicas»|1 · 1|' || pg_temp.tiene(ua, m_cnt3) || ' · ' || pg_temp.tiene(ua, m_spec));
    perform public.grant_cards_to_user(ua, jsonb_build_array(jsonb_build_object('card_id', a2, 'quantity', 3)));
    r := r || ('Entregar más copias no repite medallas ni cartas de recompensa|4 · 1|' || pg_temp.n_medallas(ua) || ' · ' || pg_temp.qty(ua, rc1));

    -- 4b. open_pack_for_user: un sobre dispara el evaluador y el resultado conserva su forma.
    j := public.open_pack_for_user(ub, p_open);
    r := r || ('Evaluador (sobre): abrir un sobre otorga la medalla de «1 carta» y entrega su carta|1 · 1|' || pg_temp.tiene(ub, m_rew) || ' · ' || pg_temp.qty(ub, rc1));
    r := r || ('…y la cadena de esa carta también|1|' || pg_temp.tiene(ub, m_chain));
    r := r || ('…el resultado del sobre conserva su forma (3 cartas y las mismas claves)|3 · cards,pack_image_url,pack_type_name,skin,trade_default|' ||
               jsonb_array_length(j -> 'cards') || ' · ' || (select string_agg(k2, ',' order by k2) from jsonb_object_keys(j) k2));
    r := r || ('…la carta de recompensa no viaja dentro del sobre (solo las 3 sorteadas)|0|' ||
               (select count(*) from jsonb_array_elements(j -> 'cards') c where (c ->> 'card_id')::uuid = rc1));

    -- 4c. accept_trade: las dos partes. C tiene a5 y D tiene a6; se cambian uno por uno.
    insert into public.user_cards (user_id, card_id, quantity, public_quantity) values (uc, a5, 2, 1), (ud, a6, 2, 1);
    j := pg_temp.como(uc, format('public.create_trade(%L::uuid, null, %L::jsonb, %L::jsonb)', ud,
           jsonb_build_array(jsonb_build_object('card_id', a5, 'quantity', 1)), jsonb_build_array(jsonb_build_object('card_id', a6, 'quantity', 1))));
    v_trade := nullif(j #>> '{}', '')::uuid;
    r := r || ('Intercambio: C ofrece a5 y pide a6|sí|' || case when v_trade is not null then 'sí' else coalesce(j ->> '__error', '?') end);
    r := r || ('Antes de aceptar nadie tiene las medallas del trueque|0 · 0|' || pg_temp.tiene(uc, m_trc) || ' · ' || pg_temp.tiene(ud, m_trd));
    txt := pg_temp.sql_as(ud, format('select public.accept_trade(%L::uuid)', v_trade));
    r := r || ('Aceptar el intercambio funciona|sin error|' || txt);
    r := r || ('Evaluador (intercambio): quien envió recibe a6 y gana su medalla|1|' || pg_temp.tiene(uc, m_trc));
    r := r || ('…y quien aceptó recibe a5 y gana la suya (se revisan las dos partes)|1|' || pg_temp.tiene(ud, m_trd));

    -- 4d. Un fallo del evaluador nunca deshace la entrega que lo disparó.
    execute $f$create function public.zz_fallo_medallas() returns trigger language plpgsql as $t$ begin raise exception 'prueba de fallo en las medallas'; end; $t$ $f$;
    execute 'create trigger zz_fallo_medallas before insert on public.user_medals for each row execute function public.zz_fallo_medallas()';
    txt := pg_temp.err(format('public.grant_cards_to_user(%L::uuid, %L::jsonb)', ue,
             jsonb_build_array(jsonb_build_object('card_id', a3, 'quantity', 1))));
    r := r || ('Fallo del evaluador: entregar cartas sigue funcionando (sin error)|sin error · 1|' || txt || ' · ' || pg_temp.qty(ue, a3));
    r := r || ('…y no se otorgó ninguna medalla a medias (ni su carta de recompensa)|0 · 0|' || pg_temp.n_medallas(ue) || ' · ' || pg_temp.qty(ue, rc1));
    txt := pg_temp.err(format('public.open_pack_for_user(%L::uuid, %L::uuid)', ue, p_open));
    r := r || ('Fallo del evaluador: abrir un sobre sigue funcionando|sin error|' || txt);
    r := r || ('…y la variable de sesión quedó apagada|off|' || coalesce(current_setting('app.medal_evaluating', true), 'nunca'));
    execute 'drop trigger zz_fallo_medallas on public.user_medals';
    execute 'drop function public.zz_fallo_medallas()';
    perform public.grant_cards_to_user(ue, jsonb_build_array(jsonb_build_object('card_id', a4, 'quantity', 1)));
    r := r || ('Sin el fallo, la siguiente entrega sí otorga lo que le correspondía|1|' || pg_temp.tiene(ue, m_rew));

    -- 4e. La protección contra la recursión: con la variable de sesión encendida, el evaluador no hace nada.
    insert into public.user_cards (user_id, card_id, quantity, public_quantity) values (ug, a1, 1, 0);
    perform set_config('app.medal_evaluating', 'on', true);
    v_cnt := public.evaluate_collection_medals(ug);
    r := r || ('Recursión: con la variable de sesión encendida, el evaluador no hace nada aunque se cumpla la regla|0 · 0|' || v_cnt || ' · ' || pg_temp.n_medallas(ug));
    perform set_config('app.medal_evaluating', 'off', true);
    v_cnt := public.evaluate_collection_medals(ug);
    r := r || ('Recursión: apagada, otorga la de 1 carta y, con su carta de recompensa, la cadena en la misma llamada (2)|2 · 2 · 1|' || v_cnt || ' · ' || pg_temp.n_medallas(ug) || ' · ' || pg_temp.qty(ug, rc1));
    v_cnt := public.evaluate_collection_medals(ug);
    r := r || ('Recursión: una segunda revisión no otorga nada más y deja la variable apagada|0 · off|' || v_cnt || ' · ' || coalesce(current_setting('app.medal_evaluating', true), 'nunca'));
    r := r || ('El evaluador con un jugador nulo devuelve 0 (no falla)|0|' || public.evaluate_collection_medals(null));

    -- ======================== 5. CARTAS DE MEDALLA: SECRETAS, FUERA DE SOBRES Y PREMIOS ========================
    r := r || ('is_card_secret: una carta de medalla cuenta como secreta, una normal no|true · true · false|' ||
               public.is_card_secret(rc3) || ' · ' || public.is_card_secret(rc1) || ' · ' || public.is_card_secret(a1));
    r := r || ('is_card_secret: una carta que no existe da false (no falla)|false|' || public.is_card_secret(gen_random_uuid()));
    -- Un sobre con una carta normal y una de medalla en la misma expansión: la de medalla NUNCA sale.
    j := public.open_pack_for_user(uf, p_med);
    v_rc3_drawn := (select count(*) from jsonb_array_elements(j -> 'cards') c where (c ->> 'card_id')::uuid = rc3);
    r := r || ('Sobres: en 300 cartas de una expansión con carta de medalla, la de medalla no sale nunca|0 · 300|' ||
               v_rc3_drawn || ' · ' || (select count(*) from jsonb_array_elements(j -> 'cards') c where (c ->> 'card_id')::uuid = nm));
    update public.cards set is_active = false where id = nm;
    r := r || ('Sobres: sin cartas normales activas, la carta de medalla sigue sin salir|No hay cartas disponibles para este sobre. Contacta a un admin.|' ||
               pg_temp.err(format('public.open_pack_for_user(%L::uuid, %L::uuid)', uf, p_solo_med)));
    update public.cards set is_active = true where id = nm;
    r := r || ('Sobres: la carta de medalla sale solo por la medalla (la tiene 0 copias)|0|' || pg_temp.qty(uf, rc3));

    -- Premio por defecto de las temporadas: nunca una carta de medalla, en ningún grupo.
    v_cnt := 0; v_cnt2 := 0;
    for iv in 1..40 loop
      if public.draw_default_season_prize_card(uf, 'alta', '{}') in (e2, r2, l2, rc3) then v_cnt := v_cnt + 1; end if;
      if public.draw_default_season_prize_card(uf, 'rara', '{}') in (e2, r2, l2, rc3) then v_cnt := v_cnt + 1; end if;
      if public.draw_default_season_prize_card(uf, 'legendaria', '{}') in (e2, r2, l2, rc3) then v_cnt := v_cnt + 1; end if;
      if public.draw_default_season_prize_card(uf, 'alta', '{}') = e1 then v_cnt2 := v_cnt2 + 1; end if;
    end loop;
    r := r || ('Premio por defecto: en 120 sorteos de los tres grupos nunca sale una carta de medalla|0|' || v_cnt);
    r := r || ('…y las cartas normales siguen saliendo (40 de 40 en el grupo alta, la única normal posible)|40|' || v_cnt2);

    -- Lectura: la carta de medalla solo la ve quien la tiene. A la gana con la medalla manual.
    r := r || ('Lectura: antes de ganarla, nadie del navegador ve la carta de medalla|0 · 0|' ||
               pg_temp.num_as(ua, format('select count(*) from public.cards where id = %L', rc3)) || ' · ' ||
               pg_temp.num_as(ub, format('select count(*) from public.cards where id = %L', rc3)));
    j := public.admin_give_medal(ua, m_manrew, 'Nota de prueba');
    r := r || ('Otorgar una manual con carta: entrega la carta de recompensa (1 copia)|1 · ' || rc3 || '|' || pg_temp.qty(ua, rc3) || ' · ' || (j ->> 'reward_card_id'));
    r := r || ('Lectura: quien ganó la medalla ve su carta; otro jugador no|1 · 0|' ||
               pg_temp.num_as(ua, format('select count(*) from public.cards where id = %L', rc3)) || ' · ' ||
               pg_temp.num_as(ub, format('select count(*) from public.cards where id = %L', rc3)));
    r := r || ('Lectura: ningún jugador lee las cartas de otro por user_cards|0|' ||
               pg_temp.num_as(ub, format('select count(*) from public.user_cards where user_id = %L', ua)));
    -- Anillos: una carta de medalla no cuenta en el total hasta conseguirla.
    r := r || ('Anillos: quien no la tiene ve 1 carta normal en la expansión (la de medalla no cuenta)|0/1|' ||
               (select (e ->> 'have') || '/' || (e ->> 'total') from jsonb_array_elements(pg_temp.como(ub, 'public.player_collection_progress()')) e where e ->> 'slug' = 'med-2-' || v_s));
    r := r || ('Anillos: quien la tiene suma 1 y 1 (la ve y cuenta)|1/2|' ||
               (select (e ->> 'have') || '/' || (e ->> 'total') from jsonb_array_elements(pg_temp.como(ua, 'public.player_collection_progress()')) e where e ->> 'slug' = 'med-2-' || v_s));

    -- ======================== 6. MANUALES: OTORGAR, QUITAR ========================
    r := r || ('Otorgar: la nota queda guardada|Nota de prueba|' || (select note from public.user_medals where user_id = ua and medal_id = m_manrew));
    r := r || ('Otorgar: la misma medalla otra vez se rechaza|Ese jugador ya tiene esa medalla.|' || pg_temp.err(format('public.admin_give_medal(%L::uuid, %L::uuid, null)', ua, m_manrew)));
    r := r || ('Otorgar: una automática se rechaza|Esa medalla es automática: no se otorga a mano.|' || pg_temp.err(format('public.admin_give_medal(%L::uuid, %L::uuid, null)', ub, m_cnt3)));
    r := r || ('Otorgar: una desactivada se rechaza|Esa medalla está desactivada.|' || pg_temp.err(format('public.admin_give_medal(%L::uuid, %L::uuid, null)', ub, m_inact)));
    r := r || ('Otorgar: un jugador que no existe se rechaza|Ese jugador no existe.|' || pg_temp.err(format('public.admin_give_medal(gen_random_uuid(), %L::uuid, null)', m_man)));
    r := r || ('Otorgar: una medalla que no existe se rechaza|Esa medalla no existe.|' || pg_temp.err(format('public.admin_give_medal(%L::uuid, gen_random_uuid(), null)', ub)));
    r := r || ('Otorgar: una nota de más de 300 letras se rechaza|La nota puede tener hasta 300 letras.|' || pg_temp.err(format('public.admin_give_medal(%L::uuid, %L::uuid, repeat(''x'', 301))', ub, m_man)));
    perform public.admin_give_medal(ub, m_man, '   ');
    r := r || ('Otorgar: una nota en blanco queda vacía|null|' || coalesce((select note from public.user_medals where user_id = ub and medal_id = m_man), 'null'));
    r := r || ('Quitar: una automática se rechaza|Esa medalla es automática: no se quita a mano.|' || pg_temp.err(format('public.admin_revoke_medal(%L::uuid, %L::uuid)', ua, m_cnt3)));
    r := r || ('Quitar: quien no la tiene se rechaza|Ese jugador no tiene esa medalla.|' || pg_temp.err(format('public.admin_revoke_medal(%L::uuid, %L::uuid)', uc, m_man)));

    -- ======================== 7. LA MEDALLA DESTACADA ========================
    r := r || ('Destacar: una medalla que no tienes se rechaza|Solo puedes destacar una medalla que ya tienes.|' ||
               pg_temp.exec_as(uc, format('public.set_featured_medal(%L::uuid)', m_man)));
    r := r || ('Destacar: una medalla que sí tienes funciona|sin error|' || pg_temp.exec_as(ub, format('public.set_featured_medal(%L::uuid)', m_man)));
    r := r || ('…y queda en el perfil|' || m_man || '|' || (select featured_medal_id from public.profiles where id = ub));
    r := r || ('Nadie cambia la destacada directo en profiles (sin permiso sobre la columna)|permission denied for table profiles|' ||
               pg_temp.sql_as(ub, format('update public.profiles set featured_medal_id = %L where id = %L', m_man, ub)));
    r := r || ('get_featured_medals: de dos jugadores solo devuelve al que eligió una (con su nombre)|1 · ' || ub || '|' ||
               (select count(*) from jsonb_array_elements(pg_temp.destacadas(uc, array[ub, ua])))
               || ' · ' || (pg_temp.destacadas(uc, array[ub, ua]) -> 0 ->> 'user_id'));
    r := r || ('…trae lo de 1.3 más familia, nivel, número, marca y color; ni regla ni nota|color_hex,color_token,family_id,group_number,icon_url,intensity,level_order,mark_url,medal_id,name,user_id|' ||
               (select string_agg(k2, ',' order by k2) from jsonb_object_keys(pg_temp.destacadas(uc, array[ub]) -> 0) k2));
    r := r || ('get_featured_medals: más de 300 jugadores se rechaza|Son demasiados jugadores en una sola consulta.|' ||
               (pg_temp.como(uc, '(select coalesce(jsonb_agg(to_jsonb(f)), ''[]''::jsonb) from public.get_featured_medals((select array_agg(gen_random_uuid()) from generate_series(1, 301))) f)') ->> '__error'));
    r := r || ('get_featured_medals: sin sesión pide iniciar sesión|Necesitas iniciar sesión.|' || pg_temp.sin_sesion('public.get_featured_medals(array[]::uuid[])'));
    -- Quitar una medalla manual limpia la destacada y no quita la carta que dio.
    perform public.admin_give_medal(ub, m_manrew, null);
    perform pg_temp.exec_as(ub, format('public.set_featured_medal(%L::uuid)', m_manrew));
    perform public.admin_revoke_medal(ub, m_manrew);
    r := r || ('Quitar una manual: la destacada queda vacía si era esa|null|' || coalesce((select featured_medal_id::text from public.profiles where id = ub), 'null'));
    r := r || ('Quitar una manual: ya no la tiene, pero la carta que dio se queda|0 · 1|' || pg_temp.tiene(ub, m_manrew) || ' · ' || pg_temp.qty(ub, rc3));
    -- Una destacada que no es la quitada se conserva.
    perform pg_temp.exec_as(ub, format('public.set_featured_medal(%L::uuid)', m_man));
    perform public.admin_give_medal(ub, m_manrew, null);
    perform public.admin_revoke_medal(ub, m_manrew);
    r := r || ('Quitar otra medalla no toca la destacada|' || m_man || '|' || (select featured_medal_id from public.profiles where id = ub));
    txt := pg_temp.exec_as(ub, 'public.set_featured_medal(null)');
    r := r || ('Destacar: quitarla (nulo) la deja vacía|sin error · null|' || txt || ' · ' || coalesce((select featured_medal_id::text from public.profiles where id = ub), 'null'));

    -- ======================== 8. DESACTIVADAS ========================
    perform public.admin_give_medal(uf, m_hold, null);
    perform pg_temp.exec_as(uf, format('public.set_featured_medal(%L::uuid)', m_hold));
    perform public.admin_save_medal(m_hold, jsonb_build_object('name', 'Se desactiva después ' || v_s, 'is_automatic', false, 'is_active', false, 'sort_order', 14));
    r := r || ('Desactivada: quien ya la tiene la conserva|1|' || pg_temp.tiene(uf, m_hold));
    r := r || ('Desactivada: sigue en su pantalla de medallas|1|' ||
               (select count(*) from jsonb_array_elements(pg_temp.como(uf, 'public.get_my_medals()') -> 'medals') m where (m ->> 'id')::uuid = m_hold));
    r := r || ('Desactivada: sigue destacada y los demás la ven|' || m_hold || '|' ||
               coalesce(pg_temp.destacadas(uc, array[uf]) -> 0 ->> 'medal_id', 'nada'));
    r := r || ('Desactivada: el chip del encabezado la sigue mostrando|' || m_hold || '|' || (pg_temp.como(uf, 'public.get_my_medal_status()') -> 'header' ->> 'id'));
    r := r || ('Desactivada: no se otorga a mano (la función del admin la rechaza)|Esa medalla está desactivada.|' || pg_temp.err(format('public.admin_give_medal(%L::uuid, %L::uuid, null)', uc, m_hold)));
    r := r || ('Desactivada: award_medal la ignora (false) y no deja nada|false · 0|' || public.award_medal(uc, m_hold, null) || ' · ' || pg_temp.tiene(uc, m_hold));
    r := r || ('Desactivada: «Volver a evaluar ahora» la rechaza|Esa medalla está desactivada.|' ||
               pg_temp.err(format('public.admin_reevaluate_medal(%L::uuid)', (select id from public.medals where slug = 'beta'))) );
    -- Quitar una manual desactivada sí se puede (limpieza).
    r := r || ('Desactivada: se le puede quitar a quien la tiene|true|' || public.admin_revoke_medal(uf, m_hold));
    -- Reactivar la devuelve a la circulación.
    perform public.admin_save_medal(m_hold, jsonb_build_object('name', 'Se desactiva después ' || v_s, 'is_automatic', false, 'is_active', true, 'sort_order', 14));
    r := r || ('Reactivar: se puede otorgar de nuevo|sin error|' || pg_temp.err(format('public.admin_give_medal(%L::uuid, %L::uuid, null)', uf, m_hold)));
    perform public.admin_revoke_medal(uf, m_hold);
    -- Una automática desactivada que se reactiva se entrega en la siguiente revisión de colección.
    r := r || ('Automática desactivada: nadie la tiene aunque cumpla la regla (A y B tienen cartas)|0 · 0|' || pg_temp.tiene(ua, m_inact) || ' · ' || pg_temp.tiene(ub, m_inact));
    perform public.admin_save_medal(m_inact, jsonb_build_object('name', 'Inactiva automática ' || v_s, 'is_automatic', true,
              'auto_rule', jsonb_build_object('type', 'card_count', 'threshold', 1), 'is_active', true, 'sort_order', 5));
    perform public.grant_cards_to_user(ua, jsonb_build_array(jsonb_build_object('card_id', a3, 'quantity', 1)));
    r := r || ('Reactivada: la siguiente entrega de cartas se la otorga a quien cumple|1|' || pg_temp.tiene(ua, m_inact));

    -- ======================== 9. «VOLVER A EVALUAR AHORA» ========================
    j := public.admin_reevaluate_medal(m_tw);
    r := r || ('Volver a evaluar: otorga a quien cae en el rango (primer y último segundo) y a nadie más|1 · 0 · 1 · 0|' ||
               pg_temp.tiene(t1, m_tw) || ' · ' || pg_temp.tiene(t2, m_tw) || ' · ' || pg_temp.tiene(t3, m_tw) || ' · ' || pg_temp.tiene(t4, m_tw));
    r := r || ('…los jugadores de hoy (fuera del rango) no la reciben|0 · 0|' || pg_temp.tiene(ua, m_tw) || ' · ' || pg_temp.tiene(ub, m_tw));
    r := r || ('…y entrega la carta de recompensa (inactiva) a quien la gana|1 · 1 · 0|' || pg_temp.qty(t1, rc4) || ' · ' || pg_temp.qty(t3, rc4) || ' · ' || pg_temp.qty(t2, rc4));
    r := r || ('…el resultado cuenta lo revisado y lo otorgado (al menos 2) y ninguna falla|ok · 0|' ||
               case when (j ->> 'awarded')::int >= 2 and (j ->> 'checked')::int >= (j ->> 'awarded')::int then 'ok' else j::text end || ' · ' || (j ->> 'failed'));
    j2 := public.admin_reevaluate_medal(m_tw);
    r := r || ('Volver a evaluar otra vez: no otorga nada nuevo ni repite cartas|0 · 1|' || (j2 ->> 'awarded') || ' · ' || pg_temp.qty(t1, rc4));
    r := r || ('Volver a evaluar: una medalla que se revisa sola se rechaza|Esa medalla se revisa sola: no hace falta volver a evaluarla.|' || pg_temp.err(format('public.admin_reevaluate_medal(%L::uuid)', m_cnt3)));
    r := r || ('Volver a evaluar: una manual se rechaza|Esa medalla se revisa sola: no hace falta volver a evaluarla.|' || pg_temp.err(format('public.admin_reevaluate_medal(%L::uuid)', m_man)));
    r := r || ('Volver a evaluar: una medalla que no existe se rechaza|Esa medalla no existe.|' || pg_temp.err('public.admin_reevaluate_medal(gen_random_uuid())'));
    r := r || ('El evaluador de colección NO revisa la ventana de tiempo (solo el botón)|0|' || (
               select pg_temp.n_medallas(ud) * 0 + (select count(*) from public.user_medals where user_id = ud and medal_id = m_tw)));

    -- ======================== 10. LO QUE VE CADA JUGADOR ========================
    j := pg_temp.como(ua, 'public.get_my_medals()');
    r := r || ('get_my_medals: solo las del propio jugador (A tiene 5: 1 carta, cadena, 3 cartas, dos específicas, la inactiva reactivada y la manual con carta; se cuentan las suyas)|' || pg_temp.n_medallas(ua) || '|' || jsonb_array_length(j -> 'medals'));
    r := r || ('…cada medalla trae lo de 1.3 más familia, nivel, número, marca y color; ni regla ni nota|awarded_at,color_hex,color_token,description,family_id,family_name,group_number,icon_url,id,intensity,is_featured,level_order,mark_url,name,slug|' ||
               (select string_agg(k2, ',' order by k2) from jsonb_object_keys(j -> 'medals' -> 0) k2));
    r := r || ('…y lo de arriba solo medals, featured_medal_id y has_more (ni reglas, ni cartas, ni notas)|featured_medal_id,has_more,medals|' ||
               (select string_agg(k2, ',' order by k2) from jsonb_object_keys(j) k2));
    r := r || ('…has_more avisa que hay más por descubrir sin decir cuántas|true|' || (j ->> 'has_more'));
    r := r || ('…un jugador sin medallas ve una lista vacía y has_more|0 · true|' ||
               jsonb_array_length(pg_temp.como(t4, 'public.get_my_medals()') -> 'medals') || ' · ' || (pg_temp.como(t4, 'public.get_my_medals()') ->> 'has_more'));
    r := r || ('get_my_medals, get_my_medal_status, mark_medal_seen y set_featured_medal: sin sesión piden iniciar sesión|Necesitas iniciar sesión. · Necesitas iniciar sesión. · Necesitas iniciar sesión. · Necesitas iniciar sesión.|' ||
               pg_temp.sin_sesion('public.get_my_medals()') || ' · ' || pg_temp.sin_sesion('public.get_my_medal_status()') || ' · ' ||
               pg_temp.sin_sesion('public.mark_medal_seen(gen_random_uuid())') || ' · ' || pg_temp.sin_sesion('public.set_featured_medal(null)'));

    -- Estado del encabezado y las pendientes
    j := pg_temp.como(t4, 'public.get_my_medal_status()');
    r := r || ('Estado: sin medallas, el encabezado no trae medalla y no hay pendientes|null · 0|' || coalesce(j ->> 'header', 'null') || ' · ' || jsonb_array_length(j -> 'unseen'));
    -- B: tiene m_rew, m_chain, m_man (destacada = nulo ahora). Se fijan fechas para saber cuál es «la última».
    update public.user_medals set awarded_at = timestamptz '2020-01-01 10:00:00-05' where user_id = ub and medal_id = m_rew;
    update public.user_medals set awarded_at = timestamptz '2020-01-02 10:00:00-05' where user_id = ub and medal_id = m_chain;
    update public.user_medals set awarded_at = timestamptz '2099-01-01 10:00:00-05' where user_id = ub and medal_id = m_man;
    j := pg_temp.como(ub, 'public.get_my_medal_status()');
    r := r || ('Estado: sin destacada, el encabezado muestra la última que consiguió|' || m_man || '|' || (j -> 'header' ->> 'id'));
    r := r || ('…y no la marca como destacada|false|' || (j -> 'header' ->> 'is_featured'));
    perform pg_temp.exec_as(ub, format('public.set_featured_medal(%L::uuid)', m_rew));
    j := pg_temp.como(ub, 'public.get_my_medal_status()');
    r := r || ('Estado: con una destacada, el encabezado muestra esa aunque no sea la última|' || m_rew || ' · true|' || (j -> 'header' ->> 'id') || ' · ' || (j -> 'header' ->> 'is_featured'));
    r := r || ('…el encabezado trae lo de 1.3 más el color y la intensidad del tinte|color_hex,color_token,icon_url,id,intensity,is_featured,name|' ||
               (select string_agg(k2, ',' order by k2) from jsonb_object_keys(j -> 'header') k2));
    update public.user_medals set awarded_at = timestamptz '2020-01-03 10:00:00-05' where user_id = ub and medal_id = m_man;
    j := pg_temp.como(ub, 'public.get_my_medal_status()');
    v_cnt := jsonb_array_length(j -> 'unseen');
    r := r || ('Pendientes: las tres sin ver, la más antigua primero|' || m_rew || ' · ' || m_chain || ' · ' || m_man || '|' ||
               (j -> 'unseen' -> 0 ->> 'id') || ' · ' || (j -> 'unseen' -> 1 ->> 'id') || ' · ' || (j -> 'unseen' -> 2 ->> 'id'));
    r := r || ('Pendientes: la que tiene carta de recompensa la trae completa (con su arte); las demás, nula|' || rc1 || ' · null|' ||
               (j -> 'unseen' -> 0 -> 'reward_card' ->> 'card_id') || ' · ' || coalesce((j -> 'unseen' -> 1 -> 'reward_card')::text, 'null'));
    r := r || ('Pendientes: cada una trae lo de 1.3 más número, marca y color|color_hex,color_token,description,group_number,icon_url,id,intensity,mark_url,name,reward_card|' ||
               (select string_agg(k2, ',' order by k2) from jsonb_object_keys(j -> 'unseen' -> 0) k2));
    -- Marcar como vista
    txt := pg_temp.exec_as(uc, format('public.mark_medal_seen(%L::uuid)', m_rew));
    r := r || ('mark_medal_seen: otro jugador no marca la medalla de B|sin error · ' || v_cnt || '|' || txt || ' · ' ||
               (select count(*) from public.user_medals where user_id = ub and seen_at is null));
    txt := pg_temp.exec_as(ub, format('public.mark_medal_seen(%L::uuid)', m_rew));
    r := r || ('mark_medal_seen: B marca la suya y deja de estar pendiente|sin error · ' || (v_cnt - 1) || ' · sí|' || txt || ' · ' ||
               (select count(*) from public.user_medals where user_id = ub and seen_at is null) || ' · ' ||
               case when (select seen_at from public.user_medals where user_id = ub and medal_id = m_rew) is not null then 'sí' else 'no' end);
    v_w := (select seen_at from public.user_medals where user_id = ub and medal_id = m_rew);
    txt := pg_temp.exec_as(ub, format('public.mark_medal_seen(%L::uuid)', m_rew));
    r := r || ('mark_medal_seen: marcarla otra vez no cambia la fecha|sí|' || case when v_w = (select seen_at from public.user_medals where user_id = ub and medal_id = m_rew) then 'sí' else 'no' end);
    r := r || ('Pendientes: el estado ya no la incluye|' || (v_cnt - 1) || '|' || jsonb_array_length(pg_temp.como(ub, 'public.get_my_medal_status()') -> 'unseen'));
    r := r || ('El jugador no puede escribir seen_at directo|permission denied for table user_medals|' ||
               pg_temp.sql_as(ub, format('update public.user_medals set seen_at = null where user_id = %L', ub)));

    -- has_more falso: quien tiene todas las medallas activas
    update public.medals set is_active = false where id <> m_man;
    perform public.admin_give_medal(uc, m_man, null);
    r := r || ('has_more: quien tiene todas las medallas activas ya no ve el aviso|false|' || (pg_temp.como(uc, 'public.get_my_medals()') ->> 'has_more'));
    r := r || ('has_more: quien no la tiene todavía sí|true|' || (pg_temp.como(t3, 'public.get_my_medals()') ->> 'has_more'));

    -- ======================== 11. PERMISOS Y RLS ========================
    r := r || ('Tablas: authenticated no lee user_medals, ni siquiera las suyas, ni la nota|permission denied for table user_medals · permission denied for table user_medals · permission denied for table user_medals|' ||
               pg_temp.sql_as(ua, 'select count(*) from public.user_medals') || ' · ' ||
               pg_temp.sql_as(ua, format('select medal_id from public.user_medals where user_id = %L', ua)) || ' · ' ||
               pg_temp.sql_as(ua, 'select note from public.user_medals'));
    r := r || ('Tablas: anon no lee user_medals|permission denied for table user_medals|' || pg_temp.exec_anon('select count(*) from public.user_medals'));
    r := r || ('Tablas: anon no lee medals: ni el nombre, ni la descripción, ni el ícono, ni todo junto|' || repeat('permission denied for table medals · ', 3) || 'permission denied for table medals|' ||
               pg_temp.exec_anon('select name from public.medals limit 1') || ' · ' || pg_temp.exec_anon('select description from public.medals limit 1') || ' · ' ||
               pg_temp.exec_anon('select icon_url from public.medals limit 1') || ' · ' || pg_temp.exec_anon('select * from public.medals'));
    r := r || ('Tablas: anon tampoco cuenta ni pregunta por una medalla (count y filtro por slug)|permission denied for table medals · permission denied for table medals|' ||
               pg_temp.exec_anon('select count(*) from public.medals') || ' · ' || pg_temp.exec_anon('select id from public.medals where slug = ''beta'''));
    r := r || ('Tablas: authenticated no lee medals: ni el nombre, ni la descripción, ni el ícono, ni todo junto|' || repeat('permission denied for table medals · ', 3) || 'permission denied for table medals|' ||
               pg_temp.sql_as(ua, 'select name from public.medals limit 1') || ' · ' || pg_temp.sql_as(ua, 'select description from public.medals limit 1') || ' · ' ||
               pg_temp.sql_as(ua, 'select icon_url from public.medals limit 1') || ' · ' || pg_temp.sql_as(ua, 'select * from public.medals'));
    r := r || ('Tablas: authenticated tampoco lee las que SÍ ganó (ni siquiera con su id)|permission denied for table medals|' ||
               pg_temp.sql_as(ua, format('select name from public.medals where id = %L', m_man)));
    r := r || ('Tablas: sin ningún permiso de columna ni política (medals y user_medals, anon y authenticated)|0 · 0|' ||
               (select count(*) from (values ('anon'), ('authenticated')) q(rol), (values ('public.medals'), ('public.user_medals')) t(tabla)
                where has_any_column_privilege(q.rol, t.tabla, 'select') or has_table_privilege(q.rol, t.tabla, 'select')) || ' · ' ||
               (select count(*) from pg_policy where polrelid in ('public.medals'::regclass, 'public.user_medals'::regclass)));
    -- Un jugador solo ve las medallas que ganó, y solo por las funciones.
    j := pg_temp.como(ua, 'public.get_my_medals()');
    r := r || ('Lo que ve un jugador: existen medallas que A no ganó, y ninguna sale en get_my_medals|true · 0|' ||
               (select (count(*) > 0)::text from public.medals m where not exists (select 1 from public.user_medals um where um.user_id = ua and um.medal_id = m.id)) || ' · ' ||
               (select count(*) from jsonb_array_elements(j -> 'medals') e
                where not exists (select 1 from public.user_medals um where um.user_id = ua and um.medal_id = (e ->> 'id')::uuid)));
    r := r || ('Lo que ve un jugador: ni el nombre de una medalla no ganada aparece en lo que recibe (get_my_medals y get_my_medal_status)|0|' ||
               (select count(*) from public.medals m
                where not exists (select 1 from public.user_medals um where um.user_id = ua and um.medal_id = m.id)
                  and (position(m.name in j::text) > 0 or position(m.name in (pg_temp.como(ua, 'public.get_my_medal_status()'))::text) > 0)));
    r := r || ('Lo que ve un jugador sin medallas (T4): lista vacía y nada en el encabezado|0 · nulo|' ||
               jsonb_array_length(pg_temp.como(t4, 'public.get_my_medals()') -> 'medals') || ' · ' ||
               case when (pg_temp.como(t4, 'public.get_my_medal_status()') -> 'header') = 'null'::jsonb or (pg_temp.como(t4, 'public.get_my_medal_status()') -> 'header') is null then 'nulo' else 'algo' end);
    r := r || ('Tablas: authenticated no lee la regla ni la carta de recompensa|permission denied for table medals · permission denied for table medals|' ||
               pg_temp.sql_as(ua, 'select auto_rule from public.medals limit 1') || ' · ' || pg_temp.sql_as(ua, 'select reward_card_id from public.medals limit 1'));
    r := r || ('Tablas: authenticated no escribe en medals|permission denied for table medals · permission denied for table medals · permission denied for table medals|' ||
               pg_temp.sql_as(ua, 'insert into public.medals (slug, name) values (''x'', ''x'')') || ' · ' ||
               pg_temp.sql_as(ua, 'update public.medals set name = ''x''') || ' · ' || pg_temp.sql_as(ua, 'delete from public.medals'));
    r := r || ('Tablas: authenticated no escribe en user_medals|permission denied for table user_medals · permission denied for table user_medals · permission denied for table user_medals|' ||
               pg_temp.sql_as(ua, format('insert into public.user_medals (user_id, medal_id) values (%L, %L)', ua, m_man)) || ' · ' ||
               pg_temp.sql_as(ua, 'update public.user_medals set note = ''x''') || ' · ' || pg_temp.sql_as(ua, 'delete from public.user_medals'));
    r := r || ('Tablas: anon no escribe en ninguna|permission denied for table medals · permission denied for table user_medals|' ||
               pg_temp.exec_anon('insert into public.medals (slug, name) values (''x'', ''x'')') || ' · ' ||
               pg_temp.exec_anon('insert into public.user_medals (user_id, medal_id) values (gen_random_uuid(), gen_random_uuid())'));
    r := r || ('Tablas: nadie del navegador marca una carta como carta de medalla|permission denied for table cards|' ||
               pg_temp.sql_as(ua, format('update public.cards set is_medal_reward = true where id = %L', a1)));
    r := r || ('Tablas: ambas tienen RLS|2|' || (select count(*) from pg_class where oid in ('public.medals'::regclass, 'public.user_medals'::regclass) and relrowsecurity));
    r := r || ('Funciones internas y del admin: ni anon ni authenticated; sí service_role (10)|0 · 0 · 10|' ||
               (select count(*) from unnest(array['public.medal_rule_trigger(text)', 'public.medal_rule_valid(jsonb)', 'public.medal_rule_met(uuid, jsonb)',
                  'public.medal_reward_card_json(uuid, uuid)', 'public.award_medal(uuid, uuid, text)', 'public.evaluate_collection_medals(uuid)',
                  'public.admin_save_medal(uuid, jsonb)', 'public.admin_give_medal(uuid, uuid, text)', 'public.admin_revoke_medal(uuid, uuid)',
                  'public.admin_reevaluate_medal(uuid)']) f where has_function_privilege('anon', f, 'execute')) || ' · ' ||
               (select count(*) from unnest(array['public.medal_rule_trigger(text)', 'public.medal_rule_valid(jsonb)', 'public.medal_rule_met(uuid, jsonb)',
                  'public.medal_reward_card_json(uuid, uuid)', 'public.award_medal(uuid, uuid, text)', 'public.evaluate_collection_medals(uuid)',
                  'public.admin_save_medal(uuid, jsonb)', 'public.admin_give_medal(uuid, uuid, text)', 'public.admin_revoke_medal(uuid, uuid)',
                  'public.admin_reevaluate_medal(uuid)']) f where has_function_privilege('authenticated', f, 'execute')) || ' · ' ||
               (select count(*) from unnest(array['public.medal_rule_trigger(text)', 'public.medal_rule_valid(jsonb)', 'public.medal_rule_met(uuid, jsonb)',
                  'public.medal_reward_card_json(uuid, uuid)', 'public.award_medal(uuid, uuid, text)', 'public.evaluate_collection_medals(uuid)',
                  'public.admin_save_medal(uuid, jsonb)', 'public.admin_give_medal(uuid, uuid, text)', 'public.admin_revoke_medal(uuid, uuid)',
                  'public.admin_reevaluate_medal(uuid)']) f where has_function_privilege('service_role', f, 'execute')));
    r := r || ('Funciones del jugador: authenticated sí, anon no (5)|5 · 0|' ||
               (select count(*) from unnest(array['public.get_my_medals()', 'public.get_my_medal_status()', 'public.mark_medal_seen(uuid)',
                  'public.set_featured_medal(uuid)', 'public.get_featured_medals(uuid[])']) f where has_function_privilege('authenticated', f, 'execute')) || ' · ' ||
               (select count(*) from unnest(array['public.get_my_medals()', 'public.get_my_medal_status()', 'public.mark_medal_seen(uuid)',
                  'public.set_featured_medal(uuid)', 'public.get_featured_medals(uuid[])']) f where has_function_privilege('anon', f, 'execute')));
    r := r || ('Funciones nuevas: ninguna con EXECUTE para PUBLIC y todas SECURITY DEFINER con search_path fijo|0 · 22|' ||
               (select count(*) from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
                where p.pronamespace = 'public'::regnamespace and (p.proname like 'medal\_%' or p.proname in ('award_medal', 'evaluate_collection_medals', 'admin_save_medal',
                  'admin_give_medal', 'admin_revoke_medal', 'admin_reevaluate_medal', 'get_my_medals', 'get_my_medal_status', 'mark_medal_seen',
                  'set_featured_medal', 'get_featured_medals')) and x.grantee = 0 and x.privilege_type = 'EXECUTE') || ' · ' ||
               (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prosecdef and p.proconfig = array['search_path=public']
                and (p.proname like 'medal\_%' or p.proname in ('award_medal', 'evaluate_collection_medals', 'admin_save_medal',
                  'admin_give_medal', 'admin_revoke_medal', 'admin_reevaluate_medal', 'get_my_medals', 'get_my_medal_status', 'mark_medal_seen',
                  'set_featured_medal', 'get_featured_medals'))));
    r := r || ('Un jugador no ejecuta las del admin ni el evaluador|permission denied for function admin_give_medal · permission denied for function evaluate_collection_medals|' ||
               pg_temp.exec_as(ua, format('public.admin_give_medal(%L::uuid, %L::uuid, null)', ua, m_man)) || ' · ' ||
               pg_temp.exec_as(ua, format('public.evaluate_collection_medals(%L::uuid)', ua)));
    r := r || ('Las funciones reemplazadas conservan sus permisos|open_pack_for_user: anon no, authenticated no, service_role sí · grant_cards_to_user: igual · accept_trade: authenticated sí · is_card_secret: authenticated sí|' ||
               'open_pack_for_user: anon ' || case when has_function_privilege('anon', 'public.open_pack_for_user(uuid, uuid)', 'execute') then 'sí' else 'no' end ||
               ', authenticated ' || case when has_function_privilege('authenticated', 'public.open_pack_for_user(uuid, uuid)', 'execute') then 'sí' else 'no' end ||
               ', service_role ' || case when has_function_privilege('service_role', 'public.open_pack_for_user(uuid, uuid)', 'execute') then 'sí' else 'no' end ||
               ' · grant_cards_to_user: ' || case when has_function_privilege('authenticated', 'public.grant_cards_to_user(uuid, jsonb)', 'execute') or has_function_privilege('anon', 'public.grant_cards_to_user(uuid, jsonb)', 'execute') then 'abierta' else 'igual' end ||
               ' · accept_trade: authenticated ' || case when has_function_privilege('authenticated', 'public.accept_trade(uuid)', 'execute') then 'sí' else 'no' end ||
               ' · is_card_secret: authenticated ' || case when has_function_privilege('authenticated', 'public.is_card_secret(uuid)', 'execute') then 'sí' else 'no' end);
    r := r || ('open_pack_for_user conserva el muestreo de 2.7.B (pesos, carta de la semana y -ln(1 - random()))|sí|' ||
               (select case when position('variant_draw_weight' in d) > 0 and position('weekly_featured_multiplier' in d) > 0 and position('-ln(1 - random())' in d) > 0
                              and position('weekly_cards' in d) > 0 then 'sí' else 'no' end
                from (select pg_get_functiondef('public.open_pack_for_user(uuid, uuid)'::regprocedure) as d) q));
    r := r || ('redeem_code no se tocó: sigue llamando a open_pack_for_user y sin llamar al evaluador|sí|' ||
               (select case when position('open_pack_for_user' in d) > 0 and position('evaluate_collection_medals' in d) = 0 then 'sí' else 'no' end
                from (select pg_get_functiondef('public.redeem_code(text)'::regprocedure) as d) q));
    r := r || ('Claves foráneas: user_medals.user_id borra en cascada y profiles.featured_medal_id queda en nulo|c · n|' ||
               (select confdeltype::text from pg_constraint where conrelid = 'public.user_medals'::regclass and contype = 'f' and confrelid = 'auth.users'::regclass) || ' · ' ||
               (select confdeltype::text from pg_constraint where conrelid = 'public.profiles'::regclass and contype = 'f' and confrelid = 'public.medals'::regclass));


    -- ======================== 13. UNA CARTA DE MEDALLA ACTIVA NO SALE POR NINGÚN SORTEO ========================
    -- Las 4 cartas de medalla (rc3 común, r2 rara, e2 épica, l2 legendaria) están ACTIVAS en expansiones activas. Cada vía de
    -- sorteo o entrega al azar se prueba en un universo donde la de medalla sería la única (o una de las únicas) posibles.
    update public.medals set is_active = false;
    insert into auth.users (id, email, raw_user_meta_data) values (ux, 'med-x-' || ux || '@example.invalid', '{"full_name":"Prueba X"}');
    perform public.grant_coins(ux, 100000, 'admin_gift', 'prueba', 'med-x', 'med-x-' || ux);
    r := r || ('Premisa: las 4 cartas de medalla de la prueba están activas, en expansión activa y marcadas|4|' ||
               (select count(*) from public.cards c join public.card_sets s on s.id = c.set_id
                where c.id in (rc3, r2, e2, l2) and c.is_active and s.is_active and c.is_medal_reward));
    insert into public.pack_types (name, cards_count, rarity_weights, allowed_set_ids)
      values ('MED Sobre de reserva ' || v_s, 300, '{"rara":100}', array[s3]) returning id into p_res;

    -- Sobres, reserva con pesos: la rareza sorteada (rara) solo tiene la de medalla, así que se va a la reserva.
    j := public.open_pack_for_user(ux, p_res);
    r := r || ('Sobres, reserva: pidiendo rara, donde la única rara activa es de medalla, salen 300 cartas normales (épica o legendaria) y ninguna de medalla|0 · 300|' ||
               (select count(*) from jsonb_array_elements(j -> 'cards') c where (c ->> 'card_id')::uuid in (rc3, r2, e2, l2)) || ' · ' ||
               (select count(*) from jsonb_array_elements(j -> 'cards') c where (c ->> 'card_id')::uuid in (e1, l1)));
    -- Sobres, red de seguridad (sorteo uniforme sin pesos): si lo único activo de la expansión es de medalla, no hay carta.
    update public.cards set is_active = false where id in (e1, l1);
    r := r || ('Sobres, red de seguridad: si todo lo activo de la expansión es de medalla, el sobre falla en vez de darla|No hay cartas disponibles para este sobre. Contacta a un admin.|' ||
               pg_temp.err(format('public.open_pack_for_user(%L::uuid, %L::uuid)', ux, p_res)));
    update public.cards set is_active = true where id in (e1, l1);

    -- Canje de un código y regalos: pasan por open_pack_for_user (se prueba el canje de verdad y los demás por estructura).
    v_cod := 'MEDA-' || upper(substr(v_s, 1, 4)) || '-' || upper(substr(v_s, 5, 2)) || '01';
    insert into public.codes (code, pack_type_id, max_uses) values (v_cod, p_med, 1);
    j := pg_temp.como(ux, format('public.redeem_code(%L)', v_cod));
    r := r || ('Canje de un código con un sobre de 300 cartas en una expansión con carta de medalla: ninguna es de medalla|0 · 300|' ||
               (select count(*) from jsonb_array_elements(j -> 'cards') c where (c ->> 'card_id')::uuid = rc3) || ' · ' ||
               (select count(*) from jsonb_array_elements(coalesce(j -> 'cards', '[]'::jsonb)) c where (c ->> 'card_id')::uuid = nm) || coalesce(' ' || (j ->> '__error'), ''));
    r := r || ('redeem_code, open_gift y buy_shop_item abren sus sobres con open_pack_for_user (no tienen sorteo propio)|sí · sí · sí|' ||
               (select case when position('open_pack_for_user' in pg_get_functiondef('public.redeem_code(text)'::regprocedure)) > 0 then 'sí' else 'no' end) || ' · ' ||
               (select case when position('open_pack_for_user' in pg_get_functiondef('public.open_gift(uuid)'::regprocedure)) > 0 then 'sí' else 'no' end) || ' · ' ||
               (select case when position('open_pack_for_user' in pg_get_functiondef('public.buy_shop_item(uuid)'::regprocedure)) > 0 then 'sí' else 'no' end));

    -- Tienda: el sobre de la tienda (compra de verdad) y la carta misteriosa (compra de verdad y el sorteo directo).
    i_pk := (public.admin_upsert_shop_item(null, 'pack', 'MED Sobre ' || v_s, null, null, p_med, 1, null, 10, true, null, null, null, null, null, 0) ->> 'id')::uuid;
    j := pg_temp.como(ux, format('public.buy_shop_item(%L::uuid)', i_pk));
    r := r || ('Tienda, sobre: la compra entrega 300 cartas y ninguna es de medalla|0 · 300|' ||
               (select count(*) from jsonb_array_elements(coalesce(j -> 'cards', j #> '{delivery,cards}', '[]'::jsonb)) c where (c ->> 'card_id')::uuid = rc3) || ' · ' ||
               (select count(*) from jsonb_array_elements(coalesce(j -> 'cards', j #> '{delivery,cards}', '[]'::jsonb)) c where (c ->> 'card_id')::uuid = nm));
    r := r || ('Carta misteriosa: pidiendo solo rara en la expansión donde la única rara es de medalla, no hay carta que dar|No hay cartas disponibles para esta carta misteriosa.|' ||
               pg_temp.err(format('public.draw_shop_random_card(%L::uuid, %L::jsonb)', ux, jsonb_build_object('weights', jsonb_build_object('rara', 1), 'set_ids', jsonb_build_array(s3))::text)));
    v_cnt := 0; v_cnt2 := 0;
    for iv in 1..60 loop
      txt := public.draw_shop_random_card(ux, jsonb_build_object('weights', jsonb_build_object('epica', 1, 'legendaria', 1, 'rara', 1), 'set_ids', jsonb_build_array(s3)))::text;
      if txt::uuid in (rc3, r2, e2, l2) then v_cnt := v_cnt + 1; end if;
      if txt::uuid in (e1, l1) then v_cnt2 := v_cnt2 + 1; end if;
    end loop;
    r := r || ('Carta misteriosa: en 60 sorteos entre épica, legendaria y rara de esa expansión salen siempre las normales y nunca una de medalla|0 · 60|' || v_cnt || ' · ' || v_cnt2);
    i_mis := (public.admin_upsert_shop_item(null, 'random_card', 'MED Misteriosa ' || v_s, null, null, null, 1,
                jsonb_build_object('weights', jsonb_build_object('epica', 1, 'legendaria', 1), 'set_ids', jsonb_build_array(s3)), 10, true, null, null, null, null, null, 0) ->> 'id')::uuid;
    j := pg_temp.como(ux, format('public.buy_shop_item(%L::uuid)', i_mis));
    r := r || ('Carta misteriosa: la compra de verdad entrega una carta normal (e1 o l1), no una de medalla|sí|' ||
               case when coalesce(j #>> '{delivery,card,slug}', j ->> '__error') in ('med-' || v_s || '-e1', 'med-' || v_s || '-l1') then 'sí'
                    else 'no (' || left(j::text, 200) || ')' end);

    -- Carta de la semana: sin ninguna común ni rara normal activa, no se elige la de medalla (queda sin carta).
    update public.cards set is_active = false where id in (a1, a2, a3, a4, a5, a6, nm);
    r := r || ('Carta de la semana: si las únicas comunes y raras activas son de medalla, no se elige ninguna|nulo · 0|' ||
               coalesce((select card_id::text from public.ensure_weekly_card(date '2030-01-03')), 'nulo') || ' · ' ||
               (select count(*) from public.weekly_cards where week_start = date '2030-01-03'));
    update public.cards set is_active = true where id = a1;
    r := r || ('…y con una común normal activa sale esa (a1), nunca la de medalla|' || a1 || '|' ||
               coalesce((select card_id::text from public.ensure_weekly_card(date '2030-01-10')), 'nulo'));
    r := r || ('El admin tampoco puede poner una carta de medalla como carta de la semana|Una carta secreta no puede ser la carta de la semana.|' ||
               pg_temp.err(format('public.admin_set_weekly_card(date ''2030-01-17'', %L::uuid)', rc3)));
    update public.cards set is_active = true where id in (a2, a3, a4, a5, a6, nm);

    -- Premios de temporada por defecto: ya probado en la sección 5 (120 sorteos de los tres grupos). Aquí, un universo
    -- donde lo único elegible de «legendaria» y «rara» sería de medalla.
    update public.cards set is_active = false where id in (l1, e1);
    v_cnt := 0;
    for iv in 1..20 loop
      if public.draw_default_season_prize_card(ux, 'legendaria', '{}') is not null then v_cnt := v_cnt + 1; end if;
      if public.draw_default_season_prize_card(ux, 'rara', '{}') is not null then v_cnt := v_cnt + 1; end if;
    end loop;
    r := r || ('Premio por defecto: con solo cartas de medalla elegibles en «legendaria» y «rara», no sale ninguna (0 de 40)|0|' || v_cnt);
    update public.cards set is_active = true where id in (l1, e1);

    -- Forja: resultado (rara y épica), variante y consuelo. Reloj de pruebas: un día distinto por forja.
    select forge_odds, forge_min_cards, forge_max_cards, forge_keep_copies, allow_test_clock, test_clock_offset_minutes
      into v_old_odds, v_fmin, v_fmax, v_fkeep, v_allow, v_off from public.game_settings where id = true;
    update public.game_settings set forge_min_cards = 3, forge_max_cards = 6, forge_keep_copies = 1, allow_test_clock = true;
    perform public.increase_user_card(ux, a1, 4);
    -- Épica forzada con la única épica normal (e1) apagada: la de medalla (e2) no puede salir, sale «fail» con consuelo en monedas.
    update public.cards set is_active = false where id = e1;
    perform pg_temp.forzar_forja('epic');
    update public.game_settings set test_clock_offset_minutes = 600 * 1440;
    j := pg_temp.forja(ux, a1, 3);
    r := r || ('Forja, épica forzada con la única épica normal apagada: sale «fail», sin carta, y el consuelo es en monedas|fail · nulo · ' ||
               (select coins * 3 from public.forge_consolation_values where rarity = 'comun') || '|' ||
               coalesce(j ->> 'outcome', j ->> '__error') || ' · ' || coalesce(j ->> 'card', 'nulo') || ' · ' || coalesce(j ->> 'coins_returned', '?'));
    update public.cards set is_active = true where id = e1;
    -- Rara forzada: la única rara activa es de medalla (r2), así que tampoco sale.
    perform pg_temp.forzar_forja('rare');
    update public.game_settings set test_clock_offset_minutes = 601 * 1440;
    perform public.increase_user_card(ux, a1, 3);
    j := pg_temp.forja(ux, a1, 3);
    r := r || ('Forja, rara forzada con la única rara activa de medalla: sale «fail» y sin carta|fail · nulo|' || coalesce(j ->> 'outcome', j ->> '__error') || ' · ' || coalesce(j ->> 'card', 'nulo'));
    -- Épica forzada con e1 activa: 12 forjas, siempre e1 (si la de medalla pudiera salir, saldría la mitad de las veces).
    perform pg_temp.forzar_forja('epic');
    for iv in 1..12 loop
      update public.game_settings set test_clock_offset_minutes = (700 + iv) * 1440;
      perform public.increase_user_card(ux, a1, 3);
      perform pg_temp.forja(ux, a1, 3);
    end loop;
    r := r || ('Forja, épica forzada con e1 activa: en 12 forjas salen 12 épicas y todas son e1, ninguna la de medalla|12 · 12 · 0|' ||
               (select count(*) from public.forge_runs where user_id = ux and outcome = 'epic') || ' · ' ||
               (select count(*) from public.forge_runs where user_id = ux and outcome = 'epic' and result_card_id = e1) || ' · ' ||
               (select count(*) from public.forge_runs where user_id = ux and result_card_id in (rc3, r2, e2, l2)));
    -- Variantes: una variante de a2 que además es carta de medalla (vm) y una normal (vn). La forja solo puede dar vn.
    insert into public.cards (id, set_id, slug, name, rarity, power, sort_order, is_active, variant_of) values
      (vm, s1, 'med-' || v_s || '-vm', 'MED ' || v_s || ' VM variante de medalla', 'rara', 1, 99915, true, a2),
      (vn, s1, 'med-' || v_s || '-vn', 'MED ' || v_s || ' VN variante normal', 'rara', 1, 99916, true, a2);
    update public.cards set is_medal_reward = true where id = vm;
    j := public.forge_compute_weights(jsonb_build_array(jsonb_build_object('card_id', a2, 'quantity', 3)));
    r := r || ('Forja, variantes posibles de a2 con una variante de medalla y una normal: solo la normal (vn)|1 · ' || vn || '|' ||
               jsonb_array_length(j -> 'candidates') || ' · ' || coalesce(j #>> '{candidates,0,card_id}', 'nulo'));
    perform pg_temp.forzar_forja('variant');
    perform public.increase_user_card(ux, a2, 4);
    for iv in 1..12 loop
      update public.game_settings set test_clock_offset_minutes = (800 + iv) * 1440;
      perform public.increase_user_card(ux, a2, 3);
      perform pg_temp.forja(ux, a2, 3);
    end loop;
    r := r || ('Forja, variante forzada: en 12 forjas salen 12 variantes y todas son la normal (vn), ninguna la de medalla|12 · 12 · 0|' ||
               (select count(*) from public.forge_runs where user_id = ux and outcome = 'variant') || ' · ' ||
               (select count(*) from public.forge_runs where user_id = ux and outcome = 'variant' and result_card_id = vn) || ' · ' ||
               (select count(*) from public.forge_runs where user_id = ux and result_card_id = vm));
    update public.cards set is_active = false where id = vn;
    j := public.forge_compute_weights(jsonb_build_array(jsonb_build_object('card_id', a2, 'quantity', 3)));
    update public.game_settings set test_clock_offset_minutes = 900 * 1440;
    perform public.increase_user_card(ux, a2, 3);
    j2 := pg_temp.forja(ux, a2, 3);
    r := r || ('Forja, solo queda la variante de medalla: no hay variante posible y la forja sale «fail» aunque se pida variante|0 · fail · nulo|' ||
               jsonb_array_length(j -> 'candidates') || ' · ' || coalesce(j2 ->> 'outcome', j2 ->> '__error') || ' · ' || coalesce(j2 ->> 'card', 'nulo'));
    r := r || ('Ningún usuario de prueba de la forja ni del sorteo recibió una carta de medalla por azar (sin contar la de medalla ganada)|0|' ||
               (select count(*) from public.user_cards where user_id = ux and card_id in (rc3, r2, e2, l2, vm)));
    update public.game_settings set forge_odds = v_old_odds, forge_min_cards = v_fmin, forge_max_cards = v_fmax,
                                    forge_keep_copies = v_fkeep, allow_test_clock = v_allow, test_clock_offset_minutes = v_off;

    -- Lista cerrada: toda función de public que sortea cartas con random() usa la regla de secretas o is_medal_reward.
    -- La única excepción es la simulación del admin, que sortea solo el resultado, no una carta. Una función nueva que
    -- sortee cartas sin esa regla hace fallar esta comprobación.
    select string_agg(p.proname, ', ' order by p.proname) into v_extra
    from pg_proc p
    where p.pronamespace = 'public'::regnamespace and p.prosrc ~ 'random\(\)' and p.prosrc ~ 'public\.cards|from cards| cards c'
      and position('is_medal_reward' in p.prosrc) = 0 and position('is_card_secret' in p.prosrc) = 0;
    r := r || ('Lista cerrada: las únicas funciones que sortean con random() y mencionan cartas sin la regla de secretas ni is_medal_reward|admin_forge_simulate|' || coalesce(v_extra, 'ninguna'));

    -- Deshace TODO lo de arriba (rollback interno a propósito).
    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;  -- un error de verdad: se muestra tal cual
      end if;
  end;

  -- ======================== 12. NO QUEDÓ NADA ========================
  r := r || ('Sin datos: cuentas de prueba que quedaron|0|' || (select count(*) from auth.users where email like 'med-%@example.invalid'));
  r := r || ('Sin datos: cartas, expansiones y sobres de prueba que quedaron|0|' ||
             ((select count(*) from public.cards where slug like 'med-%') + (select count(*) from public.card_sets where slug like 'med-%') +
              (select count(*) from public.pack_types where name like 'MED %')));
  r := r || ('Sin datos: las medallas son las de antes y siguen activas|' || v_med_antes || ' · 0|' ||
             (select count(*) from public.medals) || ' · ' || (select count(*) from public.medals where not is_active and slug in
              ('coleccionista-i', 'coleccionista-ii', 'coleccionista-iii', 'beta', 'artista', 'gran-artista', 'patreon')));
  r := r || ('Sin datos: ninguna carta quedó marcada por la prueba|0|' || (select count(*) from public.cards where is_medal_reward and slug like 'med-%'));
  r := r || ('Sin datos: el disparador de la prueba no quedó|0|' || (select count(*) from pg_trigger where tgname = 'zz_fallo_medallas'));
  r := r || ('Las cartas activas siguen siendo las mismas|' || v_activas_antes || '|' || (select count(*) from public.cards where is_active));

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

select * from pg_temp.prueba_medallas();
