-- ============================================================================
-- PRUEBA: la forja de cartas (migración 20261021000000_forge).
-- Para el SQL Editor de PRUEBAS. NO DEJA DATOS: todo corre dentro de un bloque que siempre se
-- deshace (rollback interno provocado a propósito). Crea tres cuentas de mentira y unas 20 cartas
-- de mentira dentro de ese bloque, apaga las demás cartas y expansiones, mueve el reloj de pruebas
-- solo ahí dentro y simula a los jugadores con el rol `authenticated` y un `auth.uid()` fijo. Da
-- igual lo que tengas cargado en Pruebas: todo vuelve a como estaba.
--
--   1. Las copias que sobran: cantidad − máximo(las que se conservan, las de mazo) − las
--      comprometidas en intercambios pendientes; no salen legendarias ni ocultas.
--   2. Las probabilidades efectivas (pesos, bonos, carta extra, topes), con y sin variante
--      disponible, con una variante que suma el bono y con otra variante posible que lo quita.
--   3. El medidor: solo niveles (bajas, medias, altas), nunca porcentajes ni pesos.
--   4. La simulación del admin: con variante posible sale variante; sin ella nunca; cartas raras
--      suben la frecuencia de rara frente a comunes; sin ningún resultado posible, siempre falla; y
--      no toca ningún dato.
--   5. La forja: resultados forzados (rara, épica, variante, falla), el consuelo por rareza (que no
--      cuenta para la temporada), que las cartas puestas se pierden y que nunca sale una variante,
--      una carta oculta o una de una expansión oculta como rara o épica; que la variante se reparte
--      según las copias puestas de su base; y que sin ningún resultado posible siempre falla.
--   6. Lo que no se puede: legendarias, ocultas, cartas de un mazo, la última copia, cartas de un
--      intercambio pendiente, cantidades fuera de rango y formatos inválidos.
--   7. La forja diaria: una gratis por día de juego; la segunda falla sin ficha y funciona con una.
--   8. Permisos, restricciones, llaves ON DELETE y que no queda ningún dato.
--
-- NO prueba dos forjas simultáneas: el SQL Editor usa una sola conexión. Eso lo cubre
-- supabase/pruebas/prueba_concurrencia_forja.mjs (se corre aparte, contra Pruebas).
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

create or replace function pg_temp.err(p_uid uuid, p_sql text)
returns text
language sql
as $$
  select coalesce(pg_temp.como(p_uid, p_sql) ->> '__error', 'sin error');
$$;

-- Ejecuta una sentencia (select, insert...) como el jugador y devuelve su error, o «sin error».
create or replace function pg_temp.err_sentencia(p_uid uuid, p_sql text)
returns text
language plpgsql
as $$
begin
  perform set_config('request.jwt.claim.sub', p_uid::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    execute p_sql;
    execute 'reset role';
    return 'sin error';
  exception when others then
    execute 'reset role';
    return sqlerrm;
  end;
end;
$$;

-- Pone el reloj de pruebas n días después de hoy (cada n es otro día de juego).
create or replace function pg_temp.dia(p_n integer)
returns void
language plpgsql
as $$
begin
  update public.game_settings set allow_test_clock = true, test_clock_offset_minutes = p_n * 1440;
end;
$$;

-- Los pesos base de la forja (fail, variant, rare, epic); los bonos y topes quedan como estén.
create or replace function pg_temp.pesos(p_fail numeric, p_variant numeric, p_rare numeric, p_epic numeric)
returns void
language plpgsql
as $$
begin
  update public.game_settings
  set forge_odds = jsonb_set(forge_odds, '{weights}',
    jsonb_build_object('fail', p_fail, 'variant', p_variant, 'rare', p_rare, 'epic', p_epic));
end;
$$;

-- Una sola carta como lista jsonb: [{card_id, quantity}].
create or replace function pg_temp.cartas_json(p_card uuid, p_qty integer)
returns jsonb
language sql
as $$
  select jsonb_build_array(jsonb_build_object('card_id', p_card, 'quantity', p_qty));
$$;

-- Ejecuta una expresión como el admin (sin sesión de jugador) y devuelve su error, o «sin error».
create or replace function pg_temp.err_servicio(p_expr text)
returns text
language plpgsql
as $$
begin
  execute 'select ' || p_expr;
  return 'sin error';
exception when others then
  return sqlerrm;
end;
$$;

-- Fuerza un resultado: pone en 1 el peso de ese resultado y en 0 los demás, y pone en 0 el tope de
-- rara o de épica cuando no es el forzado (así los bonos por rareza de las cartas puestas no lo mueven).
create or replace function pg_temp.forzar(p_resultado text)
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

-- «[{card_id, quantity}...]» como texto jsonb para armar las llamadas.
create or replace function pg_temp.cartas(variadic p_pares text[])
returns text
language sql
as $$
  select '''' || coalesce(jsonb_agg(jsonb_build_object('card_id', p_pares[i], 'quantity', p_pares[i + 1]::integer))::text, '[]') || '''::jsonb'
  from generate_series(1, array_length(p_pares, 1), 2) i;
$$;

-- Una probabilidad sin ceros de más: 0.7143, 0.5, 0.
create or replace function pg_temp.p(p_json jsonb, p_clave text)
returns text
language sql
as $$
  select trim_scale((p_json #>> array['probabilities', p_clave])::numeric)::text;
$$;

create or replace function pg_temp.prueba_forja()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $$
declare
  v_a uuid := gen_random_uuid();
  v_b uuid := gen_random_uuid();
  v_c uuid := gen_random_uuid();
  v_set uuid;
  v_set_off uuid := gen_random_uuid();
  v_s text := substr(md5(random()::text), 1, 6);
  c1 uuid := gen_random_uuid();   -- común, con la variante v1
  c2 uuid := gen_random_uuid();   -- común, con la variante v2
  c3 uuid := gen_random_uuid();   -- común, su variante está oculta (no cuenta)
  r1 uuid := gen_random_uuid();   -- rara
  r2 uuid := gen_random_uuid();   -- rara
  e1 uuid := gen_random_uuid();   -- épica
  l1 uuid := gen_random_uuid();   -- legendaria
  v1 uuid := gen_random_uuid();   -- variante de c1
  v2 uuid := gen_random_uuid();   -- variante de c2
  v_hid uuid := gen_random_uuid();      -- variante OCULTA de c3
  c_hid uuid := gen_random_uuid();      -- común oculta
  r_hid uuid := gen_random_uuid();      -- rara oculta
  r_set uuid := gen_random_uuid();      -- rara de una expansión oculta
  v_pesos_defecto constant jsonb := '{
    "weights": {"fail": 50, "variant": 30, "rare": 15, "epic": 5},
    "per_copy": {"rare_card": {"rare": 3, "epic": 1}, "epic_card": {"rare": 5, "epic": 2}, "variant_no_other": {"rare": 6, "epic": 2}},
    "per_extra_card": {"rare": 1, "epic": 0.5},
    "caps": {"rare": 40, "epic": 15},
    "levels": {"rare": {"medias": 20, "altas": 30}, "epic": {"medias": 7, "altas": 11}}
  }'::jsonb;
  w jsonb;
  j jsonb;
  j2 jsonb;
  v_txt text;
  v_cnt integer;
  v_cnt2 integer;
  v_i integer;
  v_run uuid;
  v_deck uuid;
  v_trade uuid;
  v_antes_runs integer;
  v_antes_cartas integer;
  v_n1 integer;
  v_n2 integer;
  v_clock_antes text;
  v_activas_antes integer;
  r text[] := '{}';
begin
  select id into v_set from public.card_sets where is_active order by id limit 1;
  if v_set is null then
    select id into v_set from public.card_sets order by id limit 1;
  end if;
  if v_set is null then
    raise exception 'Hace falta al menos una expansión en Pruebas.';
  end if;
  select allow_test_clock::text || '/' || test_clock_offset_minutes::text into v_clock_antes from public.game_settings where id = true;
  select count(*) into v_activas_antes from public.cards where is_active;

  begin
    -- ===== Datos conocidos (todo se deshace al final) =====
    insert into auth.users (id, email, raw_user_meta_data) values
      (v_a, 'forja-a-' || v_a || '@prueba.local', '{"full_name":"Prueba A"}'),
      (v_b, 'forja-b-' || v_b || '@prueba.local', '{"full_name":"Prueba B"}'),
      (v_c, 'forja-c-' || v_c || '@prueba.local', '{"full_name":"Prueba C"}');
    update public.card_sets set is_active = false where id <> v_set;
    update public.card_sets set is_active = true where id = v_set;
    insert into public.card_sets (id, name, slug, is_active) values (v_set_off, 'Oculta ' || v_s, 'forja-oculta-' || v_s, false);
    update public.cards set is_active = false;
    insert into public.cards (id, set_id, slug, name, rarity, power, sort_order, is_active) values
      (c1, v_set, 'fj-' || v_s || '-c1', 'FJ ' || v_s || ' C1', 'comun', 1, 99300, true),
      (c2, v_set, 'fj-' || v_s || '-c2', 'FJ ' || v_s || ' C2', 'comun', 1, 99301, true),
      (c3, v_set, 'fj-' || v_s || '-c3', 'FJ ' || v_s || ' C3', 'comun', 1, 99302, true),
      (r1, v_set, 'fj-' || v_s || '-r1', 'FJ ' || v_s || ' R1', 'rara', 1, 99303, true),
      (r2, v_set, 'fj-' || v_s || '-r2', 'FJ ' || v_s || ' R2', 'rara', 1, 99304, true),
      (e1, v_set, 'fj-' || v_s || '-e1', 'FJ ' || v_s || ' E1', 'epica', 1, 99305, true),
      (l1, v_set, 'fj-' || v_s || '-l1', 'FJ ' || v_s || ' L1', 'legendaria', 1, 99306, true),
      (c_hid, v_set, 'fj-' || v_s || '-chid', 'FJ ' || v_s || ' Común oculta', 'comun', 1, 99307, false),
      (r_hid, v_set, 'fj-' || v_s || '-rhid', 'FJ ' || v_s || ' Rara oculta', 'rara', 1, 99308, false),
      (r_set, v_set_off, 'fj-' || v_s || '-rset', 'FJ ' || v_s || ' Rara de expansión oculta', 'rara', 1, 99309, true);
    insert into public.cards (id, set_id, slug, name, rarity, power, sort_order, is_active, variant_of) values
      (v1, v_set, 'fj-' || v_s || '-v1', 'FJ ' || v_s || ' V1', 'rara', 1, 99310, true, c1),
      (v2, v_set, 'fj-' || v_s || '-v2', 'FJ ' || v_s || ' V2', 'rara', 1, 99311, true, c2),
      (v_hid, v_set, 'fj-' || v_s || '-vhid', 'FJ ' || v_s || ' V oculta', 'rara', 1, 99312, false, c3);
    update public.game_settings
    set allow_test_clock = true, test_clock_offset_minutes = 0,
        forge_min_cards = 3, forge_max_cards = 6, forge_keep_copies = 1, forge_odds = v_pesos_defecto;
    delete from public.forge_runs;
    update public.forge_consolation_values set coins = case rarity when 'comun' then 1 when 'rara' then 3 when 'epica' then 8 else 0 end;

    -- A: c1 x4, c2 x1, r1 x3, e1 x2, l1 x2, c_hid x3, v1 x2.
    perform public.increase_user_card(v_a, c1, 4);
    perform public.increase_user_card(v_a, c2, 1);
    perform public.increase_user_card(v_a, r1, 3);
    perform public.increase_user_card(v_a, e1, 2);
    perform public.increase_user_card(v_a, l1, 2);
    perform public.increase_user_card(v_a, c_hid, 3);
    perform public.increase_user_card(v_a, v1, 2);

    -- ===== 1. Las copias que sobran =====
    j := pg_temp.como(v_a, 'public.get_my_forge_cards()');
    r := r || ('get_my_forge_cards: solo cartas activas, no legendarias y con copias de sobra (c1, r1, e1 y v1)|4|' || jsonb_array_length(j));
    r := r || ('…con cuántas sobran de cada una (c1 3, e1 1, r1 2, v1 1, por nombre)|3 · 1 · 2 · 1|' ||
      (select string_agg(x ->> 'available', ' · ' order by x ->> 'name') from jsonb_array_elements(j) x));
    r := r || ('…no salen la legendaria, la oculta ni la carta de la que solo tiene 1|0|' ||
      (select count(*) from jsonb_array_elements(j) x where (x ->> 'card_id')::uuid in (l1, c_hid, c2)));
    r := r || ('…y trae si es variante (v1)|true|' || (select bool_or(x ->> 'variant_of' is not null)::text from jsonb_array_elements(j) x));

    -- Un mazo que usa 3 copias de c1: sobra 4 − 3 = 1 (la reserva es el máximo, no la suma).
    insert into public.decks (user_id, name) values (v_a, 'Mazo de prueba') returning id into v_deck;
    insert into public.deck_cards (deck_id, card_id, quantity) values (v_deck, c1, 3);
    j := pg_temp.como(v_a, 'public.get_my_forge_cards()');
    r := r || ('Con un mazo que usa 3 copias de c1 sobra solo 1|1|' ||
      (select x ->> 'available' from jsonb_array_elements(j) x where (x ->> 'card_id')::uuid = c1));
    insert into public.decks (user_id, name) values (v_a, 'Otro mazo') returning id into v_deck;
    insert into public.deck_cards (deck_id, card_id, quantity) values (v_deck, c1, 2);
    j := pg_temp.como(v_a, 'public.get_my_forge_cards()');
    r := r || ('Dos mazos (3 y 2 copias): reserva el máximo (3), no la suma (5): sigue sobrando 1|1|' ||
      (select x ->> 'available' from jsonb_array_elements(j) x where (x ->> 'card_id')::uuid = c1));
    r := r || ('Forjar una carta de un mazo por encima de lo que sobra falla|No puedes usar 2 copias de "FJ ' || v_s || ' C1": solo puedes usar hasta 1.|' ||
      pg_temp.err(v_a, 'public.forge_cards(' || pg_temp.cartas(c1::text, '2', r1::text, '1') || ')'));
    delete from public.decks where user_id = v_a;
    j := pg_temp.como(v_a, 'public.get_my_forge_cards()');
    r := r || ('Sin mazos vuelven a sobrar 3 de c1|3|' || (select x ->> 'available' from jsonb_array_elements(j) x where (x ->> 'card_id')::uuid = c1));

    -- Un intercambio PENDIENTE compromete copias (las ofrecidas y las pedidas); uno ya resuelto no.
    insert into public.trades (sender_id, receiver_id, status) values (v_a, v_b, 'pendiente') returning id into v_trade;
    insert into public.trade_items (trade_id, user_id, card_id, quantity) values (v_trade, v_a, c1, 2);
    j := pg_temp.como(v_a, 'public.get_my_forge_cards()');
    r := r || ('Con 2 copias de c1 en un intercambio pendiente sobra 1|1|' || (select x ->> 'available' from jsonb_array_elements(j) x where (x ->> 'card_id')::uuid = c1));
    r := r || ('Forjar más de lo que sobra por un intercambio pendiente falla|No puedes usar 2 copias de "FJ ' || v_s || ' C1": solo puedes usar hasta 1.|' ||
      pg_temp.err(v_a, 'public.forge_cards(' || pg_temp.cartas(c1::text, '2', r1::text, '1') || ')'));
    update public.trades set status = 'aceptado' where id = v_trade;
    j := pg_temp.como(v_a, 'public.get_my_forge_cards()');
    r := r || ('Un intercambio ya aceptado no compromete nada: vuelven a sobrar 3|3|' || (select x ->> 'available' from jsonb_array_elements(j) x where (x ->> 'card_id')::uuid = c1));
    delete from public.trades where id = v_trade;

    -- forge_keep_copies = 2: sobra una menos.
    update public.game_settings set forge_keep_copies = 2;
    j := pg_temp.como(v_a, 'public.get_my_forge_cards()');
    r := r || ('Con forge_keep_copies = 2 sobran 2 de c1 (y ninguna de e1: 2 − 2)|2 · 0|' ||
      (select x ->> 'available' from jsonb_array_elements(j) x where (x ->> 'card_id')::uuid = c1) || ' · ' ||
      (select count(*) from jsonb_array_elements(j) x where (x ->> 'card_id')::uuid = e1));
    update public.game_settings set forge_keep_copies = 1;

    -- ===== 2. Las probabilidades efectivas (pesos por defecto: 50 falla, 30 variante, 15 rara, 5 épica) =====
    w := public.forge_compute_weights(pg_temp.cartas_json(c3, 3));
    r := r || ('3 comunes SIN variante posible: falla 0.7143, variante 0, rara 0.2143, épica 0.0714|0.7143 · 0 · 0.2143 · 0.0714|' ||
      pg_temp.p(w, 'fail') || ' · ' || pg_temp.p(w, 'variant') || ' · ' || pg_temp.p(w, 'rare') || ' · ' || pg_temp.p(w, 'epic'));
    r := r || ('…y no hay variante posible (la variante de c3 está oculta)|false|' || (w ->> 'has_variant'));
    w := public.forge_compute_weights(pg_temp.cartas_json(c1, 3));
    r := r || ('3 copias de c1 CON variante posible (v1): falla 0.5, variante 0.3, rara 0.15, épica 0.05|0.5 · 0.3 · 0.15 · 0.05|' ||
      pg_temp.p(w, 'fail') || ' · ' || pg_temp.p(w, 'variant') || ' · ' || pg_temp.p(w, 'rare') || ' · ' || pg_temp.p(w, 'epic'));
    w := public.forge_compute_weights(pg_temp.cartas_json(r1, 3));
    r := r || ('3 cartas raras (+3 a rara y +1 a épica por copia): rara 24, épica 8: falla 0.6098, rara 0.2927, épica 0.0976|0.6098 · 0.2927 · 0.0976|' ||
      pg_temp.p(w, 'fail') || ' · ' || pg_temp.p(w, 'rare') || ' · ' || pg_temp.p(w, 'epic'));
    w := public.forge_compute_weights(pg_temp.cartas_json(c3, 6));
    r := r || ('6 comunes (3 por encima del mínimo: +1 a rara y +0.5 a épica cada una): rara 18, épica 6.5|0.6711 · 0.2416 · 0.0872|' ||
      pg_temp.p(w, 'fail') || ' · ' || pg_temp.p(w, 'rare') || ' · ' || pg_temp.p(w, 'epic'));
    w := public.forge_compute_weights(pg_temp.cartas_json(e1, 6));
    r := r || ('6 épicas: los topes frenan (rara 40 y épica 15, no 48 y 18.5): falla 0.4762, rara 0.381, épica 0.1429|0.4762 · 0.381 · 0.1429|' ||
      pg_temp.p(w, 'fail') || ' · ' || pg_temp.p(w, 'rare') || ' · ' || pg_temp.p(w, 'epic'));
    w := public.forge_compute_weights(pg_temp.cartas_json(v1, 3));
    r := r || ('3 copias de la variante v1 SIN otra variante posible: suman +6 a rara y +2 a épica por copia (rara 33, épica 11), y no hay variante: falla 0.5319, rara 0.3511, épica 0.117|0.5319 · 0 · 0.3511 · 0.117|' ||
      pg_temp.p(w, 'fail') || ' · ' || pg_temp.p(w, 'variant') || ' · ' || pg_temp.p(w, 'rare') || ' · ' || pg_temp.p(w, 'epic'));
    w := public.forge_compute_weights(jsonb_build_array(jsonb_build_object('card_id', v1, 'quantity', 1), jsonb_build_object('card_id', c1, 'quantity', 2)));
    r := r || ('1 copia de v1 + 2 de c1: la única variante posible es la propia v1, así que el bono SÍ suma (rara 21, épica 7): variante 0.2778, rara 0.1944, épica 0.0648, falla 0.463|0.463 · 0.2778 · 0.1944 · 0.0648|' ||
      pg_temp.p(w, 'fail') || ' · ' || pg_temp.p(w, 'variant') || ' · ' || pg_temp.p(w, 'rare') || ' · ' || pg_temp.p(w, 'epic'));
    w := public.forge_compute_weights(jsonb_build_array(jsonb_build_object('card_id', v1, 'quantity', 1), jsonb_build_object('card_id', c2, 'quantity', 2)));
    r := r || ('1 copia de v1 + 2 de c2: hay OTRA variante posible (v2), así que v1 NO suma el bono: falla 0.5, variante 0.3, rara 0.15, épica 0.05|0.5 · 0.3 · 0.15 · 0.05|' ||
      pg_temp.p(w, 'fail') || ' · ' || pg_temp.p(w, 'variant') || ' · ' || pg_temp.p(w, 'rare') || ' · ' || pg_temp.p(w, 'epic'));
    w := public.forge_compute_weights(jsonb_build_array(jsonb_build_object('card_id', c1, 'quantity', 5), jsonb_build_object('card_id', c2, 'quantity', 1)));
    r := r || ('5 de c1 y 1 de c2: las dos variantes pesan 5 y 1 (según las copias de su base)|5 · 1|' ||
      (select string_agg((x ->> 'weight'), ' · ' order by (x ->> 'card_id') = v1::text desc) from jsonb_array_elements(w -> 'candidates') x));
    -- Sin ningún resultado posible (no hay rara, épica ni variante visibles): falla segura.
    update public.cards set is_active = false where id in (r1, r2, e1, v1, v2);
    w := public.forge_compute_weights(pg_temp.cartas_json(c1, 3));
    r := r || ('Sin ninguna rara, épica ni variante visible: falla 1 y todo lo demás 0|1 · 0 · 0 · 0|' ||
      pg_temp.p(w, 'fail') || ' · ' || pg_temp.p(w, 'variant') || ' · ' || pg_temp.p(w, 'rare') || ' · ' || pg_temp.p(w, 'epic'));
    perform pg_temp.pesos(0, 30, 15, 5);
    w := public.forge_compute_weights(pg_temp.cartas_json(c1, 3));
    r := r || ('…aunque el peso de falla sea 0, sigue siendo falla segura|1|' || pg_temp.p(w, 'fail'));
    update public.cards set is_active = true where id in (r1, r2, e1, v1, v2);
    update public.game_settings set forge_odds = v_pesos_defecto;

    -- ===== 3. El medidor: solo niveles =====
    j := pg_temp.como(v_a, 'public.get_forge_preview(' || pg_temp.cartas(c1::text, '3') || ')');
    r := r || ('Medidor con 3 comunes (c1): rara y épica bajas, y hay una variante posible|bajas · bajas · true|' ||
      (j ->> 'rare_level') || ' · ' || (j ->> 'epic_level') || ' · ' || (j ->> 'has_variant'));
    r := r || ('…y el medidor NUNCA trae porcentajes ni pesos (solo estas llaves)|can_forge,epic_level,free_available,has_variant,max,min,rare_level,tokens,total|' ||
      (select string_agg(k, ',' order by k) from jsonb_object_keys(j) k));
    perform public.increase_user_card(v_a, r1, 2);
    j := pg_temp.como(v_a, 'public.get_forge_preview(' || pg_temp.cartas(r1::text, '3') || ')');
    r := r || ('Medidor con 3 raras (rara 24, épica 8): medias y medias|medias · medias|' || (j ->> 'rare_level') || ' · ' || (j ->> 'epic_level'));
    perform public.increase_user_card(v_a, e1, 4);
    j := pg_temp.como(v_a, 'public.get_forge_preview(' || pg_temp.cartas(e1::text, '5') || ')');
    r := r || ('Medidor con 5 épicas (rara 40 con el tope, épica 15 con el tope): altas y altas|altas · altas|' || (j ->> 'rare_level') || ' · ' || (j ->> 'epic_level'));
    r := r || ('…con el total y si puede forjar|5 · true|' || (j ->> 'total') || ' · ' || (j ->> 'can_forge'));
    j := pg_temp.como(v_a, 'public.get_forge_preview(' || pg_temp.cartas(c1::text, '2') || ')');
    r := r || ('Medidor con solo 2 cartas: no se puede forjar todavía|false|' || (j ->> 'can_forge'));
    r := r || ('El medidor no deja husmear cartas que no tienes (c3, que A no tiene)|No puedes usar 3 copias de "FJ ' || v_s || ' C3": solo puedes usar hasta 0.|' ||
      pg_temp.err(v_a, 'public.get_forge_preview(' || pg_temp.cartas(c3::text, '3') || ')'));
    j := pg_temp.como(v_a, 'public.get_forge_preview(''[]''::jsonb)');
    r := r || ('Medidor sin cartas: no se puede forjar y todo bajo|false · bajas · bajas|' || (j ->> 'can_forge') || ' · ' || (j ->> 'rare_level') || ' · ' || (j ->> 'epic_level'));
    r := r || ('…y hoy tiene la forja gratis y 0 fichas|true · 0|' || (j ->> 'free_available') || ' · ' || (j ->> 'tokens'));

    -- ===== 4. La simulación del admin =====
    select count(*) into v_antes_runs from public.forge_runs;
    select coalesce(sum(quantity), 0) into v_antes_cartas from public.user_cards;
    j := public.admin_forge_simulate(pg_temp.cartas_json(c1, 3), 5000);
    r := r || ('Simulación con variante posible (5000): la variante sale cerca del 30 %|sí|' ||
      case when (j #>> '{counts,variant}')::integer between 1300 and 1700 then 'sí' else 'no (' || (j #>> '{counts,variant}') || ')' end);
    r := r || ('…y las cuatro cuentas suman las 5000|5000|' || ((j #>> '{counts,fail}')::integer + (j #>> '{counts,variant}')::integer + (j #>> '{counts,rare}')::integer + (j #>> '{counts,epic}')::integer));
    j := public.admin_forge_simulate(pg_temp.cartas_json(c3, 3), 5000);
    r := r || ('Simulación SIN variante posible (5000): la variante nunca sale|0|' || (j #>> '{counts,variant}'));
    v_n1 := (j #>> '{counts,rare}')::integer;
    j2 := public.admin_forge_simulate(pg_temp.cartas_json(r1, 3), 5000);
    v_n2 := (j2 #>> '{counts,rare}')::integer;
    r := r || ('Con 3 raras sale rara más seguido que con 3 comunes (simulación de 5000 cada una)|sí|' || case when v_n2 > v_n1 then 'sí' else 'no (' || v_n2 || ' contra ' || v_n1 || ')' end);
    r := r || ('…y las frecuencias se parecen a las probabilidades (comunes cerca de 21 %, raras cerca de 29 %)|sí|' ||
      case when v_n1 between 900 and 1250 and v_n2 between 1300 and 1650 then 'sí' else 'no (' || v_n1 || ' y ' || v_n2 || ')' end);
    r := r || ('Simular con una legendaria falla|Las cartas legendarias no se pueden forjar.|' ||
      pg_temp.err_servicio('public.admin_forge_simulate(' || pg_temp.cartas(l1::text, '3') || ', 10)'));
    update public.cards set is_active = false where id in (r1, r2, e1, v1, v2);
    j := public.admin_forge_simulate(pg_temp.cartas_json(c1, 3), 1000);
    r := r || ('Simulación sin ningún resultado posible: siempre falla (1000 de 1000)|1000|' || (j #>> '{counts,fail}'));
    update public.cards set is_active = true where id in (r1, r2, e1, v1, v2);
    r := r || ('La simulación no tocó ningún dato (ni forjas ni cartas)|0 · 0|' ||
      ((select count(*) from public.forge_runs) - v_antes_runs) || ' · ' || ((select coalesce(sum(quantity), 0) from public.user_cards) - v_antes_cartas));

    -- ===== 5. La forja, con resultados forzados =====
    perform pg_temp.dia(1);
    -- Rara forzada: c1 x3 (pesos 0, 0, 1, 0).
    perform pg_temp.forzar('rare');
    j := pg_temp.como(v_a, 'public.forge_cards(' || pg_temp.cartas(c1::text, '3') || ')');
    r := r || ('Forja con la rara forzada: sale «rare»|rare|' || coalesce(j ->> 'outcome', j ->> '__error'));
    r := r || ('…una carta rara visible (r1 o r2)|sí|' || case when (j #>> '{card,card_id}')::uuid in (r1, r2) then 'sí' else 'no' end);
    r := r || ('…y se pierden las 3 cartas puestas (c1: 4 → 1) y llega la nueva|1|' || (select quantity from public.user_cards where user_id = v_a and card_id = c1));
    r := r || ('…el historial guarda el día, las cartas, el resultado y que fue la gratis|1 · rare · false|' ||
      (select count(*) || ' · ' || min(outcome) || ' · ' || min(used_extra::text) from public.forge_runs where user_id = v_a and game_day = public.game_day()));
    r := r || ('…y las cartas puestas van en el historial como JSON con su nombre y rareza|FJ ' || v_s || ' C1 · comun · 3|' ||
      (select (input_cards -> 0 ->> 'name') || ' · ' || (input_cards -> 0 ->> 'rarity') || ' · ' || (input_cards -> 0 ->> 'quantity') from public.forge_runs where user_id = v_a limit 1));
    -- Un resultado nunca es una variante, una carta oculta ni una de una expansión oculta: 60 forjas.
    perform pg_temp.forzar('rare');
    perform public.increase_user_card(v_b, c3, 1);
    for v_i in 2..61 loop
      perform pg_temp.dia(v_i);
      perform public.increase_user_card(v_b, c3, 3);
      perform pg_temp.como(v_b, 'public.forge_cards(' || pg_temp.cartas(c3::text, '3') || ')');
    end loop;
    select count(*), count(*) filter (where result_card_id in (r1, r2)) into v_cnt, v_cnt2
    from public.forge_runs where user_id = v_b and outcome = 'rare';
    r := r || ('60 forjas de «rara»: todas dan una rara visible (r1 o r2), nunca una variante, una oculta ni una de la expansión oculta|60 · 60|' || v_cnt || ' · ' || v_cnt2);
    r := r || ('…y salen las dos (el azar reparte)|2|' || (select count(distinct result_card_id) from public.forge_runs where user_id = v_b));
    -- Épica forzada.
    perform pg_temp.dia(70);
    perform pg_temp.forzar('epic');
    j := pg_temp.como(v_a, 'public.forge_cards(' || pg_temp.cartas(r1::text, '2', e1::text, '1') || ')');
    r := r || ('Forja con la épica forzada: sale «epic» y la carta es e1|epic · sí|' || coalesce(j ->> 'outcome', j ->> '__error') || ' · ' || case when (j #>> '{card,card_id}')::uuid = e1 then 'sí' else 'no' end);
    -- Variante forzada.
    perform pg_temp.dia(71);
    perform pg_temp.forzar('variant');
    perform public.increase_user_card(v_a, c1, 3);
    j := pg_temp.como(v_a, 'public.forge_cards(' || pg_temp.cartas(c1::text, '3') || ')');
    r := r || ('Forja con la variante forzada y c1 en la mezcla: sale «variant» y la carta es v1|variant · sí|' || coalesce(j ->> 'outcome', j ->> '__error') || ' · ' || case when (j #>> '{card,card_id}')::uuid = v1 then 'sí' else 'no' end);
    r := r || ('…y A suma una copia más de v1 (2 → 3)|3|' || (select quantity from public.user_cards where user_id = v_a and card_id = v1));
    -- La variante se reparte según las copias puestas de su base (5 de c1 contra 1 de c2): 200 forjas.
    perform public.increase_user_card(v_c, c1, 1);
    perform public.increase_user_card(v_c, c2, 1);
    for v_i in 100..299 loop
      perform pg_temp.dia(v_i);
      perform public.increase_user_card(v_c, c1, 5);
      perform public.increase_user_card(v_c, c2, 1);
      perform pg_temp.como(v_c, 'public.forge_cards(' || pg_temp.cartas(c1::text, '5', c2::text, '1') || ')');
    end loop;
    select count(*) filter (where result_card_id = v1), count(*) filter (where result_card_id = v2) into v_n1, v_n2
    from public.forge_runs where user_id = v_c;
    r := r || ('200 forjas de variante con 5 de c1 y 1 de c2: salen las dos y casi todas son v1|200|' || (v_n1 + v_n2));
    r := r || ('…v2 sale cerca de 1 de cada 6 (entre el 8 % y el 26 %)|sí|' || case when v_n2 between 16 and 52 then 'sí' else 'no (' || v_n2 || ' de ' || (v_n1 + v_n2) || ')' end);
    -- Falla forzada y consuelo: c3 x2 (1 + 1) + r1 x1 (3) = 5 monedas.
    perform pg_temp.dia(400);
    perform pg_temp.forzar('fail');
    perform public.increase_user_card(v_a, c3, 3);
    j := pg_temp.como(v_a, 'public.forge_cards(' || pg_temp.cartas(c3::text, '2', r1::text, '1') || ')');
    r := r || ('Forja que falla: sale «fail» y devuelve 5 monedas (2 comunes × 1 + 1 rara × 3)|fail · 5|' || coalesce(j ->> 'outcome', j ->> '__error') || ' · ' || (j ->> 'coins_returned'));
    r := r || ('…sin carta nueva|nulo|' || coalesce(j ->> 'card', 'nulo'));
    v_txt := (j ->> 'run_id');
    r := r || ('…el movimiento de monedas es de 5, con el motivo forge_consolation y la clave de la forja|5 · forge_consolation · forge:' || v_txt || '|' ||
      (select amount || ' · ' || reason || ' · ' || idem_key from public.coin_ledger where user_id = v_a and reason = 'forge_consolation'));
    r := r || ('…y el saldo de A sube 5|5|' || (select balance from public.user_wallets where user_id = v_a));
    r := r || ('…y el consuelo no cuenta para la temporada|false|' || (select counts_for_season::text from public.coin_reasons where reason = 'forge_consolation'));
    r := r || ('…las cartas puestas se perdieron (c3: 3 → 1)|1|' || (select quantity from public.user_cards where user_id = v_a and card_id = c3));
    r := r || ('…y el historial guarda el consuelo de 5|5|' || (select coins_returned from public.forge_runs where id = v_txt::uuid));
    -- Consuelo en 0 (legendaria 0, o todo en 0): no hay movimiento de monedas.
    update public.forge_consolation_values set coins = 0;
    perform pg_temp.dia(401);
    perform public.increase_user_card(v_a, c3, 3);
    j := pg_temp.como(v_a, 'public.forge_cards(' || pg_temp.cartas(c3::text, '3') || ')');
    r := r || ('Con el consuelo en 0 la forja fallida no mueve monedas|fail · 0 · 1|' || coalesce(j ->> 'outcome', j ->> '__error') || ' · ' || (j ->> 'coins_returned') || ' · ' ||
      (select count(*) from public.coin_ledger where user_id = v_a and reason = 'forge_consolation'));
    update public.forge_consolation_values set coins = case rarity when 'comun' then 1 when 'rara' then 3 when 'epica' then 8 else 0 end;
    -- Sin ningún resultado posible: sale falla aunque se pida rara.
    perform pg_temp.dia(402);
    perform pg_temp.forzar('rare');
    update public.cards set is_active = false where id in (r1, r2, e1, v1, v2);
    perform public.increase_user_card(v_a, c3, 3);
    j := pg_temp.como(v_a, 'public.forge_cards(' || pg_temp.cartas(c3::text, '3') || ')');
    r := r || ('Sin ninguna rara, épica ni variante visible la forja sale «fail» aunque el peso de rara sea el único|fail|' || coalesce(j ->> 'outcome', j ->> '__error'));
    update public.cards set is_active = true where id in (r1, r2, e1, v1, v2);
    update public.game_settings set forge_odds = v_pesos_defecto;

    -- ===== 6. Lo que no se puede =====
    perform pg_temp.dia(500);
    r := r || ('Menos de 3 cartas falla|Elige entre 3 y 6 cartas para forjar.|' || pg_temp.err(v_a, 'public.forge_cards(' || pg_temp.cartas(c1::text, '2') || ')'));
    perform public.increase_user_card(v_a, c1, 8);
    r := r || ('Más de 6 cartas falla|Elige entre 3 y 6 cartas para forjar.|' || pg_temp.err(v_a, 'public.forge_cards(' || pg_temp.cartas(c1::text, '7') || ')'));
    r := r || ('Una legendaria no se puede forjar|Las cartas legendarias no se pueden forjar.|' || pg_temp.err(v_a, 'public.forge_cards(' || pg_temp.cartas(l1::text, '1', c1::text, '2') || ')'));
    r := r || ('Una carta oculta no se puede forjar|La carta "FJ ' || v_s || ' Común oculta" no se puede forjar.|' || pg_temp.err(v_a, 'public.forge_cards(' || pg_temp.cartas(c_hid::text, '1', c1::text, '2') || ')'));
    r := r || ('Nunca se deja al jugador sin su última copia (c2: tiene 1)|No puedes usar 1 copia de "FJ ' || v_s || ' C2": solo puedes usar hasta 0.|' ||
      pg_temp.err(v_a, 'public.forge_cards(' || pg_temp.cartas(c2::text, '1', c1::text, '2') || ')'));
    r := r || ('Una carta que el jugador no tiene falla (hasta 0)|No puedes usar 3 copias de "FJ ' || v_s || ' C1": solo puedes usar hasta 0.|' || pg_temp.err(v_b, 'public.forge_cards(' || pg_temp.cartas(c1::text, '3') || ')'));
    r := r || ('Una carta que no existe falla|Una de las cartas no existe.|' || pg_temp.err(v_a, 'public.forge_cards(' || pg_temp.cartas(gen_random_uuid()::text, '3') || ')'));
    r := r || ('Un formato inválido falla|El formato de las cartas no es válido.|' || pg_temp.err(v_a, 'public.forge_cards(''"hola"''::jsonb)'));
    r := r || ('Una cantidad de 0 falla|Cada carta necesita una cantidad válida.|' || pg_temp.err(v_a, 'public.forge_cards(' || pg_temp.cartas(c1::text, '0', r1::text, '3') || ')'));
    r := r || ('Nada de eso consumió cartas ni gastó la forja de hoy|0|' || (select count(*) from public.forge_runs where user_id = v_a and game_day = public.game_day()));
    -- La misma carta repetida en la lista se suma (1 + 2 = 3 cartas).
    perform pg_temp.forzar('fail');
    j := pg_temp.como(v_a, 'public.forge_cards(''[{"card_id": "' || c1 || '", "quantity": 1}, {"card_id": "' || c1 || '", "quantity": 2}]''::jsonb)');
    r := r || ('La misma carta dos veces en la lista se suma (1 + 2 = 3) y se forja|fail|' || coalesce(j ->> 'outcome', j ->> '__error'));

    -- ===== 7. La forja diaria =====
    perform pg_temp.dia(600);
    perform pg_temp.forzar('fail');
    perform public.increase_user_card(v_a, c3, 6);
    j := pg_temp.como(v_a, 'public.forge_cards(' || pg_temp.cartas(c3::text, '3') || ')');
    r := r || ('La primera forja del día es gratis|fail · false|' || coalesce(j ->> 'outcome', j ->> '__error') || ' · ' || (j ->> 'used_extra'));
    select quantity into v_n1 from public.user_cards where user_id = v_a and card_id = c3;
    r := r || ('La segunda forja del mismo día sin ficha falla|sin_forja_disponible|' || pg_temp.err(v_a, 'public.forge_cards(' || pg_temp.cartas(c3::text, '3') || ')'));
    r := r || ('…y no consumió las cartas|' || v_n1 || '|' || (select quantity from public.user_cards where user_id = v_a and card_id = c3));
    j2 := pg_temp.como(v_a, 'public.get_forge_preview(' || pg_temp.cartas(c3::text, '3') || ')');
    r := r || ('El medidor dice que la gratis ya se usó y que no hay fichas|false · 0|' || (j2 ->> 'free_available') || ' · ' || (j2 ->> 'tokens'));
    perform public.grant_item(v_a, 'forge_token', 1, 'admin_adjust');
    j := pg_temp.como(v_a, 'public.forge_cards(' || pg_temp.cartas(c3::text, '3') || ')');
    r := r || ('Con una ficha la segunda forja del día funciona y queda marcada como extra|fail · true|' || coalesce(j ->> 'outcome', j ->> '__error') || ' · ' || (j ->> 'used_extra'));
    r := r || ('…la ficha se gastó y lo dice (quedan 0)|0 · 0|' || (j ->> 'extra_forges_left') || ' · ' ||
      coalesce((select quantity from public.user_items where user_id = v_a and item_key = 'forge_token'), 0));
    perform public.increase_user_card(v_a, c3, 3);
    r := r || ('La tercera forja del día sin ficha falla|sin_forja_disponible|' || pg_temp.err(v_a, 'public.forge_cards(' || pg_temp.cartas(c3::text, '3') || ')'));
    perform pg_temp.dia(601);
    j := pg_temp.como(v_a, 'public.forge_cards(' || pg_temp.cartas(c3::text, '3') || ')');
    r := r || ('Al día siguiente vuelve a haber una forja gratis|fail · false|' || coalesce(j ->> 'outcome', j ->> '__error') || ' · ' || (j ->> 'used_extra'));
    r := r || ('Hoy A tiene 2 forjas registradas del día 600 (1 gratis y 1 extra)|2 · 1|' ||
      (select count(*) || ' · ' || count(*) filter (where used_extra) from public.forge_runs where user_id = v_a and game_day = (public.game_day() - 1)));

    -- ===== 8. Estadísticas del admin =====
    j := public.admin_forge_stats(365);
    r := r || ('admin_forge_stats(365): el total de forjas coincide con el historial de esos días|' || (select count(*) from public.forge_runs where game_day >= public.game_day() - 364) || '|' || (j #>> '{outcomes,total}'));
    r := r || ('…el top de jugadores trae como máximo 10 y el primero es C, con sus forjas de esos días|1 · ' || (select count(*) from public.forge_runs where user_id = v_c and game_day >= public.game_day() - 364) || '|' ||
      (select (jsonb_array_length(j -> 'top_players') between 1 and 10)::int::text) || ' · ' || (j #>> '{top_players,0,forges}'));
    r := r || ('…y trae las forjas por día|sí|' || case when jsonb_array_length(j -> 'days') > 0 then 'sí' else 'no' end);

    -- ===== 9. Permisos, restricciones y llaves =====
    r := r || ('Un jugador no lee forge_runs directo|permission denied for table forge_runs|' || pg_temp.err_sentencia(v_a, 'select * from public.forge_runs'));
    r := r || ('Un jugador no lee los valores de consuelo directo|permission denied for table forge_consolation_values|' || pg_temp.err_sentencia(v_a, 'select * from public.forge_consolation_values'));
    r := r || ('Un jugador no puede llamar a las funciones internas|permission denied for function forge_compute_weights|' || pg_temp.err(v_a, 'public.forge_compute_weights(''[]''::jsonb)'));
    r := r || ('…ni a las del admin|permission denied for function admin_forge_stats|' || pg_temp.err(v_a, 'public.admin_forge_stats(7)'));
    r := r || ('anon no ejecuta ninguna de las 9 funciones nuevas|0|' || (select count(*) from unnest(array[
      'public.forge_odds_is_valid(jsonb)', 'public.forge_spare_copies(uuid, uuid)', 'public.forge_validate_inputs(uuid, jsonb, boolean, boolean)',
      'public.forge_compute_weights(jsonb)', 'public.forge_cards(jsonb)', 'public.get_forge_preview(jsonb)', 'public.get_my_forge_cards()',
      'public.admin_forge_simulate(jsonb, integer)', 'public.admin_forge_stats(integer)']) f where has_function_privilege('anon', f, 'execute')));
    r := r || ('authenticated ejecuta solo las 3 del jugador|3|' || (select count(*) from unnest(array[
      'public.forge_odds_is_valid(jsonb)', 'public.forge_spare_copies(uuid, uuid)', 'public.forge_validate_inputs(uuid, jsonb, boolean, boolean)',
      'public.forge_compute_weights(jsonb)', 'public.forge_cards(jsonb)', 'public.get_forge_preview(jsonb)', 'public.get_my_forge_cards()',
      'public.admin_forge_simulate(jsonb, integer)', 'public.admin_forge_stats(integer)']) f where has_function_privilege('authenticated', f, 'execute')));
    r := r || ('service_role ejecuta las 9|9|' || (select count(*) from unnest(array[
      'public.forge_odds_is_valid(jsonb)', 'public.forge_spare_copies(uuid, uuid)', 'public.forge_validate_inputs(uuid, jsonb, boolean, boolean)',
      'public.forge_compute_weights(jsonb)', 'public.forge_cards(jsonb)', 'public.get_forge_preview(jsonb)', 'public.get_my_forge_cards()',
      'public.admin_forge_simulate(jsonb, integer)', 'public.admin_forge_stats(integer)']) f where has_function_privilege('service_role', f, 'execute')));
    r := r || ('PUBLIC no tiene EXECUTE en ninguna|0|' || (select count(*) from pg_proc p cross join lateral aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
      where p.pronamespace = 'public'::regnamespace
        and p.proname in ('forge_odds_is_valid', 'forge_spare_copies', 'forge_validate_inputs', 'forge_compute_weights', 'forge_cards',
                          'get_forge_preview', 'get_my_forge_cards', 'admin_forge_simulate', 'admin_forge_stats')
        and a.grantee = 0 and a.privilege_type = 'EXECUTE'));
    r := r || ('Las 8 funciones con datos son SECURITY DEFINER|8|' || (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and prosecdef
      and proname in ('forge_spare_copies', 'forge_validate_inputs', 'forge_compute_weights', 'forge_cards', 'get_forge_preview',
                      'get_my_forge_cards', 'admin_forge_simulate', 'admin_forge_stats')));
    r := r || ('RLS activado en las 2 tablas, sin acceso para anon ni authenticated|2 · 0|' ||
      (select count(*) from pg_class where relrowsecurity and oid in ('public.forge_runs'::regclass, 'public.forge_consolation_values'::regclass)) || ' · ' ||
      (select count(*) from unnest(array['forge_runs', 'forge_consolation_values']) t
       where has_table_privilege('anon', 'public.' || t, 'select') or has_table_privilege('authenticated', 'public.' || t, 'select')));
    r := r || ('forge_runs.user_id es ON DELETE CASCADE y result_card_id es SET NULL|c · n|' ||
      (select string_agg(confdeltype::text, ' · ' order by a.attname desc)
       from pg_constraint c join pg_attribute a on a.attrelid = c.conrelid and a.attnum = any (c.conkey)
       where c.conrelid = 'public.forge_runs'::regclass and c.contype = 'f'));
    r := r || ('forge_runs no tiene ninguna llave a cartas por las cartas puestas (solo result_card_id)|1|' ||
      (select count(*) from pg_constraint where conrelid = 'public.forge_runs'::regclass and contype = 'f' and confrelid = 'public.cards'::regclass));
    -- Una carta que salió en una forja se puede borrar: el historial queda con result_card_id nulo.
    insert into public.cards (id, set_id, slug, name, rarity, power, sort_order, is_active) values
      (gen_random_uuid(), v_set, 'fj-' || v_s || '-borrar', 'FJ ' || v_s || ' Para borrar', 'rara', 1, 99320, true) returning id into v_run;
    insert into public.forge_runs (user_id, game_day, input_cards, outcome, result_card_id, coins_returned, used_extra)
    values (v_b, public.game_day(), '[]'::jsonb, 'rare', v_run, 0, false);
    delete from public.cards where id = v_run;
    r := r || ('Borrar una carta que salió en una forja se puede y deja el historial con la carta en nulo|1|' ||
      (select count(*) from public.forge_runs where user_id = v_b and outcome = 'rare' and result_card_id is null));
    -- Borrar una cuenta con historial de forja se puede (se borra su historial).
    select count(*) into v_cnt from public.forge_runs where user_id = v_b;
    delete from auth.users where id = v_b;
    r := r || ('Borrar una cuenta con historial de forja se puede y se lleva su historial|sí · 0|' || case when v_cnt > 0 then 'sí' else 'no' end || ' · ' || (select count(*) from public.forge_runs where user_id = v_b));
    -- Restricciones de game_settings.
    begin update public.game_settings set forge_min_cards = 7; v_txt := 'aceptó'; exception when check_violation then v_txt := 'rechazado'; end;
    r := r || ('Un mínimo mayor que el máximo se rechaza|rechazado|' || v_txt);
    begin update public.game_settings set forge_keep_copies = 11; v_txt := 'aceptó'; exception when check_violation then v_txt := 'rechazado'; end;
    r := r || ('forge_keep_copies de más de 10 se rechaza|rechazado|' || v_txt);
    begin update public.game_settings set forge_odds = jsonb_set(forge_odds, '{caps,rare}', '"mucho"'); v_txt := 'aceptó'; exception when check_violation then v_txt := 'rechazado'; end;
    r := r || ('Unos pesos con un valor que no es número se rechazan|rechazado|' || v_txt);
    begin update public.game_settings set forge_odds = jsonb_set(forge_odds, '{levels,epic,medias}', '50'); v_txt := 'aceptó'; exception when check_violation then v_txt := 'rechazado'; end;
    r := r || ('Un umbral «medias» mayor que «altas» se rechaza|rechazado|' || v_txt);
    begin update public.forge_consolation_values set coins = -1 where rarity = 'comun'; v_txt := 'aceptó'; exception when check_violation then v_txt := 'rechazado'; end;
    r := r || ('Un consuelo negativo se rechaza|rechazado|' || v_txt);
    begin insert into public.forge_consolation_values (rarity, coins) values ('mitica', 1); v_txt := 'aceptó'; exception when check_violation then v_txt := 'rechazado'; end;
    r := r || ('Una rareza que no existe en la tabla de consuelo se rechaza|rechazado|' || v_txt);
    r := r || ('Valores de consuelo de ejemplo: común 1, rara 3, épica 8, legendaria 0|1 · 3 · 8 · 0|' ||
      (select string_agg(coins::text, ' · ' order by case rarity when 'comun' then 1 when 'rara' then 2 when 'epica' then 3 else 4 end) from public.forge_consolation_values));

    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;
      end if;
  end;

  -- No quedó nada.
  r := r || ('Sin datos: cuentas de prueba que quedaron|0|' || (select count(*) from auth.users where email like 'forja-%@prueba.local'));
  r := r || ('Sin datos: cartas de prueba que quedaron|0|' || (select count(*) from public.cards where slug like 'fj-' || v_s || '%'));
  r := r || ('Sin datos: expansión oculta de prueba que quedó|0|' || (select count(*) from public.card_sets where slug = 'forja-oculta-' || v_s));
  r := r || ('Sin datos: forjas, cartas y monedas de las cuentas de prueba|0|' ||
    ((select count(*) from public.forge_runs where user_id in (v_a, v_b, v_c)) +
     (select count(*) from public.user_cards where user_id in (v_a, v_b, v_c)) +
     (select count(*) from public.coin_ledger where user_id in (v_a, v_b, v_c)) +
     (select count(*) from public.user_items where user_id in (v_a, v_b, v_c))));
  r := r || ('El reloj de pruebas quedó como estaba|' || v_clock_antes || '|' || (select allow_test_clock::text || '/' || test_clock_offset_minutes::text from public.game_settings where id = true));
  r := r || ('Las cartas activas siguen siendo las mismas|' || v_activas_antes || '|' || (select count(*) from public.cards where is_active));
  r := r || ('Los ajustes de la forja quedaron como estaban (3, 6, 1)|(3,6,1)|' || (select (forge_min_cards, forge_max_cards, forge_keep_copies)::text from public.game_settings where id = true));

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

select * from pg_temp.prueba_forja();
