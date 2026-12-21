-- ============================================================================
-- PRUEBA: objetos de forja (migraciones 20261110000000_forge_items y
-- 20261111000000_forge_legendary_current_cycle).
-- Para el SQL Editor de PRUEBAS. NO DEJA DATOS: todo corre dentro de un bloque que siempre se
-- deshace (rollback interno provocado a propósito). Crea dos cuentas de mentira, tres expansiones,
-- unas 20 cartas y siete objetos de mentira dentro de ese bloque y apaga las demás cartas y
-- expansiones. No mueve el reloj de pruebas.
--
--   1. El catálogo de objetos: crear, validar, inactivar, máximo por jugador.
--   2. Sin objeto: con los pesos por defecto, 3 comunes fallan cerca de 40 %.
--   3. Forja segura: nunca falla; la común sale de la expansión dominante (al azar en empate).
--   4. Boosts: suben solo su resultado, sale del fallo y nunca baja del piso.
--   5. Boost de variante sin variante posible: no se puede usar ni se consume.
--   6. Boost de legendaria: nunca la del ciclo EN CURSO de la tienda, ni secretas, ni de otra expansión;
--      un ciclo futuro, terminado, apagado o sin carta no la reserva.
--   7. Un objeto por forja, se gasta aunque falle; estadísticas.
--   8. Permisos y restricciones.
--
-- La simultaneidad la cubre supabase/pruebas/prueba_concurrencia_forja.mjs.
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

create or replace function pg_temp.probs(p_w jsonb)
returns text
language sql
as $$
  select pg_temp.p(p_w, 'fail') || ' · ' || pg_temp.p(p_w, 'variant') || ' · ' || pg_temp.p(p_w, 'rare') || ' · ' ||
         pg_temp.p(p_w, 'epic') || ' · ' || pg_temp.p(p_w, 'common') || ' · ' || pg_temp.p(p_w, 'legendary');
$$;

-- «[{card_id, quantity}...]» como jsonb.
create or replace function pg_temp.mezcla(variadic p_pares text[])
returns jsonb
language sql
as $$
  select coalesce(jsonb_agg(jsonb_build_object('card_id', p_pares[i], 'quantity', p_pares[i + 1]::integer)), '[]'::jsonb)
  from generate_series(1, array_length(p_pares, 1), 2) i;
$$;

-- Forja como el jugador, con objeto opcional.
create or replace function pg_temp.forjar(p_uid uuid, p_cartas jsonb, p_objeto uuid default null)
returns jsonb
language sql
as $$
  select pg_temp.como(p_uid, 'public.forge_cards(''' || p_cartas::text || '''::jsonb, ' ||
    coalesce('''' || p_objeto::text || '''::uuid', 'null') || ')');
$$;

-- Cuántas unidades de un objeto tiene un jugador.
create or replace function pg_temp.tiene(p_uid uuid, p_objeto uuid)
returns integer
language sql
as $$
  select coalesce((select quantity from public.user_items where user_id = p_uid and item_key = 'forge_item:' || p_objeto), 0);
$$;

create or replace function pg_temp.objeto(
  p_nombre text, p_modo text, p_blanco text default null, p_multi numeric default null,
  p_puntos numeric default null, p_max integer default null
)
returns uuid
language sql
as $$
  select (public.admin_save_forge_item(null, p_nombre, null, p_modo, p_blanco, p_multi, p_puntos, p_max, true) ->> 'id')::uuid;
$$;

-- ¿La forja puede dar ahora esa legendaria?
create or replace function pg_temp.sale(p_set uuid, p_card uuid)
returns text
language sql
as $$
  select case when p_card in (select * from public.forge_pool_cards('legendary', p_set)) then 'sale' else 'reservada' end;
$$;

create or replace function pg_temp.prueba_objetos()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $$
declare
  v_a uuid := gen_random_uuid();
  v_b uuid := gen_random_uuid();
  v_s text := substr(md5(random()::text), 1, 6);
  sa uuid := gen_random_uuid();   -- expansión A: comunes, rara, épica y legendarias
  sb uuid := gen_random_uuid();   -- expansión B: comunes, rara y legendaria
  sc uuid := gen_random_uuid();   -- expansión C: solo raras
  ca1 uuid := gen_random_uuid();  -- común A, con la variante va1
  ca2 uuid := gen_random_uuid();  -- común A, sin variante
  ra uuid := gen_random_uuid();
  ea uuid := gen_random_uuid();
  la uuid := gen_random_uuid();   -- legendaria A que sí puede salir
  ca_hid uuid := gen_random_uuid();   -- común oculta
  ca_sec uuid := gen_random_uuid();   -- común secreta
  ca_med uuid := gen_random_uuid();   -- común de medalla
  va1 uuid := gen_random_uuid();      -- variante de ca1
  l_sec uuid := gen_random_uuid();    -- legendaria secreta
  l_med uuid := gen_random_uuid();    -- legendaria de medalla
  l_hid uuid := gen_random_uuid();    -- legendaria oculta
  l_shop uuid := gen_random_uuid();   -- legendaria del ciclo en curso de la tienda
  cb1 uuid := gen_random_uuid();
  cb2 uuid := gen_random_uuid();
  rb uuid := gen_random_uuid();
  lb uuid := gen_random_uuid();
  rc1 uuid := gen_random_uuid();
  rc2 uuid := gen_random_uuid();
  o_125 uuid; o_15 uuid;
  o_safe uuid; o_rare uuid; o_epic uuid; o_var uuid; o_leg uuid; o_leg100 uuid; o_max uuid;
  i_shop uuid;
  v_ciclo integer;
  v_tienda text;
  v_pesos constant jsonb := '{
    "weights": {"fail": 13, "variant": 30, "rare": 15, "epic": 5},
    "per_copy": {"rare_card": {"rare": 3, "epic": 1}, "epic_card": {"rare": 5, "epic": 2}, "variant_no_other": {"rare": 6, "epic": 2}},
    "per_extra_card": {"rare": 1, "epic": 0.5},
    "caps": {"rare": 40, "epic": 15},
    "levels": {"rare": {"medias": 20, "altas": 30}, "epic": {"medias": 7, "altas": 11}}
  }'::jsonb;
  tres_a jsonb;      -- 3 comunes sin variante (ca2 x3)
  con_rara jsonb;    -- 2 comunes + 1 rara
  con_var jsonb;     -- 3 comunes con variante posible (ca1 x3)
  dominante jsonb;   -- 2 de A + 1 de B
  empate jsonb;      -- 2 de A + 2 de B
  hacia_a jsonb;     -- 2 de C + 1 de A (C no tiene comunes)
  solo_c jsonb;      -- 3 de C
  w jsonb;
  j jsonb;
  j2 jsonb;
  v_txt text;
  v_cnt integer;
  v_cnt2 integer;
  v_i integer;
  v_antes integer;
  v_copias integer;
  v_default text;
  r text[] := '{}';
begin
  select forge_odds::text || forge_fail_floor::text || forge_min_cards::text || forge_max_cards::text into v_default
  from public.game_settings where id = true;
  select coalesce(md5(string_agg(id::text || ref_id::text || active::text || coalesce(starts_at::text, '') || coalesce(ends_at::text, ''), ',' order by id)), 'ninguno')
    into v_tienda from public.shop_items where kind = 'legendary';

  begin
    -- ===== Datos conocidos (todo se deshace al final) =====
    insert into auth.users (id, email, raw_user_meta_data) values
      (v_a, 'juandapo+obj-a-' || v_a || '@gmail.com', '{"full_name":"Prueba A"}'),
      (v_b, 'juandapo+obj-b-' || v_b || '@gmail.com', '{"full_name":"Prueba B"}');
    update public.card_sets set is_active = false;
    insert into public.card_sets (id, name, slug, is_active) values
      (sa, 'OBJ A ' || v_s, 'obj-a-' || v_s, true),
      (sb, 'OBJ B ' || v_s, 'obj-b-' || v_s, true),
      (sc, 'OBJ C ' || v_s, 'obj-c-' || v_s, true);
    update public.cards set is_active = false;
    insert into public.cards (id, set_id, slug, name, rarity, power, sort_order, is_active)
    select x.id, x.set_id, 'obj-' || v_s || '-' || x.k, 'OBJ ' || v_s || ' ' || x.k, x.rarity::public.card_rarity, 1, 99400 + x.o, x.activa
    from (values
      (ca1, sa, 'ca1', 'comun', 1, true), (ca2, sa, 'ca2', 'comun', 2, true), (ra, sa, 'ra', 'rara', 3, true),
      (ea, sa, 'ea', 'epica', 4, true), (la, sa, 'la', 'legendaria', 5, true), (ca_hid, sa, 'cahid', 'comun', 6, false),
      (ca_sec, sa, 'casec', 'comun', 7, true), (ca_med, sa, 'camed', 'comun', 8, true), (l_sec, sa, 'lsec', 'legendaria', 9, true),
      (l_med, sa, 'lmed', 'legendaria', 10, true), (l_hid, sa, 'lhid', 'legendaria', 11, false),
      (l_shop, sa, 'lshop', 'legendaria', 12, true), (cb1, sb, 'cb1', 'comun', 13, true), (cb2, sb, 'cb2', 'comun', 14, true),
      (rb, sb, 'rb', 'rara', 15, true), (lb, sb, 'lb', 'legendaria', 16, true), (rc1, sc, 'rc1', 'rara', 17, true),
      (rc2, sc, 'rc2', 'rara', 18, true)
    ) as x(id, set_id, k, rarity, o, activa);
    update public.cards set is_secret = true where id in (ca_sec, l_sec);
    update public.cards set is_medal_reward = true where id in (ca_med, l_med);
    insert into public.cards (id, set_id, slug, name, rarity, power, sort_order, is_active, variant_of) values
      (va1, sa, 'obj-' || v_s || '-va1', 'OBJ ' || v_s || ' va1', 'rara', 1, 99430, true, ca1);
    -- La legendaria del ciclo EN CURSO, puesta como lo hace el admin. Los artículos de legendaria que ya haya se
    -- corren un siglo hacia atrás (solo aquí dentro) para que no choquen con el ciclo de la prueba.
    update public.shop_items set starts_at = starts_at - interval '100 years', ends_at = ends_at - interval '100 years'
    where kind = 'legendary';
    v_ciclo := public.legendary_cycle_index(public.game_day()) + 1;
    i_shop := (public.admin_set_legendary_cycle(v_ciclo, l_shop, 1000, null) ->> 'item_id')::uuid;
    update public.game_settings
    set forge_min_cards = 3, forge_max_cards = 6, forge_keep_copies = 1, forge_odds = v_pesos, forge_fail_floor = 10;
    delete from public.forge_runs;
    update public.forge_consolation_values set coins = case rarity when 'comun' then 1 when 'rara' then 3 when 'epica' then 8 else 0 end;

    foreach v_txt in array array[ca1::text, ca2::text, ra::text, cb1::text, cb2::text, rb::text, rc1::text, rc2::text] loop
      perform public.increase_user_card(v_a, v_txt::uuid, 900);
      perform public.increase_user_card(v_b, v_txt::uuid, 900);
    end loop;

    tres_a := pg_temp.mezcla(ca2::text, '3');
    con_rara := pg_temp.mezcla(ca2::text, '2', rb::text, '1');
    con_var := pg_temp.mezcla(ca1::text, '3');
    dominante := pg_temp.mezcla(ca2::text, '2', cb1::text, '1');
    empate := pg_temp.mezcla(ca2::text, '2', cb1::text, '2');
    hacia_a := pg_temp.mezcla(rc1::text, '2', ca2::text, '1');
    solo_c := pg_temp.mezcla(rc1::text, '2', rc2::text, '1');

    -- ===== 1. El catálogo =====
    o_safe := pg_temp.objeto('Seguro ' || v_s, 'safe');
    o_rare := pg_temp.objeto('Rara x2 ' || v_s, 'boost', 'rare', 2);
    o_epic := pg_temp.objeto('Épica x2 ' || v_s, 'boost', 'epic', 2);
    o_var := pg_temp.objeto('Variante x2 ' || v_s, 'boost', 'variant', 2);
    o_leg := pg_temp.objeto('Legendaria 2 ' || v_s, 'boost', 'legendary', null, 2);
    o_leg100 := pg_temp.objeto('Legendaria 100 ' || v_s, 'boost', 'legendary', null, 100);
    o_max := pg_temp.objeto('Con máximo ' || v_s, 'safe', null, null, null, 2);
    r := r || ('Cada objeto queda en el catálogo general como forge_item:<id>, activo y con su nombre|Seguro ' || v_s || ' · true|' ||
      (select label || ' · ' || is_active::text from public.item_catalog where item_key = 'forge_item:' || o_safe));
    r := r || ('admin_list_forge_items trae los 7 de la prueba|7|' ||
      (select count(*) from jsonb_array_elements(public.admin_list_forge_items()) x where x ->> 'name' like '%' || v_s));
    r := r || ('Un nombre vacío se rechaza|El nombre es obligatorio y puede tener hasta 60 letras.|' ||
      pg_temp.err_servicio('pg_temp.objeto(''  '', ''safe'')'));
    r := r || ('Un multiplicador de 1 se rechaza|El multiplicador tiene que ser mayor que 1 (hasta 100).|' ||
      pg_temp.err_servicio('pg_temp.objeto(''x'', ''boost'', ''rare'', 1)'));
    r := r || ('Legendaria con 0 puntos se rechaza|Los puntos de probabilidad de la legendaria van de más de 0 a 100.|' ||
      pg_temp.err_servicio('pg_temp.objeto(''x'', ''boost'', ''legendary'', null, 0)'));
    r := r || ('Cambiar el tipo de un objeto se rechaza|El tipo de un objeto no se puede cambiar: crea uno nuevo.|' ||
      pg_temp.err_servicio('public.admin_save_forge_item(''' || o_safe || '''::uuid, ''x'', null, ''boost'', ''rare'', 2, null, null, true)'));
    r := r || ('El admin regala 3 de un objeto con máximo 2: solo entran 2|2 · 2|' ||
      public.admin_grant_item(v_a, 'forge_item:' || o_max, 3, 'prueba') || ' · ' || pg_temp.tiene(v_a, o_max));
    r := r || ('…y con el inventario lleno no entra ninguno más|limite_alcanzado|' ||
      pg_temp.err_servicio('public.admin_grant_item(''' || v_a || '''::uuid, ''forge_item:' || o_max || ''', 1, ''prueba'')'));
    update public.item_catalog set is_active = false where item_key = 'forge_item:' || o_max;
    r := r || ('El admin no puede regalar un objeto inactivo|objeto_inactivo|' ||
      pg_temp.err_servicio('public.admin_grant_item(''' || v_a || '''::uuid, ''forge_item:' || o_max || ''', 1, ''prueba'')'));
    update public.item_catalog set is_active = true where item_key = 'forge_item:' || o_max;
    r := r || ('El regalo del admin llega al inventario y get_my_forge_items lo lista con su cantidad|2 · safe|' ||
      (select (x ->> 'quantity') || ' · ' || (x ->> 'mode') from jsonb_array_elements(pg_temp.como(v_a, 'public.get_my_forge_items()')) x where (x ->> 'id')::uuid = o_max));
    perform public.consume_item(v_a, 'forge_item:' || o_max, 2, 'admin_adjust');
    r := r || ('…y con 0 unidades ya no sale en la lista|0|' || jsonb_array_length(pg_temp.como(v_a, 'public.get_my_forge_items()')));
    foreach v_txt in array array[o_safe::text, o_rare::text, o_epic::text, o_var::text, o_leg::text, o_leg100::text] loop
      perform public.grant_item(v_a, 'forge_item:' || v_txt, 500, 'admin_adjust');
    end loop;

    -- ===== 2. Sin objeto (fail · variante · rara · épica · común · legendaria) =====
    r := r || ('3 comunes sin variante: falla cerca de 39 %|0.3939 · 0 · 0.4545 · 0.1515 · 0 · 0|' || pg_temp.probs(public.forge_mix(tres_a, null)));
    r := r || ('2 comunes y 1 rara|0.3514 · 0 · 0.4865 · 0.1622 · 0 · 0|' || pg_temp.probs(public.forge_mix(con_rara, null)));
    r := r || ('3 comunes con variante posible|0.2063 · 0.4762 · 0.2381 · 0.0794 · 0 · 0|' || pg_temp.probs(public.forge_mix(con_var, null)));
    j := public.admin_forge_simulate(tres_a, 10000);
    r := r || ('Simulación sin objeto (10000): el fallo sale cerca del 40 %|sí|' ||
      case when (j #>> '{counts,fail}')::integer between 3700 and 4200 then 'sí' else 'no (' || (j #>> '{counts,fail}') || ')' end);

    -- ===== 3. Forja segura =====
    r := r || ('Segura: el peso de fallar pasa a «común»; rara y épica quedan igual|0 · 0 · 0.4545 · 0.1515 · 0.3939 · 0|' || pg_temp.probs(public.forge_mix(tres_a, o_safe)));
    j := public.admin_forge_simulate(dominante, 10000, o_safe);
    r := r || ('Simulación con segura (10000): nunca falla|0|' || (j #>> '{counts,fail}'));
    r := r || ('…y la común sale en lugar del fallo (cerca de 39 %)|sí|' ||
      case when (j #>> '{counts,common}')::integer between 3700 and 4200 then 'sí' else 'no (' || (j #>> '{counts,common}') || ')' end);
    r := r || ('…de la expansión con más cartas puestas|["OBJ A ' || v_s || '"]|' || (j -> 'common_sets')::text);
    r := r || ('Con empate, las dos expansiones|["OBJ A ' || v_s || '", "OBJ B ' || v_s || '"]|' ||
      (public.admin_forge_simulate(empate, 1, o_safe) -> 'common_sets')::text);
    j := pg_temp.como(v_a, 'public.get_forge_preview(''' || tres_a::text || '''::jsonb, ''' || o_safe || '''::uuid)');
    r := r || ('El medidor con segura marca «garantizada» y el objeto usable|true · true|' || (j ->> 'guaranteed') || ' · ' || (j #>> '{item,usable}'));
    -- Forjas de verdad con el fallo como único resultado: con la segura sale siempre común.
    perform pg_temp.forzar('fail');
    select pg_temp.tiene(v_a, o_safe) into v_antes;
    for v_i in 1..40 loop
      perform pg_temp.forjar(v_a, dominante, o_safe);
    end loop;
    select count(*) filter (where outcome = 'common'), count(*) filter (where result_card_id in (ca1, ca2))
      into v_cnt, v_cnt2 from public.forge_runs where user_id = v_a;
    r := r || ('40 forjas seguras: todas «common», de las comunes visibles de A (nunca oculta, secreta, de medalla ni variante)|40 · 40|' || v_cnt || ' · ' || v_cnt2);
    r := r || ('…gastan 40 objetos, uno por forja|40|' || (v_antes - pg_temp.tiene(v_a, o_safe)));
    r := r || ('…guardan el objeto y su nombre en el historial|40 · Seguro ' || v_s || '|' ||
      (select count(*) || ' · ' || min(item_label) from public.forge_runs where user_id = v_a and item_id = o_safe));
    delete from public.forge_runs;
    for v_i in 1..60 loop
      perform pg_temp.forjar(v_a, empate, o_safe);
    end loop;
    r := r || ('60 forjas seguras con empate: salen comunes de A y de B|2|' ||
      (select count(distinct c.set_id) from public.forge_runs f join public.cards c on c.id = f.result_card_id where f.user_id = v_a));
    delete from public.forge_runs;
    for v_i in 1..15 loop
      perform pg_temp.forjar(v_a, hacia_a, o_safe);
    end loop;
    r := r || ('Si la dominante no tiene comunes (C), la común sale de la siguiente (A)|15|' ||
      (select count(*) from public.forge_runs f join public.cards c on c.id = f.result_card_id where f.user_id = v_a and c.set_id = sa and c.rarity = 'comun'));
    select pg_temp.tiene(v_a, o_safe) into v_antes;
    select quantity into v_copias from public.user_cards where user_id = v_a and card_id = rc1;
    r := r || ('Sin ninguna común que dar, la segura no se puede usar|objeto_no_usable:sin_comun|' || coalesce(pg_temp.forjar(v_a, solo_c, o_safe) ->> '__error', 'sin error'));
    r := r || ('…y no consume el objeto ni las cartas|' || v_antes || ' · ' || v_copias || '|' ||
      pg_temp.tiene(v_a, o_safe) || ' · ' || (select quantity from public.user_cards where user_id = v_a and card_id = rc1));
    update public.game_settings set forge_odds = v_pesos;
    perform pg_temp.pesos(0, 30, 15, 5);
    r := r || ('Con el peso de fallar en 0 la segura no hace nada: no se puede usar|objeto_no_usable:sin_fallo|' || coalesce(pg_temp.forjar(v_a, tres_a, o_safe) ->> '__error', 'sin error'));
    update public.game_settings set forge_odds = v_pesos;

    -- ===== 4. Boosts =====
    w := public.forge_mix(tres_a, o_epic);
    r := r || ('Épica x2: dobla la épica, sale del fallo y la rara no cambia|0.2424 · 0 · 0.4545 · 0.303 · 0 · 0 · false|' || pg_temp.probs(w) || ' · ' || (w #>> '{item,maxed}'));
    w := public.forge_mix(tres_a, o_rare);
    r := r || ('Rara x2: el fallo se queda en el piso (10 %), no baja más, y avisa que está al máximo|0.1 · 0 · 0.7485 · 0.1515 · 0 · 0 · true|' || pg_temp.probs(w) || ' · ' || (w #>> '{item,maxed}'));
    w := public.forge_mix(con_var, o_var);
    r := r || ('Variante x2 con variante posible: topa en el piso|0.1 · 0.5825 · 0.2381 · 0.0794 · 0 · 0 · true|' || pg_temp.probs(w) || ' · ' || (w #>> '{item,maxed}'));
    -- Multiplicadores con decimales: se guardan tal cual y la simulación los usa.
    o_125 := pg_temp.objeto('Rara x1,25 ' || v_s, 'boost', 'rare', 1.25);
    o_15 := pg_temp.objeto('Rara x1,5 ' || v_s, 'boost', 'rare', 1.5);
    r := r || ('Los multiplicadores con decimales se guardan tal cual|1.25 · 1.5|' ||
      (select trim_scale(multiplier)::text from public.forge_items where id = o_125) || ' · ' ||
      (select trim_scale(multiplier)::text from public.forge_items where id = o_15));
    w := public.forge_mix(tres_a, o_125);
    r := r || ('Rara x1,25: rara 15 → 18,75, sin tocar el piso|0.2803 · 0 · 0.5682 · 0.1515 · 0 · 0 · false|' || pg_temp.probs(w) || ' · ' || (w #>> '{item,maxed}'));
    w := public.forge_mix(tres_a, o_15);
    r := r || ('Rara x1,5: rara 15 → 22,5, sin tocar el piso|0.1667 · 0 · 0.6818 · 0.1515 · 0 · 0 · false|' || pg_temp.probs(w) || ' · ' || (w #>> '{item,maxed}'));
    j := public.admin_forge_simulate(tres_a, 10000, o_125);
    r := r || ('Simulación con x1,25 (10000): la rara sale cerca de 57 %|sí|' ||
      case when (j #>> '{counts,rare}')::integer between 5500 and 5870 then 'sí' else 'no (' || (j #>> '{counts,rare}') || ')' end);
    j := public.admin_forge_simulate(tres_a, 10000, o_epic);
    r := r || ('Simulación con épica x2: la épica sale cerca de 30 %|sí|' ||
      case when (j #>> '{counts,epic}')::integer between 2800 and 3250 then 'sí' else 'no (' || (j #>> '{counts,epic}') || ')' end);
    j := pg_temp.como(v_a, 'public.get_forge_preview(''' || tres_a::text || '''::jsonb, null)');
    j2 := pg_temp.como(v_a, 'public.get_forge_preview(''' || tres_a::text || '''::jsonb, ''' || o_rare || '''::uuid)');
    r := r || ('El medidor cambia con el objeto: rara bajas → medias|bajas → medias|' || (j ->> 'rare_level') || ' → ' || (j2 ->> 'rare_level'));
    r := r || ('…y trae el estado de cada objeto que tiene (6)|6|' || jsonb_array_length(j -> 'items'));
    update public.game_settings set forge_fail_floor = 50;
    r := r || ('Con el fallo ya por debajo del piso el boost no se puede usar|objeto_no_usable:fallo_en_piso|' || coalesce(pg_temp.forjar(v_a, tres_a, o_rare) ->> '__error', 'sin error'));
    update public.game_settings set forge_fail_floor = 10;
    perform pg_temp.pesos(13, 30, 0, 5);
    r := r || ('Con el peso de rara en 0, el boost de rara no tiene qué subir|objeto_no_usable:sin_resultado|' || coalesce(pg_temp.forjar(v_a, tres_a, o_rare) ->> '__error', 'sin error'));
    update public.game_settings set forge_odds = v_pesos;

    -- ===== 5. Boost de variante sin variante =====
    delete from public.forge_runs;
    select pg_temp.tiene(v_a, o_var) into v_antes;
    select quantity into v_copias from public.user_cards where user_id = v_a and card_id = ca2;
    j := pg_temp.como(v_a, 'public.get_forge_preview(''' || tres_a::text || '''::jsonb, ''' || o_var || '''::uuid)');
    r := r || ('Sin variante posible el medidor lo dice|false · sin_variante|' || (j #>> '{item,usable}') || ' · ' || (j #>> '{item,reason}'));
    r := r || ('…forjar con él se rechaza|objeto_no_usable:sin_variante|' || coalesce(pg_temp.forjar(v_a, tres_a, o_var) ->> '__error', 'sin error'));
    r := r || ('…sin consumir el objeto ni las cartas, y sin registrar forja|' || v_antes || ' · ' || v_copias || ' · 0|' ||
      pg_temp.tiene(v_a, o_var) || ' · ' || (select quantity from public.user_cards where user_id = v_a and card_id = ca2) || ' · ' || (select count(*) from public.forge_runs));

    -- ===== 6. Legendaria =====
    w := public.forge_mix(tres_a, o_leg);
    r := r || ('2 puntos: 2 % de legendaria, salido del fallo|0.3739 · 0 · 0.4545 · 0.1515 · 0 · 0.02|' || pg_temp.probs(w));
    r := r || ('Sin objeto nunca hay legendaria|0|' || pg_temp.p(public.forge_mix(tres_a, null), 'legendary'));
    w := public.forge_mix(tres_a, o_leg100);
    r := r || ('100 puntos: topa en el piso del fallo|0.1 · 0 · 0.4545 · 0.1515 · 0 · 0.2939 · true|' || pg_temp.probs(w) || ' · ' || (w #>> '{item,maxed}'));
    update public.game_settings set forge_fail_floor = 0;
    perform pg_temp.forzar('fail');
    delete from public.forge_runs;
    for v_i in 1..30 loop
      perform pg_temp.forjar(v_a, dominante, o_leg100);
    end loop;
    r := r || ('30 forjas de legendaria: todas la de A, nunca la de la tienda, la secreta, la de medalla, la oculta ni la de B|30 · 30|' ||
      (select count(*) filter (where outcome = 'legendary') || ' · ' || count(*) filter (where result_card_id = la) from public.forge_runs));
    r := r || ('…y la carta llega a la colección|30|' || (select quantity from public.user_cards where user_id = v_a and card_id = la));
    r := r || ('C no tiene legendaria y es la dominante: no se usa la de A (sin siguiente expansión)|objeto_no_usable:sin_legendaria|' ||
      coalesce(pg_temp.forjar(v_a, hacia_a, o_leg100) ->> '__error', 'sin error'));
    r := r || ('Con empate entre A y B, las dos pueden|["OBJ A ' || v_s || '", "OBJ B ' || v_s || '"]|' ||
      (public.admin_forge_simulate(empate, 1, o_leg100) -> 'legendary_sets')::text);
    update public.cards set is_active = false where id = la;
    select pg_temp.tiene(v_a, o_leg100) into v_antes;
    r := r || ('Si en A solo queda la del ciclo en curso de la tienda, no se puede usar|objeto_no_usable:sin_legendaria|' ||
      coalesce(pg_temp.forjar(v_a, tres_a, o_leg100) ->> '__error', 'sin error'));
    r := r || ('…y no se consume|' || v_antes || '|' || pg_temp.tiene(v_a, o_leg100));
    update public.shop_items set starts_at = public.game_now() - interval '60 days', ends_at = public.game_now() - interval '30 days' where id = i_shop;
    j := pg_temp.forjar(v_a, tres_a, o_leg100);
    r := r || ('Cuando el ciclo de la tienda ya terminó, esa legendaria puede salir|legendary · sí|' ||
      coalesce(j ->> 'outcome', j ->> '__error') || ' · ' || case when (j #>> '{card,card_id}')::uuid = l_shop then 'sí' else 'no' end);
    -- Qué reserva y qué no.
    update public.shop_items set starts_at = public.game_now() + interval '30 days', ends_at = public.game_now() + interval '58 days', active = true where id = i_shop;
    r := r || ('Un ciclo FUTURO no reserva la carta|sale|' || pg_temp.sale(sa, l_shop));
    j := pg_temp.forjar(v_a, tres_a, o_leg100);
    r := r || ('…y la forja la puede entregar|legendary|' || coalesce(j ->> 'outcome', j ->> '__error'));
    update public.shop_items set starts_at = public.game_now() - interval '1 day', ends_at = public.game_now() + interval '27 days', active = false where id = i_shop;
    r := r || ('Un artículo APAGADO no la reserva, aunque su ventana esté corriendo|sale|' || pg_temp.sale(sa, l_shop));
    update public.shop_items set active = true where id = i_shop;
    r := r || ('…encendido otra vez, vuelve a reservarla|reservada|' || pg_temp.sale(sa, l_shop));
    update public.shop_items set starts_at = public.game_now() where id = i_shop;
    r := r || ('El ciclo que empieza justo ahora la reserva|reservada|' || pg_temp.sale(sa, l_shop));
    update public.shop_items set starts_at = public.game_now() - interval '28 days', ends_at = public.game_now() where id = i_shop;
    r := r || ('El ciclo que termina justo ahora ya no|sale|' || pg_temp.sale(sa, l_shop));
    update public.shop_items set starts_at = null, ends_at = null where id = i_shop;
    r := r || ('Sin fecha de inicio ni de fin y activo: la reserva|reservada|' || pg_temp.sale(sa, l_shop));
    update public.shop_items set starts_at = w.starts_at, ends_at = w.ends_at
    from public.legendary_cycle_window(v_ciclo - 1) w where id = i_shop;
    perform public.admin_set_legendary_cycle(v_ciclo, null, null, null);
    r := r || ('«Sin carta» en el ciclo en curso la libera (el artículo queda apagado, todavía apuntando a ella)|sale · false · sí|' ||
      pg_temp.sale(sa, l_shop) || ' · ' || (select active::text || ' · ' || case when ref_id = l_shop then 'sí' else 'no' end from public.shop_items where id = i_shop));
    perform public.admin_set_legendary_cycle(v_ciclo, l_shop, 1000, null);
    r := r || ('…y al volver a ponerla en el ciclo queda reservada|reservada|' || pg_temp.sale(sa, l_shop));
    update public.cards set is_active = true where id = la;
    update public.game_settings set forge_odds = v_pesos, forge_fail_floor = 10;
    r := r || ('Las legendarias siguen sin poder ponerse|Las cartas legendarias no se pueden forjar.|' ||
      coalesce(pg_temp.forjar(v_a, pg_temp.mezcla(la::text, '1', ca2::text, '2')) ->> '__error', 'sin error'));

    -- ===== 7. Un objeto por forja, se gasta aunque falle =====
    delete from public.forge_runs;
    update public.game_settings set forge_fail_floor = 0;
    perform pg_temp.pesos(100000, 0, 1, 0);
    select pg_temp.tiene(v_a, o_rare) into v_antes;
    select quantity into v_copias from public.user_cards where user_id = v_a and card_id = ca2;
    j := pg_temp.forjar(v_a, tres_a, o_rare);
    r := r || ('Una forja con objeto que falla|fail · 3|' || coalesce(j ->> 'outcome', j ->> '__error') || ' · ' || (j ->> 'coins_returned'));
    r := r || ('…gasta el objeto (uno solo) y las cartas|1 · 3|' || (v_antes - pg_temp.tiene(v_a, o_rare)) || ' · ' ||
      (v_copias - (select quantity from public.user_cards where user_id = v_a and card_id = ca2)));
    r := r || ('…y dice cuál fue y cuántos quedan|Rara x2 ' || v_s || ' · ' || (v_antes - 1) || '|' || (j #>> '{item,name}') || ' · ' || (j ->> 'item_left'));
    update public.game_settings set forge_odds = v_pesos, forge_fail_floor = 10;
    r := r || ('Un jugador sin el objeto no puede usarlo|item_insuficiente|' || coalesce(pg_temp.forjar(v_b, tres_a, o_rare) ->> '__error', 'sin error'));
    r := r || ('Un objeto que no existe se rechaza|Ese objeto no existe.|' || coalesce(pg_temp.forjar(v_a, tres_a, gen_random_uuid()) ->> '__error', 'sin error'));
    j := pg_temp.como(v_b, 'public.get_forge_preview(''' || tres_a::text || '''::jsonb, ''' || o_rare || '''::uuid)');
    r := r || ('El medidor ignora un objeto que no tienes|sin objeto · bajas|' || coalesce(j ->> 'item', 'sin objeto') || ' · ' || (j ->> 'rare_level'));
    update public.item_catalog set is_active = false where item_key = 'forge_item:' || o_epic;
    j := pg_temp.forjar(v_a, tres_a, o_epic);
    r := r || ('Un objeto retirado que el jugador ya tenía se sigue pudiendo usar|sin error|' || coalesce(j ->> '__error', 'sin error'));
    update public.item_catalog set is_active = true where item_key = 'forge_item:' || o_epic;
    r := r || ('forge_cards tiene una sola versión y recibe un solo objeto|1 · p_inputs jsonb, p_item_id uuid|' ||
      (select count(*) || ' · ' || min(pg_get_function_identity_arguments(oid)) from pg_proc where pronamespace = 'public'::regnamespace and proname = 'forge_cards'));
    perform pg_temp.forzar('fail');
    j := pg_temp.forjar(v_a, tres_a, o_safe);
    r := r || ('Una forja «common» queda en el historial como exitosa (outcome distinto de fail; lo usará 1.3.B)|common · true|' ||
      coalesce((select outcome || ' · ' || (outcome <> 'fail')::text from public.forge_runs where id = (j ->> 'run_id')::uuid), j ->> '__error'));
    update public.game_settings set forge_odds = v_pesos;
    j := public.admin_forge_stats(1);
    r := r || ('Estadísticas: cuentan las forjas con objeto por nombre, con sus fallos|1 · 1|' ||
      (select (x ->> 'forges') || ' · ' || (x ->> 'fail') from jsonb_array_elements(j -> 'items') x where x ->> 'name' = 'Rara x2 ' || v_s));

    -- ===== 8. Permisos y restricciones =====
    r := r || ('Un jugador no lee forge_items directo|permission denied for table forge_items|' || pg_temp.err_sentencia(v_a, 'select * from public.forge_items'));
    r := r || ('…ni llama a las funciones internas|permission denied for function forge_mix|' || pg_temp.err(v_a, 'public.forge_mix(''[]''::jsonb, null)'));
    r := r || ('…ni a las del admin|permission denied for function admin_save_forge_item|' ||
      pg_temp.err(v_a, 'public.admin_save_forge_item(null, ''x'', null, ''safe'', null, null, null, null, true)'));
    r := r || ('anon no ejecuta ninguna de las funciones de objetos|0|' || (select count(*) from unnest(array[
      'public.forge_pool_cards(text, uuid)', 'public.forge_reward_sets(jsonb, text)', 'public.forge_mix(jsonb, uuid)',
      'public.get_my_forge_items()', 'public.forge_cards(jsonb, uuid)', 'public.get_forge_preview(jsonb, uuid)',
      'public.admin_forge_simulate(jsonb, integer, uuid)', 'public.admin_save_forge_item(uuid, text, text, text, text, numeric, numeric, integer, boolean)',
      'public.admin_list_forge_items()']) f where has_function_privilege('anon', f, 'execute')));
    r := r || ('authenticated ejecuta solo las 3 del jugador|3|' || (select count(*) from unnest(array[
      'public.forge_pool_cards(text, uuid)', 'public.forge_reward_sets(jsonb, text)', 'public.forge_mix(jsonb, uuid)',
      'public.get_my_forge_items()', 'public.forge_cards(jsonb, uuid)', 'public.get_forge_preview(jsonb, uuid)',
      'public.admin_forge_simulate(jsonb, integer, uuid)', 'public.admin_save_forge_item(uuid, text, text, text, text, numeric, numeric, integer, boolean)',
      'public.admin_list_forge_items()']) f where has_function_privilege('authenticated', f, 'execute')));
    r := r || ('La «forja extra» quedó retirada: no está activa en el catálogo ni en la tienda|0 · 0|' ||
      (select count(*) from public.item_catalog where item_key = 'forge_token' and is_active) || ' · ' ||
      (select count(*) from public.shop_items where kind = 'forge_token' and active));
    r := r || ('…y el admin ya no la puede regalar|objeto_inactivo|' ||
      pg_temp.err_servicio('public.admin_grant_item(''' || v_a || '''::uuid, ''forge_token'', 1, ''prueba'')'));
    begin update public.game_settings set forge_fail_floor = 101; v_txt := 'aceptó'; exception when check_violation then v_txt := 'rechazado'; end;
    r := r || ('Un piso de fallo de más de 100 se rechaza|rechazado|' || v_txt);
    begin insert into public.forge_runs (user_id, game_day, input_cards, outcome) values (v_a, public.game_day(), '[]', 'otro'); v_txt := 'aceptó';
    exception when check_violation then v_txt := 'rechazado'; end;
    r := r || ('Un resultado desconocido en el historial se rechaza|rechazado|' || v_txt);
    delete from auth.users where id = v_a;
    r := r || ('Borrar una cuenta con objetos e historial se puede y se lleva todo|0 · 0|' ||
      (select count(*) from public.forge_runs where user_id = v_a) || ' · ' || (select count(*) from public.user_items where user_id = v_a));

    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;
      end if;
  end;

  -- No quedó nada.
  r := r || ('Sin datos: cuentas de prueba que quedaron|0|' || (select count(*) from auth.users where email like 'juandapo+obj-%@gmail.com'));
  r := r || ('Sin datos: cartas, expansiones y artículos de prueba|0|' ||
    ((select count(*) from public.cards where slug like 'obj-' || v_s || '%') +
     (select count(*) from public.card_sets where slug like 'obj-_-' || v_s) +
     (select count(*) from public.shop_items where ref_id = l_shop)));
  r := r || ('Los artículos de legendaria de la tienda quedaron como estaban|' || v_tienda || '|' ||
    (select coalesce(md5(string_agg(id::text || ref_id::text || active::text || coalesce(starts_at::text, '') || coalesce(ends_at::text, ''), ',' order by id)), 'ninguno')
     from public.shop_items where kind = 'legendary'));
  r := r || ('Sin datos: objetos de prueba en el catálogo|0|' || (select count(*) from public.item_catalog where label like '%' || v_s));
  r := r || ('Los ajustes de la forja quedaron como estaban|' || md5(v_default) || '|' ||
    (select md5(forge_odds::text || forge_fail_floor::text || forge_min_cards::text || forge_max_cards::text) from public.game_settings where id = true));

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

select * from pg_temp.prueba_objetos();
