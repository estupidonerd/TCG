-- ============================================================================
-- PRUEBA: la tienda del juego, DÍA 1 (migración 20261022000000_shop).
-- Para el SQL Editor de PRUEBAS. NO DEJA DATOS: todo corre dentro de un bloque que siempre se
-- deshace (rollback interno provocado a propósito). Crea cuatro cuentas de mentira, dos
-- expansiones y unas 15 cartas de mentira, tres tipos de sobre y varios artículos dentro de ese
-- bloque, apaga las demás cartas y expansiones, mueve el reloj de pruebas solo ahí dentro y simula
-- a los jugadores con el rol `authenticated` y un `auth.uid()` fijo. Da igual lo que tengas
-- cargado en Pruebas: todo vuelve a como estaba.
--
--   1. Comprar sin saldo falla sin cambiar nada; con saldo cobra una vez.
--   2. Escudo y objeto de forja: cantidad por compra, inventario lleno (no cobra) y un límite de una
--      por día (la segunda falla; al día siguiente funciona). (20261110000000_forge_items cambió la
--      «forja extra» por los objetos de forja.)
--   3. Dos artículos del mismo tipo conviven y se compran por separado.
--   4. La carta misteriosa: solo da cartas de su expansión, y nunca variantes, ocultas, de una
--      expansión oculta ni legendarias (sin peso de legendaria), en 500 compras simuladas; sin cartas posibles, el error se
--      lleva el cobro.
--   5. Los sobres: se abren con su tipo; un sobre sin cartas posibles revierte el cobro; un sobre que
--      puede dar legendarias se vende igual (lo decide el admin) y el panel de equilibrio lo avisa.
--   6. Ventanas de fechas, stock general y límites por jugador (día, semana, ciclo hacia delante y
--      hacia atrás, para siempre) y el período «temporada», rechazado.
--   7. Lo que ve cada quien: un jugador no lee shop_items ni los pesos; get_shop con sus marcas.
--   8. El admin: validaciones, borrar o desactivar, y el panel de equilibrio.
--   9. Baneo, permisos, el orden de bloqueos y que no queda ningún dato.
--
-- NO prueba dos compras simultáneas: el SQL Editor usa una sola conexión. Eso lo cubre
-- supabase/pruebas/prueba_concurrencia_tienda.mjs (se corre aparte, contra Pruebas).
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

-- Ejecuta una sentencia como el jugador y devuelve su error, o «sin error».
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

-- Ejecuta una expresión como el admin (sin sesión de jugador): su error, o «sin error».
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

-- Pone el reloj de pruebas a las 12:00 (hora de Colombia) de una fecha.
create or replace function pg_temp.fecha(p_dia date)
returns void
language plpgsql
as $$
begin
  update public.game_settings set allow_test_clock = true, test_clock_offset_minutes = 0;
  update public.game_settings
  set test_clock_offset_minutes =
    (extract(epoch from (((p_dia + time '12:00')::timestamp at time zone 'America/Bogota') - now())) / 60)::integer;
end;
$$;

create or replace function pg_temp.comprar(p_uid uuid, p_item uuid)
returns jsonb
language sql
as $$
  select pg_temp.como(p_uid, 'public.buy_shop_item(''' || p_item || '''::uuid)');
$$;

-- Crea un artículo con el admin (service_role): argumentos con nombre para no equivocarse.
create or replace function pg_temp.articulo(
  p_kind text, p_title text, p_price integer, p_ref uuid default null, p_quantity integer default 1,
  p_config jsonb default null, p_active boolean default true, p_starts timestamptz default null,
  p_ends timestamptz default null, p_stock integer default null, p_limit integer default null,
  p_period text default null, p_sort integer default 0
)
returns uuid
language sql
as $$
  select (public.admin_upsert_shop_item(null, p_kind, p_title, null, null, p_ref, p_quantity, p_config, p_price,
            p_active, p_starts, p_ends, p_stock, p_limit, p_period, p_sort) ->> 'id')::uuid;
$$;

create or replace function pg_temp.saldo(p_uid uuid)
returns integer
language sql
as $$
  select coalesce((select balance from public.user_wallets where user_id = p_uid), 0);
$$;

create or replace function pg_temp.prueba_tienda()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $$
declare
  v_a uuid := gen_random_uuid();   -- rico
  v_b uuid := gen_random_uuid();   -- poco saldo
  v_c uuid := gen_random_uuid();   -- baneado
  v_p uuid := gen_random_uuid();   -- sin monedas
  v_s1 uuid;
  v_s2 uuid := gen_random_uuid();
  v_s3 uuid := gen_random_uuid();  -- expansión oculta
  v_s text := substr(md5(random()::text), 1, 6);
  c1c uuid := gen_random_uuid();   -- S1 común
  c1r uuid := gen_random_uuid();   -- S1 rara
  c1v uuid := gen_random_uuid();   -- S1 variante (rara) de c1c
  c1h uuid := gen_random_uuid();   -- S1 común oculta
  c1l uuid := gen_random_uuid();   -- S1 legendaria
  c3r uuid := gen_random_uuid();   -- S3 (oculta) rara
  c2c uuid := gen_random_uuid();   -- S2 común
  c2e uuid := gen_random_uuid();   -- S2 épica
  c2l uuid := gen_random_uuid();   -- S2 legendaria
  c2v uuid := gen_random_uuid();   -- S2 variante épica de c2c
  pk_ok uuid := gen_random_uuid();     -- sobre normal (S1)
  pk_leg uuid := gen_random_uuid();    -- sobre que puede dar legendarias
  pk_vacio uuid := gen_random_uuid();  -- sobre sin cartas posibles
  i_escudo uuid; i_escudo3 uuid; i_ficha uuid; i_ficha3 uuid; i_pack uuid; i_pack2 uuid; i_pack_vacio uuid;
  i_misterio_s1 uuid; i_misterio_s2 uuid; i_misterio_vacio uuid; i_ventana uuid; i_futuro uuid; i_pasado uuid;
  i_stock uuid; i_dia uuid; i_semana uuid; i_ciclo uuid; i_siempre uuid; i_leg uuid; i_skin uuid; i_temp uuid;
  i_borrable uuid; i_comprado uuid; i_inactivo uuid;
  j jsonb;
  j2 jsonb;
  v_txt text;
  v_cnt integer;
  v_cnt2 integer;
  v_i integer;
  v_antes integer;
  v_desc text;
  v_carta uuid;
  v_obj uuid;      -- objeto de forja de la prueba
  r text[] := '{}';
  v_clock_antes text;
  v_activas_antes integer;
begin
  select id into v_s1 from public.card_sets where is_active order by id limit 1;
  if v_s1 is null then
    select id into v_s1 from public.card_sets order by id limit 1;
  end if;
  if v_s1 is null then
    raise exception 'Hace falta al menos una expansión en Pruebas.';
  end if;
  select allow_test_clock::text || '/' || test_clock_offset_minutes::text into v_clock_antes from public.game_settings where id = true;
  select count(*) into v_activas_antes from public.cards where is_active;

  begin
    -- ===== Datos conocidos (todo se deshace al final) =====
    insert into auth.users (id, email, raw_user_meta_data) values
      (v_a, 'tienda-a-' || v_a || '@example.invalid', '{"full_name":"Prueba A"}'),
      (v_b, 'tienda-b-' || v_b || '@example.invalid', '{"full_name":"Prueba B"}'),
      (v_c, 'tienda-c-' || v_c || '@example.invalid', '{"full_name":"Prueba C"}'),
      (v_p, 'tienda-p-' || v_p || '@example.invalid', '{"full_name":"Prueba P"}');
    update public.card_sets set is_active = false where id <> v_s1;
    update public.card_sets set is_active = true where id = v_s1;
    insert into public.card_sets (id, name, slug, is_active) values
      (v_s2, 'Dos ' || v_s, 'tienda-dos-' || v_s, true),
      (v_s3, 'Oculta ' || v_s, 'tienda-oculta-' || v_s, false);
    update public.cards set is_active = false;
    insert into public.cards (id, set_id, slug, name, rarity, power, sort_order, is_active) values
      (c1c, v_s1, 'ti-' || v_s || '-c1c', 'TI ' || v_s || ' C1 Común', 'comun', 1, 99400, true),
      (c1r, v_s1, 'ti-' || v_s || '-c1r', 'TI ' || v_s || ' C1 Rara', 'rara', 1, 99401, true),
      (c1h, v_s1, 'ti-' || v_s || '-c1h', 'TI ' || v_s || ' C1 Oculta', 'comun', 1, 99402, false),
      (c1l, v_s1, 'ti-' || v_s || '-c1l', 'TI ' || v_s || ' C1 Legendaria', 'legendaria', 1, 99403, true),
      (c3r, v_s3, 'ti-' || v_s || '-c3r', 'TI ' || v_s || ' C3 Rara de expansión oculta', 'rara', 1, 99404, true),
      (c2c, v_s2, 'ti-' || v_s || '-c2c', 'TI ' || v_s || ' C2 Común', 'comun', 1, 99405, true),
      (c2e, v_s2, 'ti-' || v_s || '-c2e', 'TI ' || v_s || ' C2 Épica', 'epica', 1, 99406, true),
      (c2l, v_s2, 'ti-' || v_s || '-c2l', 'TI ' || v_s || ' C2 Legendaria', 'legendaria', 1, 99407, true);
    insert into public.cards (id, set_id, slug, name, rarity, power, sort_order, is_active, variant_of) values
      (c1v, v_s1, 'ti-' || v_s || '-c1v', 'TI ' || v_s || ' C1 Variante', 'rara', 1, 99408, true, c1c),
      (c2v, v_s2, 'ti-' || v_s || '-c2v', 'TI ' || v_s || ' C2 Variante', 'epica', 1, 99409, true, c2c);
    insert into public.pack_types (id, name, cards_count, rarity_weights, allowed_set_ids) values
      (pk_ok, 'Sobre ' || v_s, 3, '{"comun": 70, "rara": 30}'::jsonb, array[v_s1]),
      (pk_leg, 'Sobre con legendaria ' || v_s, 3, '{"comun": 70, "legendaria": 30}'::jsonb, array[v_s1]),
      (pk_vacio, 'Sobre sin cartas ' || v_s, 3, '{"comun": 100}'::jsonb, '{}');
    update public.game_settings
    set allow_test_clock = true, test_clock_offset_minutes = 0,
        forge_max_cards = 6, legendary_cycle_start = date '2027-01-07';
    update public.forge_consolation_values set coins = case rarity when 'comun' then 1 when 'rara' then 3 when 'epica' then 8 else 0 end;
    delete from public.shop_purchases;
    delete from public.shop_items;
    perform pg_temp.fecha(date '2026-12-16');
    perform public.grant_coins(v_a, 100000, 'admin_gift', 'prueba', 'a', 'tienda-a');
    perform public.grant_coins(v_b, 100, 'admin_gift', 'prueba', 'b', 'tienda-b');
    perform public.grant_coins(v_c, 1000, 'admin_gift', 'prueba', 'c', 'tienda-c');

    -- ===== 1. Comprar sin saldo y con saldo =====
    i_escudo := pg_temp.articulo('shield', 'Escudo', 30);
    j := pg_temp.comprar(v_p, i_escudo);
    r := r || ('Comprar sin saldo falla con saldo_insuficiente|saldo_insuficiente|' || coalesce(j ->> '__error', 'sin error'));
    r := r || ('…y no cambió nada: ni saldo, ni inventario, ni compras, ni ventas|0 · 0 · 0 · 0|' ||
      pg_temp.saldo(v_p) || ' · ' || (select count(*) from public.user_items where user_id = v_p) || ' · ' ||
      (select count(*) from public.shop_purchases where user_id = v_p) || ' · ' || (select global_sold from public.shop_items where id = i_escudo));
    j := pg_temp.comprar(v_b, i_escudo);
    r := r || ('Comprar con saldo (B tiene 100, el escudo cuesta 30): sin error|sin error|' || coalesce(j ->> '__error', 'sin error'));
    r := r || ('…cobra una sola vez: el saldo queda en 70|70|' || pg_temp.saldo(v_b));
    r := r || ('…un solo movimiento de monedas de -30 con el motivo shop_purchase|1 · -30 · shop_purchase|' ||
      (select count(*) || ' · ' || min(amount) || ' · ' || min(reason) from public.coin_ledger where user_id = v_b and reason = 'shop_purchase'));
    r := r || ('…el escudo llegó al inventario|1|' || (select quantity from public.user_items where user_id = v_b and item_key = 'shield'));
    r := r || ('…y se registró la compra (precio pagado y día) y las ventas del artículo|30 · 1|' ||
      (select price_paid || ' · ' || (select global_sold from public.shop_items where id = i_escudo) from public.shop_purchases where user_id = v_b));
    r := r || ('La respuesta trae la entrega (el inventario nuevo) y el saldo nuevo|shield · 1 · 2 · 70|' ||
      (j #>> '{delivery,item_key}') || ' · ' || (j #>> '{delivery,inventory}') || ' · ' || (j #>> '{delivery,max}') || ' · ' || (j ->> 'balance'));
    j := pg_temp.comprar(v_b, i_escudo);
    r := r || ('El segundo escudo (inventario 2 de 2) se compra y cobra|40 · 2|' || pg_temp.saldo(v_b) || ' · ' || (select quantity from public.user_items where user_id = v_b and item_key = 'shield'));
    j := pg_temp.comprar(v_b, i_escudo);
    r := r || ('Con el inventario lleno, otro escudo no se cobra: inventario_lleno|inventario_lleno · 40|' || coalesce(j ->> '__error', 'sin error') || ' · ' || pg_temp.saldo(v_b));

    -- ===== 2. Cantidad por compra y los objetos de forja =====
    -- Un escudo de cantidad 3 (se inserta directo: el admin no lo deja, el máximo es 2): sin caber, no cobra.
    insert into public.shop_items (kind, title, price, quantity, active) values ('shield', 'Escudos x3', 10, 3, true) returning id into i_escudo3;
    j := pg_temp.comprar(v_a, i_escudo3);
    r := r || ('Un escudo de cantidad 3 con el máximo en 2: no caben completos, no cobra|inventario_lleno · 100000 · 0|' ||
      coalesce(j ->> '__error', 'sin error') || ' · ' || pg_temp.saldo(v_a) || ' · ' || coalesce((select quantity from public.user_items where user_id = v_a and item_key = 'shield'), 0));
    v_obj := (public.admin_save_forge_item(null, 'Objeto de tienda', null, 'safe', null, null, null, 3, true) ->> 'id')::uuid;
    insert into public.shop_items (kind, title, ref_id, price, quantity, active) values ('forge_item', 'Objetos x3', v_obj, 50, 3, true) returning id into i_ficha3;
    j := pg_temp.comprar(v_a, i_ficha3);
    r := r || ('Un objeto de forja de cantidad 3 con 0 en el inventario (máximo 3): entrega los 3 y cobra|sin error · 99950 · 3|' ||
      coalesce(j ->> '__error', 'sin error') || ' · ' || pg_temp.saldo(v_a) || ' · ' || (select quantity from public.user_items where user_id = v_a and item_key = 'forge_item:' || v_obj));
    r := r || ('…y la entrega trae el nombre del objeto, para la pantalla|Objeto de tienda|' || coalesce(j #>> '{delivery,name}', 'sin nombre'));
    j := pg_temp.comprar(v_a, i_ficha3);
    r := r || ('…otra vez con 3 en el inventario: no cabe, inventario_lleno y no cobra|inventario_lleno · 99950|' || coalesce(j ->> '__error', 'sin error') || ' · ' || pg_temp.saldo(v_a));
    r := r || ('Crear un escudo con cantidad 3 desde el admin se rechaza (el máximo es 2)|La cantidad por compra va de 1 a 2 (el máximo que cabe en el inventario).|' ||
      pg_temp.err_servicio('pg_temp.articulo(''shield'', ''x'', 10, null, 3)'));
    -- Un objeto de forja con límite de uno por día.
    delete from public.user_items where user_id = v_a and item_key = 'forge_item:' || v_obj;
    i_ficha := pg_temp.articulo('forge_item', 'Objeto de forja', 100, v_obj, 1, null, true, null, null, null, 1, 'day');
    j := pg_temp.comprar(v_a, i_ficha);
    r := r || ('Objeto de forja con límite de 1 por día: la primera funciona|sin error|' || coalesce(j ->> '__error', 'sin error'));
    j := pg_temp.comprar(v_a, i_ficha);
    r := r || ('…la segunda el mismo día falla con limite_alcanzado y no cobra|limite_alcanzado · 99850|' || coalesce(j ->> '__error', 'sin error') || ' · ' || pg_temp.saldo(v_a));
    perform pg_temp.fecha(date '2026-12-17');
    j := pg_temp.comprar(v_a, i_ficha);
    r := r || ('…al día siguiente (reloj) funciona|sin error · 2|' || coalesce(j ->> '__error', 'sin error') || ' · ' || (select quantity from public.user_items where user_id = v_a and item_key = 'forge_item:' || v_obj));
    perform pg_temp.fecha(date '2026-12-16');

    -- ===== 3. Dos artículos del mismo tipo conviven =====
    i_pack := pg_temp.articulo('pack', 'Sobre normal', 50, pk_ok);
    i_pack2 := pg_temp.articulo('pack', 'Sobre normal 2', 70, pk_ok, 1, null, true, null, null, null, 1, 'forever');
    perform pg_temp.comprar(v_a, i_pack);
    perform pg_temp.comprar(v_a, i_pack);
    perform pg_temp.comprar(v_a, i_pack2);
    j := pg_temp.comprar(v_a, i_pack2);
    r := r || ('Dos sobres con el mismo tipo de sobre: el primero se compra 2 veces, el segundo 1 (su límite) y se cuentan aparte|2 · 1 · limite_alcanzado|' ||
      (select global_sold from public.shop_items where id = i_pack) || ' · ' || (select global_sold from public.shop_items where id = i_pack2) || ' · ' || coalesce(j ->> '__error', 'sin error'));

    -- ===== 4. La carta misteriosa =====
    i_misterio_s1 := pg_temp.articulo('random_card', 'Misteriosa S1', 5, null, 1,
      jsonb_build_object('weights', '{"comun": 70, "rara": 25, "epica": 5}'::jsonb, 'set_ids', jsonb_build_array(v_s1)));
    r := r || ('La configuración guarda los pesos y las expansiones|3 · 1|' ||
      (select (select count(*) from jsonb_object_keys(config -> 'weights')) || ' · ' || jsonb_array_length(config -> 'set_ids') from public.shop_items where id = i_misterio_s1));
    delete from public.user_cards where user_id = v_a;
    for v_i in 1..500 loop
      perform pg_temp.comprar(v_a, i_misterio_s1);
    end loop;
    r := r || ('500 compras de la carta misteriosa de la expansión 1: se registraron las 500|500|' || (select count(*) from public.shop_purchases where user_id = v_a and item_id = i_misterio_s1));
    r := r || ('…todas las cartas son de esa expansión|0|' || (select count(*) from public.user_cards uc join public.cards c on c.id = uc.card_id where uc.user_id = v_a and c.set_id <> v_s1 and uc.card_id <> all (array[]::uuid[]) and c.id in (c1c, c1r, c1v, c1h, c1l, c3r, c2c, c2e, c2l, c2v)));
    r := r || ('…nunca una variante, una oculta, una de la expansión oculta ni una legendaria|0|' ||
      (select count(*) from public.user_cards where user_id = v_a and card_id in (c1v, c1h, c1l, c3r, c2c, c2e, c2l, c2v)));
    select count(*) filter (where card_id = c1c), count(*) filter (where card_id = c1r) into v_cnt, v_cnt2 from public.user_cards where user_id = v_a;
    r := r || ('…y salen las dos cartas posibles (la épica no existe en esa expansión, así que no se sortea)|2|' || (select count(*) from public.user_cards where user_id = v_a and card_id in (c1c, c1r)));
    select sum(quantity) filter (where card_id = c1c), sum(quantity) filter (where card_id = c1r) into v_cnt, v_cnt2 from public.user_cards where user_id = v_a and card_id in (c1c, c1r);
    r := r || ('…y las comunes salen entre el 65 % y el 85 % (los pesos 70 y 25 sin la épica: cerca del 74 %)|sí|' ||
      case when v_cnt::numeric / nullif(v_cnt + v_cnt2, 0) between 0.65 and 0.85 then 'sí' else 'no (' || v_cnt || ' y ' || v_cnt2 || ')' end);
    -- Otra carta misteriosa, de la expansión 2, con otra fuente: conviven.
    i_misterio_s2 := pg_temp.articulo('random_card', 'Misteriosa S2', 6, null, 1,
      jsonb_build_object('weights', '{"comun": 50, "epica": 50}'::jsonb, 'set_ids', jsonb_build_array(v_s2)));
    delete from public.user_cards where user_id = v_a;
    for v_i in 1..60 loop
      perform pg_temp.comprar(v_a, i_misterio_s2);
    end loop;
    r := r || ('Una segunda carta misteriosa de la expansión 2: solo da sus cartas (común y épica visibles, sin variante ni legendaria)|2 · 0|' ||
      (select count(distinct card_id) from public.user_cards where user_id = v_a and card_id in (c2c, c2e)) || ' · ' ||
      (select count(*) from public.user_cards where user_id = v_a and card_id not in (c2c, c2e)));
    r := r || ('Las dos se compran por separado (cada una con sus ventas)|500 · 60|' ||
      (select global_sold from public.shop_items where id = i_misterio_s1) || ' · ' || (select global_sold from public.shop_items where id = i_misterio_s2));
    -- Todas las expansiones (set_ids vacío): da cartas de las dos, nunca de la oculta.
    i_misterio_vacio := pg_temp.articulo('random_card', 'Misteriosa de todas', 4, null, 1, '{"weights": {"comun": 50, "rara": 40, "epica": 10}, "set_ids": []}'::jsonb);
    delete from public.user_cards where user_id = v_a;
    for v_i in 1..200 loop
      perform pg_temp.comprar(v_a, i_misterio_vacio);
    end loop;
    r := r || ('Con set_ids vacío (todas las expansiones) salen cartas de las dos y nunca de la oculta ni las prohibidas|sí · 0|' ||
      case when (select count(distinct c.set_id) from public.user_cards uc join public.cards c on c.id = uc.card_id where uc.user_id = v_a) = 2 then 'sí' else 'no' end || ' · ' ||
      (select count(*) from public.user_cards where user_id = v_a and card_id in (c1v, c1h, c1l, c3r, c2l, c2v)));
    -- Con peso de legendaria (decisión del admin): sale entre las legendarias visibles, nunca otra cosa prohibida.
    i_leg := pg_temp.articulo('random_card', 'Misteriosa con legendaria', 6, null, 1,
      jsonb_build_object('weights', '{"comun": 50, "legendaria": 50}'::jsonb, 'set_ids', jsonb_build_array(v_s1)));
    delete from public.user_cards where user_id = v_a;
    for v_i in 1..80 loop
      perform pg_temp.comprar(v_a, i_leg);
    end loop;
    r := r || ('Carta misteriosa con peso de legendaria (80 compras, expansión 1): salen comunes y legendarias, y solo esas dos cartas|sí · 0|' ||
      case when (select count(distinct card_id) from public.user_cards where user_id = v_a and card_id in (c1c, c1l)) = 2 then 'sí' else 'no' end || ' · ' ||
      (select count(*) from public.user_cards where user_id = v_a and card_id not in (c1c, c1l)));
    r := r || ('…el panel de equilibrio lo avisa (solo avisa)|1 · warning|' ||
      (select count(*) from jsonb_array_elements(public.admin_economy_check()) x where x ->> 'code' = 'carta_misteriosa_con_legendaria') || ' · ' ||
      (select x ->> 'level' from jsonb_array_elements(public.admin_economy_check()) x where x ->> 'code' = 'carta_misteriosa_con_legendaria'));
    update public.shop_items set config = jsonb_build_object('weights', '{"legendaria": 1}'::jsonb, 'set_ids', '[]'::jsonb) where id = i_leg;
    delete from public.user_cards where user_id = v_a;
    for v_i in 1..40 loop
      perform pg_temp.comprar(v_a, i_leg);
    end loop;
    r := r || ('Solo legendaria y todas las expansiones: da las legendarias de las dos expansiones activas, nunca las de la oculta ni variantes|2 · 0|' ||
      (select count(distinct card_id) from public.user_cards where user_id = v_a and card_id in (c1l, c2l)) || ' · ' ||
      (select count(*) from public.user_cards where user_id = v_a and card_id not in (c1l, c2l)));
    update public.shop_items set active = false where id = i_leg;
    -- Sin ninguna carta posible: el error se lleva el cobro.
    update public.shop_items set config = jsonb_build_object('weights', '{"epica": 1}'::jsonb, 'set_ids', jsonb_build_array(v_s1)) where id = i_misterio_s1;
    v_antes := pg_temp.saldo(v_a);
    j := pg_temp.comprar(v_a, i_misterio_s1);
    r := r || ('Carta misteriosa sin ninguna carta posible (épica en una expansión sin épicas): error claro|No hay cartas disponibles para esta carta misteriosa.|' || coalesce(j ->> '__error', 'sin error'));
    r := r || ('…y el cobro se revirtió: mismo saldo, 500 ventas y 500 compras|' || v_antes || ' · 500 · 500|' ||
      pg_temp.saldo(v_a) || ' · ' || (select global_sold from public.shop_items where id = i_misterio_s1) || ' · ' ||
      (select count(*) from public.shop_purchases where item_id = i_misterio_s1));
    update public.shop_items set config = jsonb_build_object('weights', '{"comun": 70, "rara": 25, "epica": 5}'::jsonb, 'set_ids', jsonb_build_array(v_s1)) where id = i_misterio_s1;

    -- ===== 5. Los sobres =====
    delete from public.user_cards where user_id = v_a;
    v_antes := pg_temp.saldo(v_a);
    j := pg_temp.comprar(v_a, i_pack);
    r := r || ('Comprar un sobre: cobra 50, entrega 3 cartas del tipo de sobre y trae lo de la animación|sin error · ' || (v_antes - 50) || ' · 3|' ||
      coalesce(j ->> '__error', 'sin error') || ' · ' || pg_temp.saldo(v_a) || ' · ' || jsonb_array_length(j #> '{delivery,cards}'));
    r := r || ('…con el nombre del sobre, su piel y las cartas (con is_new)|sí|' ||
      case when (j #>> '{delivery,pack_type_name}') = 'Sobre ' || v_s and (j #>> '{delivery,skin}') = 'normal' and (j #> '{delivery,cards,0}') ? 'is_new' then 'sí' else 'no' end);
    -- Un sobre sin cartas posibles: la entrega falla y el cobro se revierte.
    i_pack_vacio := pg_temp.articulo('pack', 'Sobre sin cartas', 40, pk_vacio);
    v_antes := pg_temp.saldo(v_a);
    j := pg_temp.comprar(v_a, i_pack_vacio);
    r := r || ('Un sobre cuyo tipo no tiene cartas posibles: falla la entrega|No hay cartas disponibles para este sobre. Contacta a un admin.|' || coalesce(j ->> '__error', 'sin error'));
    r := r || ('…y el cobro se revirtió (mismo saldo, ninguna compra ni venta)|' || v_antes || ' · 0 · 0|' ||
      pg_temp.saldo(v_a) || ' · ' || (select count(*) from public.shop_purchases where item_id = i_pack_vacio) || ' · ' || (select global_sold from public.shop_items where id = i_pack_vacio));
    -- Un sobre que puede dar legendarias SÍ se vende (lo decide el admin); el panel solo lo avisa.
    v_carta := pg_temp.articulo('pack', 'Sobre con legendaria', 10, pk_leg);
    r := r || ('Un sobre que puede dar legendarias se puede crear (decisión del admin)|sí|' || case when v_carta is not null then 'sí' else 'no' end);
    j := pg_temp.como(v_a, 'public.get_shop()');
    r := r || ('…get_shop lo muestra|1|' || (select count(*) from jsonb_array_elements(j -> 'items') x where (x ->> 'id')::uuid = v_carta));
    v_antes := pg_temp.saldo(v_a);
    j := pg_temp.comprar(v_a, v_carta);
    r := r || ('…y se compra: cobra 10 y entrega las 3 cartas del sobre|sin error · ' || (v_antes - 10) || ' · 3|' ||
      coalesce(j ->> '__error', 'sin error') || ' · ' || pg_temp.saldo(v_a) || ' · ' || coalesce(jsonb_array_length(j #> '{delivery,cards}'), 0));
    r := r || ('El panel de equilibrio lo avisa (solo avisa)|1 · warning|' ||
      (select count(*) from jsonb_array_elements(public.admin_economy_check()) x where x ->> 'code' = 'sobre_con_legendaria') || ' · ' ||
      (select x ->> 'level' from jsonb_array_elements(public.admin_economy_check()) x where x ->> 'code' = 'sobre_con_legendaria'));
    update public.pack_types set rarity_weights = '{"comun": 100}'::jsonb where id = pk_leg;
    r := r || ('…y si el tipo de sobre deja de dar legendarias, el aviso desaparece|0|' ||
      (select count(*) from jsonb_array_elements(public.admin_economy_check()) x where x ->> 'code' = 'sobre_con_legendaria'));
    update public.shop_items set active = false where id = v_carta;
    -- Un sobre archivado no se compra.
    update public.pack_types set archived_at = now() where id = pk_ok;
    j := pg_temp.comprar(v_a, i_pack);
    r := r || ('Un sobre archivado no se puede comprar|Ese sobre no está disponible ahora.|' || coalesce(j ->> '__error', 'sin error'));
    update public.pack_types set archived_at = null where id = pk_ok;

    -- ===== 6. Ventanas, stock y límites =====
    i_futuro := pg_temp.articulo('shield', 'Futuro', 10, null, 1, null, true, public.game_now() + interval '2 days', null);
    i_pasado := pg_temp.articulo('shield', 'Pasado', 10, null, 1, null, true, null, public.game_now() - interval '1 day');
    i_ventana := pg_temp.articulo('shield', 'En ventana', 10, null, 1, null, true, public.game_now() - interval '1 day', public.game_now() + interval '1 day');
    i_inactivo := pg_temp.articulo('shield', 'Apagado', 10, null, 1, null, false);
    delete from public.user_items where user_id = v_a;
    j := pg_temp.como(v_a, 'public.get_shop()');
    r := r || ('get_shop muestra el artículo dentro de su ventana y no los de fuera ni el apagado|1 · 0 · 0 · 0|' ||
      (select count(*) from jsonb_array_elements(j -> 'items') x where (x ->> 'id')::uuid = i_ventana) || ' · ' ||
      (select count(*) from jsonb_array_elements(j -> 'items') x where (x ->> 'id')::uuid = i_futuro) || ' · ' ||
      (select count(*) from jsonb_array_elements(j -> 'items') x where (x ->> 'id')::uuid = i_pasado) || ' · ' ||
      (select count(*) from jsonb_array_elements(j -> 'items') x where (x ->> 'id')::uuid = i_inactivo));
    r := r || ('Un artículo que aún no empieza no se puede comprar|Ese artículo no está disponible.|' || pg_temp.err(v_a, 'public.buy_shop_item(''' || i_futuro || '''::uuid)'));
    r := r || ('Un artículo cuya ventana ya terminó no se puede comprar|Ese artículo no está disponible.|' || pg_temp.err(v_a, 'public.buy_shop_item(''' || i_pasado || '''::uuid)'));
    r := r || ('Un artículo apagado no se puede comprar|Ese artículo no está disponible.|' || pg_temp.err(v_a, 'public.buy_shop_item(''' || i_inactivo || '''::uuid)'));
    r := r || ('Uno que no existe tampoco|Ese artículo no está disponible.|' || pg_temp.err(v_a, 'public.buy_shop_item(''' || gen_random_uuid() || '''::uuid)'));
    r := r || ('El que está en su ventana sí se compra|sin error|' || pg_temp.err(v_a, 'public.buy_shop_item(''' || i_ventana || '''::uuid)'));
    -- Stock general: 1.
    i_stock := pg_temp.articulo('random_card', 'Último', 7, null, 1, '{"weights": {"comun": 1}, "set_ids": []}'::jsonb, true, null, null, 1);
    r := r || ('Stock general 1: la primera compra pasa|sin error|' || pg_temp.err(v_a, 'public.buy_shop_item(''' || i_stock || '''::uuid)'));
    r := r || ('…la siguiente (otro jugador) falla con agotado|agotado|' || pg_temp.err(v_b, 'public.buy_shop_item(''' || i_stock || '''::uuid)'));
    j := pg_temp.como(v_b, 'public.get_shop()');
    r := r || ('…y get_shop lo marca como agotado, con stock restante 0|agotado · 0|' ||
      (select (x ->> 'status') || ' · ' || (x ->> 'stock_left') from jsonb_array_elements(j -> 'items') x where (x ->> 'id')::uuid = i_stock));
    -- Límite por día.
    i_dia := pg_temp.articulo('shield', 'Uno por día', 10, null, 1, null, true, null, null, null, 1, 'day');
    delete from public.user_items where user_id = v_a;
    perform pg_temp.comprar(v_a, i_dia);
    r := r || ('Límite de 1 por día: la segunda el mismo día falla|limite_alcanzado|' || pg_temp.err(v_a, 'public.buy_shop_item(''' || i_dia || '''::uuid)'));
    delete from public.user_items where user_id = v_b;
    r := r || ('…y otro jugador sí puede comprarla (el límite es por jugador)|sin error|' || pg_temp.err(v_b, 'public.buy_shop_item(''' || i_dia || '''::uuid)'));
    j := pg_temp.como(v_a, 'public.get_shop()');
    r := r || ('…get_shop marca limite_alcanzado y le quedan 0|limite_alcanzado · 0|' ||
      (select (x ->> 'status') || ' · ' || (x ->> 'user_left') from jsonb_array_elements(j -> 'items') x where (x ->> 'id')::uuid = i_dia));
    -- Límite por semana (jueves a miércoles): 2026-12-16 es miércoles.
    i_semana := pg_temp.articulo('forge_item', 'Una por semana', 10, v_obj, 1, null, true, null, null, null, 1, 'week');
    delete from public.user_items where user_id = v_a;
    perform pg_temp.fecha(date '2026-12-16');
    perform pg_temp.comprar(v_a, i_semana);
    perform pg_temp.fecha(date '2026-12-12');
    r := r || ('Límite de 1 por semana (jueves a miércoles): el sábado 12 es de la misma semana que el miércoles 16 (empezó el jueves 10)|limite_alcanzado|' ||
      pg_temp.err(v_a, 'public.buy_shop_item(''' || i_semana || '''::uuid)'));
    perform pg_temp.fecha(date '2026-12-17');
    r := r || ('…el jueves siguiente (semana nueva) funciona|sin error|' || pg_temp.err(v_a, 'public.buy_shop_item(''' || i_semana || '''::uuid)'));
    -- Límite por ciclo (28 días desde 2027-01-07; hacia atrás el ciclo -1 es del 10 de diciembre al 6 de enero).
    i_ciclo := pg_temp.articulo('shield', 'Uno por ciclo', 10, null, 1, null, true, null, null, null, 1, 'cycle');
    delete from public.user_items where user_id = v_a;
    perform pg_temp.fecha(date '2026-12-20');
    perform pg_temp.comprar(v_a, i_ciclo);
    perform pg_temp.fecha(date '2026-12-31');
    r := r || ('Límite de 1 por ciclo (antes del inicio, ciclo -1 del 10 de dic al 6 de ene): otro día del mismo ciclo falla|limite_alcanzado|' ||
      pg_temp.err(v_a, 'public.buy_shop_item(''' || i_ciclo || '''::uuid)'));
    perform pg_temp.fecha(date '2027-01-06');
    r := r || ('…el último día de ese ciclo (6 de enero) también falla|limite_alcanzado|' || pg_temp.err(v_a, 'public.buy_shop_item(''' || i_ciclo || '''::uuid)'));
    perform pg_temp.fecha(date '2027-01-07');
    delete from public.user_items where user_id = v_a;
    r := r || ('…el 7 de enero empieza el ciclo 0 y funciona|sin error|' || pg_temp.err(v_a, 'public.buy_shop_item(''' || i_ciclo || '''::uuid)'));
    perform pg_temp.fecha(date '2026-12-09');
    delete from public.user_items where user_id = v_a;
    r := r || ('…y el 9 de diciembre (ciclo -2, más atrás) también funciona, sin errores de fechas|sin error|' || pg_temp.err(v_a, 'public.buy_shop_item(''' || i_ciclo || '''::uuid)'));
    -- Para siempre.
    i_siempre := pg_temp.articulo('forge_item', 'Una sola vez', 10, v_obj, 1, null, true, null, null, null, 1, 'forever');
    delete from public.user_items where user_id = v_a;
    perform pg_temp.fecha(date '2026-12-16');
    perform pg_temp.comprar(v_a, i_siempre);
    perform pg_temp.fecha(date '2027-06-30');
    r := r || ('Límite para siempre: meses después sigue contando|limite_alcanzado|' || pg_temp.err(v_a, 'public.buy_shop_item(''' || i_siempre || '''::uuid)'));
    perform pg_temp.fecha(date '2026-12-16');
    -- Los períodos, uno por uno.
    r := r || ('shop_period_range: día, semana (jueves a miércoles) y ciclo (28 días)|[2026-12-16,2026-12-17) · [2026-12-10,2026-12-17) · [2026-12-10,2027-01-07)|' ||
      public.shop_period_range('day', date '2026-12-16')::text || ' · ' || public.shop_period_range('week', date '2026-12-16')::text || ' · ' || public.shop_period_range('cycle', date '2026-12-16')::text);
    r := r || ('shop_period_range del 6 de enero (último día del ciclo -1) y del 7 (primero del ciclo 0)|[2026-12-10,2027-01-07) · [2027-01-07,2027-02-04)|' ||
      public.shop_period_range('cycle', date '2027-01-06')::text || ' · ' || public.shop_period_range('cycle', date '2027-01-07')::text);
    r := r || ('Un ciclo siempre mide 28 días, también hacia atrás (40 ciclos antes del inicio)|28|' ||
      (upper(public.shop_period_range('cycle', date '2027-01-07' - 40 * 28 - 5)) - lower(public.shop_period_range('cycle', date '2027-01-07' - 40 * 28 - 5)))::text);
    r := r || ('El período «temporada» se rechaza|Disponible cuando existan las temporadas|' || pg_temp.err_servicio('public.shop_period_range(''season'', current_date)'));
    insert into public.shop_items (kind, title, price, active, per_user_limit, per_user_period) values ('shield', 'Con temporada', 10, true, 1, 'season') returning id into i_temp;
    r := r || ('Un artículo con límite de temporada (insertado directo) no se puede comprar|Disponible cuando existan las temporadas|' || pg_temp.err(v_a, 'public.buy_shop_item(''' || i_temp || '''::uuid)'));
    j := pg_temp.como(v_a, 'public.get_shop()');
    r := r || ('…y get_shop no lo muestra|0|' || (select count(*) from jsonb_array_elements(j -> 'items') x where (x ->> 'id')::uuid = i_temp));
    r := r || ('Crear un artículo con período de temporada desde el admin se rechaza|Disponible cuando existan las temporadas|' ||
      pg_temp.err_servicio('pg_temp.articulo(''shield'', ''x'', 10, null, 1, null, true, null, null, null, 1, ''season'')'));
    delete from public.shop_items where id = i_temp;

    -- ===== 7. Lo que ve cada quien =====
    r := r || ('Un jugador no lee shop_items directo|permission denied for table shop_items|' || pg_temp.err_sentencia(v_a, 'select * from public.shop_items'));
    r := r || ('Un jugador no lee shop_purchases directo|permission denied for table shop_purchases|' || pg_temp.err_sentencia(v_a, 'select * from public.shop_purchases'));
    j := pg_temp.como(v_a, 'public.get_shop()');
    r := r || ('get_shop de una carta misteriosa NO trae la configuración ni los pesos|false · false|' ||
      (select (x ? 'config')::text || ' · ' || (x::text like '%weights%')::text from jsonb_array_elements(j -> 'items') x where (x ->> 'id')::uuid = i_misterio_s1));
    r := r || ('…solo trae estas llaves|description,id,image_url,kind,per_user_limit,per_user_period,price,quantity,skin,status,stock_left,title,user_left|' ||
      (select string_agg(k, ',' order by k) from (select jsonb_object_keys(x) k from jsonb_array_elements(j -> 'items') x where (x ->> 'id')::uuid = i_misterio_s1) q) );
    perform public.grant_item(v_b, 'shield', 2, 'admin_grant', 'tienda-prueba', null);
    j := pg_temp.como(v_b, 'public.get_shop()');
    r := r || ('Las marcas: ok, saldo_insuficiente e inventario_lleno según el jugador|ok · saldo_insuficiente · inventario_lleno|' ||
      (select x ->> 'status' from jsonb_array_elements(j -> 'items') x where (x ->> 'id')::uuid = i_misterio_vacio) || ' · ' ||
      (select x ->> 'status' from jsonb_array_elements(j -> 'items') x where (x ->> 'id')::uuid = i_pack) || ' · ' ||
      (select x ->> 'status' from jsonb_array_elements(j -> 'items') x where (x ->> 'id')::uuid = i_escudo));
    r := r || ('Un sobre trae su imagen (la del tipo de sobre o la general) y su piel|normal|' ||
      (select x ->> 'skin' from jsonb_array_elements(j -> 'items') x where (x ->> 'id')::uuid = i_pack));
    r := r || ('get_shop trae el saldo del jugador|' || pg_temp.saldo(v_b) || '|' || (j ->> 'balance'));
    -- Legendaria (insertada directo) y una skin cuyo cosmético no existe: no se muestran ni se compran. (Las skins y
    -- los dorsos de verdad se prueban en prueba_cosmeticos.sql.)
    insert into public.shop_items (kind, title, price, ref_id, active) values ('legendary', 'Legendaria', 500, c1l, true) returning id into i_leg;
    insert into public.shop_items (kind, title, price, ref_id, active) values ('skin', 'Skin', 500, gen_random_uuid(), true) returning id into i_skin;
    j := pg_temp.como(v_a, 'public.get_shop()');
    r := r || ('get_shop no muestra la legendaria ni la skin|0|' || (select count(*) from jsonb_array_elements(j -> 'items') x where (x ->> 'id')::uuid in (i_leg, i_skin)));
    r := r || ('Comprar una skin cuyo cosmético no existe se rechaza con un error claro|Ese artículo no está disponible.|' || pg_temp.err(v_a, 'public.buy_shop_item(''' || i_skin || '''::uuid)'));
    delete from public.shop_items where id in (i_leg, i_skin);

    -- ===== 8. El admin =====
    r := r || ('Crear una legendaria desde el admin hoy se rechaza|La legendaria del ciclo se crea desde su propia pestaña (llega después).|' ||
      pg_temp.err_servicio('pg_temp.articulo(''legendary'', ''x'', 10, ''' || c1l || '''::uuid)'));
    r := r || ('Una skin desde el admin se rechaza|Disponible cuando existan los cosméticos.|' || pg_temp.err_servicio('pg_temp.articulo(''skin'', ''x'', 10)'));
    r := r || ('Un precio de 0 se rechaza|El precio tiene que ser de 1 moneda o más.|' || pg_temp.err_servicio('pg_temp.articulo(''shield'', ''x'', 0)'));
    r := r || ('La carta misteriosa con peso de legendaria se acepta (decisión del admin)|sin error|' ||
      pg_temp.err_servicio('pg_temp.articulo(''random_card'', ''x'', 10, null, 1, ''{"weights": {"comun": 5, "legendaria": 1}}''::jsonb, false)'));
    r := r || ('…con un peso negativo|Los pesos de la carta misteriosa tienen que ser números de 0 o más.|' ||
      pg_temp.err_servicio('pg_temp.articulo(''random_card'', ''x'', 10, null, 1, ''{"weights": {"comun": -5}}''::jsonb)'));
    r := r || ('…sin ninguna rareza con peso|Al menos una rareza de la carta misteriosa tiene que tener peso.|' ||
      pg_temp.err_servicio('pg_temp.articulo(''random_card'', ''x'', 10, null, 1, ''{"weights": {"comun": 0}}''::jsonb)'));
    r := r || ('…con una expansión que no existe|Una de las expansiones elegidas no existe.|' ||
      pg_temp.err_servicio('pg_temp.articulo(''random_card'', ''x'', 10, null, 1, jsonb_build_object(''weights'', ''{"comun": 5}''::jsonb, ''set_ids'', jsonb_build_array(gen_random_uuid())))'));
    r := r || ('…con una rareza inventada|La rareza «mitica» no existe (usa comun, rara, epica o legendaria).|' ||
      pg_temp.err_servicio('pg_temp.articulo(''random_card'', ''x'', 10, null, 1, ''{"weights": {"mitica": 5}}''::jsonb)'));
    r := r || ('…sin pesos|La carta misteriosa necesita pesos por rareza.|' || pg_temp.err_servicio('pg_temp.articulo(''random_card'', ''x'', 10)'));
    r := r || ('Un sobre que no existe se rechaza|Elige un tipo de sobre que exista.|' || pg_temp.err_servicio('pg_temp.articulo(''pack'', ''x'', 10, gen_random_uuid())'));
    r := r || ('Un escudo con un elemento asociado se rechaza|Este tipo de artículo no lleva un elemento asociado.|' || pg_temp.err_servicio('pg_temp.articulo(''shield'', ''x'', 10, gen_random_uuid())'));
    r := r || ('Un límite sin período se rechaza|El límite por jugador necesita un número de 1 o más y un período.|' || pg_temp.err_servicio('pg_temp.articulo(''shield'', ''x'', 10, null, 1, null, true, null, null, null, 1, null)'));
    r := r || ('Una ventana con el fin antes del inicio se rechaza|La fecha de fin tiene que ser posterior a la de inicio.|' ||
      pg_temp.err_servicio('pg_temp.articulo(''shield'', ''x'', 10, null, 1, null, true, public.game_now(), public.game_now() - interval ''1 day'')'));
    r := r || ('Un título vacío se rechaza|El título es obligatorio y puede tener hasta 80 letras.|' || pg_temp.err_servicio('pg_temp.articulo(''shield'', ''   '', 10)'));
    r := r || ('Bajar el stock por debajo de lo vendido se rechaza|El stock no puede ser menor que lo ya vendido (1).|' ||
      pg_temp.err_servicio('public.admin_upsert_shop_item(''' || i_stock || '''::uuid, ''random_card'', ''Último'', null, null, null, 1, ''{"weights": {"comun": 1}}''::jsonb, 7, true, null, null, 0, null, null, 0)'));
    r := r || ('Cambiar el tipo de un artículo se rechaza|El tipo de un artículo no se puede cambiar: crea uno nuevo.|' ||
      pg_temp.err_servicio('public.admin_upsert_shop_item(''' || i_escudo || '''::uuid, ''forge_item'', ''x'', null, null, ''' || v_obj || '''::uuid, 1, null, 7, true, null, null, null, null, null, 0)'));
    r := r || ('La «forja extra» ya no se puede crear|El tipo de artículo no es válido.|' || pg_temp.err_servicio('pg_temp.articulo(''forge_token'', ''x'', 10)'));
    j := public.admin_upsert_shop_item(i_escudo, 'shield', 'Escudo editado', 'Cubre un día', null, null, 1, null, 35, true, null, null, null, null, null, 5);
    r := r || ('Editar un artículo cambia sus datos (título, precio, orden)|Escudo editado · 35 · 5|' || (j ->> 'title') || ' · ' || (j ->> 'price') || ' · ' || (j ->> 'sort_order'));
    -- Borrar o desactivar.
    i_borrable := pg_temp.articulo('shield', 'Sin compras', 10);
    j := public.admin_delete_shop_item(i_borrable);
    r := r || ('Borrar un artículo sin compras lo borra|deleted · 0|' || (j ->> 'action') || ' · ' || (select count(*) from public.shop_items where id = i_borrable));
    j := public.admin_delete_shop_item(i_escudo);
    r := r || ('Borrar un artículo con compras lo DESACTIVA (el historial no se pierde)|deactivated · false · sí|' ||
      (j ->> 'action') || ' · ' || (select active::text from public.shop_items where id = i_escudo) || ' · ' ||
      case when exists (select 1 from public.shop_purchases where item_id = i_escudo) then 'sí' else 'no' end);
    begin delete from public.shop_items where id = i_escudo; v_txt := 'borró'; exception when foreign_key_violation then v_txt := 'rechazado'; end;
    r := r || ('…la llave es ON DELETE RESTRICT y borrar directo falla|rechazado|' || v_txt);
    update public.shop_items set active = true where id = i_escudo;
    -- El panel de equilibrio.
    update public.shop_items set active = false where kind in ('random_card', 'forge_item');
    j := public.admin_economy_check();
    r := r || ('Equilibrio sin nada que avisar: todo bien (y la línea informativa del ciclo perfecto)|ok · 1 · 1|' || (j -> 0 ->> 'level') || ' · ' ||
      (select count(*) from jsonb_array_elements(j) x where x ->> 'level' <> 'info') || ' · ' ||
      (select count(*) from jsonb_array_elements(j) x where x ->> 'code' = 'ciclo_perfecto'));
    i_misterio_s1 := pg_temp.articulo('random_card', 'Misteriosa barata', 1, null, 1, '{"weights": {"comun": 1}}'::jsonb);
    j := public.admin_economy_check();
    r := r || ('Una carta misteriosa de 1 moneda (el consuelo de una común es 1): advertencia|1 · warning|' ||
      (select count(*) from jsonb_array_elements(j) x where x ->> 'code' = 'random_card_barata') || ' · ' || (j -> 0 ->> 'level'));
    update public.shop_items set price = 2 where id = i_misterio_s1;
    j := public.admin_economy_check();
    r := r || ('…a 2 monedas ya no avisa|ok|' || (j -> 0 ->> 'level'));
    -- Un artículo que vende un objeto retirado: los jugadores no lo ven y el panel lo avisa.
    i_ficha := pg_temp.articulo('forge_item', 'Objeto en venta', 48, v_obj);
    update public.item_catalog set is_active = false where item_key = 'forge_item:' || v_obj;
    j := public.admin_economy_check();
    r := r || ('Un artículo activo de un objeto retirado: advertencia|1|' || (select count(*) from jsonb_array_elements(j) x where x ->> 'code' = 'objeto_forja_inactivo' and x ->> 'item_id' = i_ficha::text));
    r := r || ('…y la tienda no lo muestra|0|' || (select count(*) from jsonb_array_elements(pg_temp.como(v_a, 'public.get_shop()') -> 'items') x where (x ->> 'id')::uuid = i_ficha));
    r := r || ('…y comprarlo se rechaza sin cobrar|Ese artículo no está disponible. · ' || pg_temp.saldo(v_a) || '|' || pg_temp.err(v_a, 'public.buy_shop_item(''' || i_ficha || '''::uuid)') || ' · ' || pg_temp.saldo(v_a));
    update public.item_catalog set is_active = true where item_key = 'forge_item:' || v_obj;
    j := public.admin_economy_check();
    r := r || ('…con el objeto activo ya no avisa|ok|' || (j -> 0 ->> 'level'));
    r := r || ('El resumen del admin trae artículos, compras por tipo y los últimos 7 días|sí|' ||
      case when jsonb_array_length(public.admin_shop_overview() -> 'items') > 5 and jsonb_array_length(public.admin_shop_overview() -> 'days') = 7
                and jsonb_array_length(public.admin_shop_overview() -> 'by_kind') > 0 then 'sí' else 'no' end);
    r := r || ('…y cuenta las compras y las monedas de un artículo (el sobre normal: 3 compras, 150 monedas)|3 · 150|' ||
      (select (x ->> 'purchases') || ' · ' || (x ->> 'coins') from jsonb_array_elements(public.admin_shop_overview() -> 'items') x where (x ->> 'id')::uuid = i_pack));

    -- ===== 9. Baneo, permisos y bloqueos =====
    update public.profiles set banned_until = now() + interval '30 days' where id = v_c;
    j := pg_temp.comprar(v_c, i_dia);
    r := r || ('Un jugador baneado no puede comprar|Tu cuenta está inhabilitada temporalmente y no puede hacer compras.|' || coalesce(j ->> '__error', 'sin error'));
    r := r || ('…y no se le cobró nada|1000|' || pg_temp.saldo(v_c));
    perform set_config('request.jwt.claim.sub', '', true);
    perform set_config('request.jwt.claims', '', true);
    r := r || ('Sin sesión (auth.uid() nulo) no se puede comprar|Necesitas iniciar sesión.|' || pg_temp.err_servicio('public.buy_shop_item(''' || i_dia || '''::uuid)'));
    r := r || ('anon no ejecuta ninguna de las 9 funciones nuevas|0|' || (select count(*) from unnest(array[
      'public.shop_period_range(text, date)', 'public.shop_item_status(public.shop_items, uuid, date, integer)', 'public.draw_shop_random_card(uuid, jsonb)',
      'public.get_shop()', 'public.buy_shop_item(uuid)',
      'public.admin_upsert_shop_item(uuid, text, text, text, text, uuid, integer, jsonb, integer, boolean, timestamptz, timestamptz, integer, integer, text, integer)',
      'public.admin_delete_shop_item(uuid)', 'public.admin_shop_overview()', 'public.admin_economy_check()']) f where has_function_privilege('anon', f, 'execute')));
    r := r || ('authenticated ejecuta solo get_shop y buy_shop_item|2|' || (select count(*) from unnest(array[
      'public.shop_period_range(text, date)', 'public.shop_item_status(public.shop_items, uuid, date, integer)', 'public.draw_shop_random_card(uuid, jsonb)',
      'public.get_shop()', 'public.buy_shop_item(uuid)',
      'public.admin_upsert_shop_item(uuid, text, text, text, text, uuid, integer, jsonb, integer, boolean, timestamptz, timestamptz, integer, integer, text, integer)',
      'public.admin_delete_shop_item(uuid)', 'public.admin_shop_overview()', 'public.admin_economy_check()']) f where has_function_privilege('authenticated', f, 'execute')));
    r := r || ('service_role ejecuta las 9|9|' || (select count(*) from unnest(array[
      'public.shop_period_range(text, date)', 'public.shop_item_status(public.shop_items, uuid, date, integer)', 'public.draw_shop_random_card(uuid, jsonb)',
      'public.get_shop()', 'public.buy_shop_item(uuid)',
      'public.admin_upsert_shop_item(uuid, text, text, text, text, uuid, integer, jsonb, integer, boolean, timestamptz, timestamptz, integer, integer, text, integer)',
      'public.admin_delete_shop_item(uuid)', 'public.admin_shop_overview()', 'public.admin_economy_check()']) f where has_function_privilege('service_role', f, 'execute')));
    r := r || ('PUBLIC no tiene EXECUTE en ninguna, y las 9 son SECURITY DEFINER|0 · 9|' ||
      (select count(*) from pg_proc p cross join lateral aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
       where p.pronamespace = 'public'::regnamespace
         and p.proname in ('shop_period_range', 'shop_item_status', 'draw_shop_random_card', 'get_shop', 'buy_shop_item',
                           'admin_upsert_shop_item', 'admin_delete_shop_item', 'admin_shop_overview', 'admin_economy_check')
         and a.grantee = 0 and a.privilege_type = 'EXECUTE') || ' · ' ||
      (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and prosecdef
         and proname in ('shop_period_range', 'shop_item_status', 'draw_shop_random_card', 'get_shop', 'buy_shop_item',
                         'admin_upsert_shop_item', 'admin_delete_shop_item', 'admin_shop_overview', 'admin_economy_check')));
    r := r || ('RLS activado en las 2 tablas, sin acceso para anon ni authenticated|2 · 0|' ||
      (select count(*) from pg_class where relrowsecurity and oid in ('public.shop_items'::regclass, 'public.shop_purchases'::regclass)) || ' · ' ||
      (select count(*) from unnest(array['shop_items', 'shop_purchases']) t where has_table_privilege('anon', 'public.' || t, 'select') or has_table_privilege('authenticated', 'public.' || t, 'select')));
    r := r || ('shop_purchases.user_id es ON DELETE CASCADE y item_id es RESTRICT|c · r|' ||
      (select string_agg(confdeltype::text, ' · ' order by a.attname desc)
       from pg_constraint c join pg_attribute a on a.attrelid = c.conrelid and a.attnum = any (c.conkey)
       where c.conrelid = 'public.shop_purchases'::regclass and c.contype = 'f' and a.attname in ('user_id', 'item_id')));
    -- El orden de bloqueos de la compra: candados por jugador, luego la fila del artículo, luego el saldo.
    v_desc := pg_get_functiondef('public.buy_shop_item(uuid)'::regprocedure);
    r := r || ('El orden de bloqueos de la compra: candados por jugador (forge y shield) → fila del artículo → cobro|sí|' ||
      case when position('hashtextextended(''forge:''' in v_desc) > 0
                and position('hashtextextended(''forge:''' in v_desc) < position('hashtextextended(''shield:''' in v_desc)
                and position('hashtextextended(''shield:''' in v_desc) < position('from public.shop_items where id = p_item_id for update' in v_desc)
                and position('from public.shop_items where id = p_item_id for update' in v_desc) < position('public.spend_coins' in v_desc)
           then 'sí' else 'no' end);
    r := r || ('Los mismos candados que usan la forja y el escudo automático (la misma clave)|sí|' ||
      case when pg_get_functiondef('public.forge_cards(jsonb, uuid)'::regprocedure) like '%hashtextextended(''forge:''%'
                and pg_get_functiondef('public.apply_auto_shields(uuid)'::regprocedure) like '%hashtextextended(''shield:''%' then 'sí' else 'no' end);
    r := r || ('Ninguna otra función toca shop_items (solo las de la tienda, las de la legendaria, las de los cosméticos el premio por defecto de las temporadas y el reinicio de la beta)|0|' ||
      (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace
         and p.proname not in ('shop_item_status', 'get_shop', 'buy_shop_item', 'admin_upsert_shop_item', 'admin_delete_shop_item',
                               'admin_shop_overview', 'admin_economy_check', 'shop_period_range', 'draw_shop_random_card',
                               'legendary_state', 'admin_list_legendary_cycles', 'admin_set_legendary_cycle',
                               'draw_default_season_prize_card',
                               'forge_pool_cards',  -- la forja no puede dar la legendaria de un ciclo de la tienda
                               'admin_upsert_cosmetic', 'admin_set_cosmetic_active', 'admin_delete_cosmetic',
                               'admin_list_cosmetics', 'admin_set_legendary_extra', 'admin_set_legendary_pack',
                               'beta_reward_run')  -- el reinicio de la beta pone el stock vendido en 0
         and pg_get_functiondef(p.oid) like '%shop_items%'));

    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;
      end if;
  end;

  -- No quedó nada.
  r := r || ('Sin datos: cuentas de prueba que quedaron|0|' || (select count(*) from auth.users where email like 'tienda-%@example.invalid'));
  r := r || ('Sin datos: cartas, expansiones y sobres de prueba que quedaron|0|' ||
    ((select count(*) from public.cards where slug like 'ti-' || v_s || '%') + (select count(*) from public.card_sets where slug like 'tienda-%-' || v_s) +
     (select count(*) from public.pack_types where name like '%' || v_s)));
  r := r || ('Sin datos: artículos y compras de prueba que quedaron|0|' ||
    ((select count(*) from public.shop_purchases where user_id in (v_a, v_b, v_c, v_p)) + (select count(*) from public.shop_items where title in ('Escudo', 'Misteriosa S1', 'Misteriosa S2'))));
  r := r || ('Sin datos: monedas, cartas e inventario de las cuentas de prueba|0|' ||
    ((select count(*) from public.coin_ledger where user_id in (v_a, v_b, v_c, v_p)) + (select count(*) from public.user_cards where user_id in (v_a, v_b, v_c, v_p)) +
     (select count(*) from public.user_items where user_id in (v_a, v_b, v_c, v_p))));
  r := r || ('El reloj de pruebas quedó como estaba|' || v_clock_antes || '|' || (select allow_test_clock::text || '/' || test_clock_offset_minutes::text from public.game_settings where id = true));
  r := r || ('Las cartas activas siguen siendo las mismas|' || v_activas_antes || '|' || (select count(*) from public.cards where is_active));
  r := r || ('legendary_cycle_start quedó como estaba (2027-01-07)|2027-01-07|' || (select legendary_cycle_start::text from public.game_settings where id = true));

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

select * from pg_temp.prueba_tienda();
