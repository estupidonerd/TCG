-- ============================================================================
-- PRUEBA: la tienda, DÍA 2: la legendaria por ciclos (migración 20261024000000_shop_legendary).
-- Para el SQL Editor de PRUEBAS. NO DEJA DATOS: todo corre dentro de un bloque que siempre se deshace
-- (rollback interno provocado a propósito). Crea cuentas de mentira, cartas de mentira y los artículos
-- de la legendaria dentro de ese bloque, apaga las demás cartas y expansiones, mueve el reloj de
-- pruebas solo ahí dentro y simula a los jugadores con el rol `authenticated`.
--
--   1. Los ciclos: siempre de jueves 00:00 a miércoles 23:59:59 (Colombia), de 28 días, hacia delante
--      y hacia atrás del inicio; la numeración; el ciclo que cambia justo a la medianoche.
--   2. La legendaria de un ciclo: crear, leer (get_my_legendary, get_shop), comprar una sola vez por
--      ciclo, no comprarla si ya se tiene la carta (por un sobre) ni dos veces (aunque se haya cambiado
--      la carta de manos), y que el cobro se revierta si falla la entrega.
--   3. Cambiar la carta: bloqueado tras la primera compra (también quitarla); el precio y la imagen sí.
--   4. Un ciclo sin carta; la carta que deja de estar visible; el ciclo que termina y el siguiente.
--   5. El equilibrio: la cifra del ciclo perfecto (2000), el cociente y los avisos de ventana.
--   6b. El sobre de la compra (2.26): imagen y piel del ciclo (cadena ciclo, base de ajustes, degradado), cambiarlos con
--       compras, que no se anuncia antes de comprar, validaciones y permisos.
--   6. Permisos, bloqueos y que no queda ningún dato.
--
-- NO prueba dos compras simultáneas: eso lo cubre supabase/pruebas/prueba_concurrencia_legendaria.mjs.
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

-- Pone el reloj de pruebas en un instante exacto (precisión de un minuto).
create or replace function pg_temp.reloj(p_ts timestamptz)
returns void
language plpgsql
as $$
begin
  update public.game_settings set allow_test_clock = true, test_clock_offset_minutes = 0;
  update public.game_settings set test_clock_offset_minutes = round(extract(epoch from (p_ts - now())) / 60)::integer;
end;
$$;

-- Las 12:00 (hora de Colombia) de un día.
create or replace function pg_temp.fecha(p_dia date)
returns void
language sql
as $$
  select pg_temp.reloj((p_dia + time '12:00')::timestamp at time zone 'America/Bogota');
$$;

create or replace function pg_temp.comprar(p_uid uuid, p_item uuid)
returns jsonb
language sql
as $$
  select pg_temp.como(p_uid, 'public.buy_shop_item(''' || p_item || '''::uuid)');
$$;

create or replace function pg_temp.saldo(p_uid uuid)
returns integer
language sql
as $$
  select coalesce((select balance from public.user_wallets where user_id = p_uid), 0);
$$;

-- La fila de un ciclo (admin_list_legendary_cycles).
create or replace function pg_temp.ciclo(p_n integer)
returns jsonb
language sql
as $$
  select public.admin_list_legendary_cycles(p_n, 1) -> 'cycles' -> 0;
$$;

create or replace function pg_temp.prueba_legendaria()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $$
declare
  v_a uuid := gen_random_uuid();   -- rico
  v_b uuid := gen_random_uuid();   -- poco saldo
  v_c uuid := gen_random_uuid();   -- ya tiene la carta de un sobre
  v_d uuid := gen_random_uuid();   -- baneado
  v_s1 uuid;
  v_s text := substr(md5(random()::text), 1, 6);
  l1 uuid := gen_random_uuid();    -- legendaria
  l2 uuid := gen_random_uuid();    -- otra legendaria
  l3 uuid := gen_random_uuid();    -- otra más
  cv uuid := gen_random_uuid();    -- variante
  ch uuid := gen_random_uuid();    -- oculta
  cc uuid := gen_random_uuid();    -- común (base de la variante)
  j jsonb;
  j2 jsonb;
  v_item1 uuid;
  v_item2 uuid;
  v_item3 uuid;
  v_antes integer;
  v_txt text;
  v_url text;
  v_def text;
  r text[] := '{}';
  v_clock_antes text;
  v_start_antes text;
  v_activas_antes integer;
  v_leg_antes integer;
begin
  select id into v_s1 from public.card_sets where is_active order by id limit 1;
  if v_s1 is null then
    select id into v_s1 from public.card_sets order by id limit 1;
  end if;
  if v_s1 is null then
    raise exception 'Hace falta al menos una expansión en Pruebas.';
  end if;
  select allow_test_clock::text || '/' || test_clock_offset_minutes::text, legendary_cycle_start::text
    into v_clock_antes, v_start_antes from public.game_settings where id = true;
  select count(*) into v_activas_antes from public.cards where is_active;
  -- Los artículos de legendaria que ya había (por ejemplo, los que se crearon a mano en la pantalla del admin).
  select count(*) into v_leg_antes from public.shop_items where kind = 'legendary';

  begin
    -- ===== Datos conocidos (todo se deshace al final) =====
    insert into auth.users (id, email, raw_user_meta_data) values
      (v_a, 'leg-a-' || v_a || '@prueba.local', '{"full_name":"Leg A"}'),
      (v_b, 'leg-b-' || v_b || '@prueba.local', '{"full_name":"Leg B"}'),
      (v_c, 'leg-c-' || v_c || '@prueba.local', '{"full_name":"Leg C"}'),
      (v_d, 'leg-d-' || v_d || '@prueba.local', '{"full_name":"Leg D"}');
    update public.card_sets set is_active = false where id <> v_s1;
    update public.card_sets set is_active = true where id = v_s1;
    update public.cards set is_active = false;
    insert into public.cards (id, set_id, slug, name, rarity, power, sort_order, is_active) values
      (l1, v_s1, 'lg-' || v_s || '-l1', 'LG ' || v_s || ' Legendaria Uno', 'legendaria', 1, 99500, true),
      (l2, v_s1, 'lg-' || v_s || '-l2', 'LG ' || v_s || ' Legendaria Dos', 'legendaria', 1, 99501, true),
      (l3, v_s1, 'lg-' || v_s || '-l3', 'LG ' || v_s || ' Legendaria Tres', 'legendaria', 1, 99502, true),
      (cc, v_s1, 'lg-' || v_s || '-cc', 'LG ' || v_s || ' Común', 'comun', 1, 99503, true),
      (ch, v_s1, 'lg-' || v_s || '-ch', 'LG ' || v_s || ' Oculta', 'legendaria', 1, 99504, false);
    insert into public.cards (id, set_id, slug, name, rarity, power, sort_order, is_active, variant_of) values
      (cv, v_s1, 'lg-' || v_s || '-cv', 'LG ' || v_s || ' Variante', 'rara', 1, 99505, true, cc);
    update public.game_settings
    set allow_test_clock = true, test_clock_offset_minutes = 0, legendary_cycle_start = date '2027-01-07',
        daily_question_count = 3, daily_coins_per_correct = 10, daily_perfect_bonus = 20, weekly_streak_bonus_credits = 150;
    delete from public.shop_purchases;
    delete from public.shop_items;
    perform pg_temp.fecha(date '2027-01-07');
    perform public.grant_coins(v_a, 100000, 'admin_gift', 'prueba', 'a', 'leg-a');
    perform public.grant_coins(v_b, 100, 'admin_gift', 'prueba', 'b', 'leg-b');
    perform public.grant_coins(v_c, 5000, 'admin_gift', 'prueba', 'c', 'leg-c');
    perform public.grant_coins(v_d, 5000, 'admin_gift', 'prueba', 'd', 'leg-d');
    perform public.increase_user_card(v_c, l1, 1);

    -- ===== 1. Los ciclos =====
    j := public.admin_list_legendary_cycles(1, 13);
    r := r || ('El listado trae 13 ciclos, del 1 al 13, y el ciclo actual es el 1|13 · 1 · 13 · 1|' ||
      jsonb_array_length(j -> 'cycles') || ' · ' || (j -> 'cycles' -> 0 ->> 'cycle_number') || ' · ' ||
      (j -> 'cycles' -> 12 ->> 'cycle_number') || ' · ' || (j ->> 'current_cycle'));
    r := r || ('El ciclo 1 va del jueves 7 de enero al miércoles 3 de febrero de 2027|2027-01-07 · 2027-02-03|' ||
      (j -> 'cycles' -> 0 ->> 'starts_day') || ' · ' || (j -> 'cycles' -> 0 ->> 'ends_day'));
    r := r || ('Los 13 ciclos empiezan siempre un jueves a las 00:00 de Colombia y terminan un miércoles|13 · 13|' ||
      (select count(*) from jsonb_array_elements(j -> 'cycles') x
        where extract(isodow from ((x ->> 'starts_at')::timestamptz at time zone 'America/Bogota')) = 4
          and ((x ->> 'starts_at')::timestamptz at time zone 'America/Bogota')::time = time '00:00') || ' · ' ||
      (select count(*) from jsonb_array_elements(j -> 'cycles') x where extract(isodow from (x ->> 'ends_day')::date) = 3));
    r := r || ('Los 13 ciclos duran exactamente 28 días y cada uno empieza donde termina el anterior|13 · 12|' ||
      (select count(*) from jsonb_array_elements(j -> 'cycles') x where (x ->> 'ends_at')::timestamptz - (x ->> 'starts_at')::timestamptz = interval '28 days') || ' · ' ||
      (select count(*) from jsonb_array_elements(j -> 'cycles') with ordinality a(x, o)
         join jsonb_array_elements(j -> 'cycles') with ordinality b(y, p) on p = o + 1
        where (a.x ->> 'ends_at') = (b.y ->> 'starts_at')));
    j2 := public.admin_list_legendary_cycles(-5, 8);
    r := r || ('Hacia atrás del inicio también: 8 ciclos del -5 al 2, de jueves a miércoles y de 28 días|8 · 8 · 8 · 2026-12-10|' ||
      jsonb_array_length(j2 -> 'cycles') || ' · ' ||
      (select count(*) from jsonb_array_elements(j2 -> 'cycles') x where extract(isodow from (x ->> 'starts_day')::date) = 4 and extract(isodow from (x ->> 'ends_day')::date) = 3) || ' · ' ||
      (select count(*) from jsonb_array_elements(j2 -> 'cycles') x where (x ->> 'ends_at')::timestamptz - (x ->> 'starts_at')::timestamptz = interval '28 days') || ' · ' ||
      (pg_temp.ciclo(0) ->> 'starts_day'));
    r := r || ('El ciclo 0 termina el miércoles 6 de enero, justo antes del ciclo 1|2027-01-06|' || (pg_temp.ciclo(0) ->> 'ends_day'));
    r := r || ('Sin carta puesta: todos los ciclos salen «sin carta», con 0 compras, precio 2000 y el extra vacío|13 · 0 · 13|' ||
      (select count(*) from jsonb_array_elements(j -> 'cycles') x where x ->> 'status' = 'sin carta') || ' · ' ||
      (select coalesce(sum((x ->> 'purchases')::integer), 0) from jsonb_array_elements(j -> 'cycles') x) || ' · ' ||
      (select count(*) from jsonb_array_elements(j -> 'cycles') x where (x ->> 'price')::integer = 2000 and (x -> 'extra') = 'null'::jsonb));
    r := r || ('Con p_from nulo el listado empieza en el ciclo actual|1|' || (public.admin_list_legendary_cycles(null, 3) -> 'cycles' -> 0 ->> 'cycle_number'));
    r := r || ('Pedir 0 o 61 ciclos se rechaza|Se pueden pedir de 1 a 60 ciclos. · Se pueden pedir de 1 a 60 ciclos.|' ||
      pg_temp.err_servicio('public.admin_list_legendary_cycles(1, 0)') || ' · ' || pg_temp.err_servicio('public.admin_list_legendary_cycles(1, 61)'));
    -- El ciclo que cambia justo a la medianoche de Colombia.
    perform pg_temp.reloj(timestamptz '2027-02-04 04:58:00+00');
    r := r || ('A las 23:58 del miércoles 3 de febrero (Colombia) todavía es el ciclo 1|1|' || (public.admin_list_legendary_cycles(null, 1) ->> 'current_cycle'));
    perform pg_temp.reloj(timestamptz '2027-02-04 05:02:00+00');
    r := r || ('A las 00:02 del jueves 4 de febrero ya es el ciclo 2|2|' || (public.admin_list_legendary_cycles(null, 1) ->> 'current_cycle'));
    perform pg_temp.fecha(date '2027-01-06');
    r := r || ('Con el reloj el 6 de enero (antes del inicio) el ciclo actual es el 0|0|' || (public.admin_list_legendary_cycles(null, 1) ->> 'current_cycle'));
    perform pg_temp.fecha(date '2026-12-09');
    r := r || ('…y el 9 de diciembre es el ciclo -1, sin errores|-1|' || (public.admin_list_legendary_cycles(null, 1) ->> 'current_cycle'));
    perform pg_temp.fecha(date '2027-01-07');

    r := r || ('Sin ninguna legendaria puesta, la subpestaña dice «Muy pronto» (any_cycle falso) y el estado es sin_legendaria|false · sin_legendaria|' ||
      (pg_temp.como(v_a, 'public.get_my_legendary()') ->> 'any_cycle') || ' · ' || (pg_temp.como(v_a, 'public.get_my_legendary()') ->> 'status'));

    -- ===== 2. Poner la legendaria del ciclo 1 y leerla =====
    j := public.admin_set_legendary_cycle(1, l1, 2000, null);
    select id into v_item1 from public.shop_items where kind = 'legendary';
    r := r || ('Poner la legendaria del ciclo 1: queda «activa», con su carta y su precio|activa · 2000 · Legendaria Uno|' ||
      (j ->> 'status') || ' · ' || (j ->> 'price') || ' · ' || replace(j #>> '{card,name}', 'LG ' || v_s || ' ', ''));
    r := r || ('El artículo sale con límite 1 por ciclo, ventana calculada y un solo artículo|1 · cycle · 2027-01-07 05:00 · 2027-02-04 05:00 · 1|' ||
      (select per_user_limit || ' · ' || per_user_period || ' · ' || to_char(starts_at at time zone 'UTC', 'YYYY-MM-DD HH24:MI') || ' · ' ||
              to_char(ends_at at time zone 'UTC', 'YYYY-MM-DD HH24:MI') || ' · ' || (select count(*) from public.shop_items where kind = 'legendary')
       from public.shop_items where id = v_item1));
    perform public.admin_set_legendary_cycle(1, l1, 2000, null);
    r := r || ('Guardar el mismo ciclo otra vez no crea un segundo artículo|1|' || (select count(*) from public.shop_items where kind = 'legendary'));

    j := pg_temp.como(v_a, 'public.get_my_legendary()');
    r := r || ('get_my_legendary (jugador con saldo): ok, ciclo 1, precio 2000, no le falta nada|ok · 1 · 2000 · 0|' ||
      (j ->> 'status') || ' · ' || (j ->> 'cycle_number') || ' · ' || (j ->> 'price') || ' · ' || (j ->> 'missing'));
    r := r || ('…trae la carta (arte y nombre aunque no la tenga, con quantity 0), el saldo y cuándo termina el ciclo|Legendaria Uno · 0 · 100000 · 2027-02-04T05:00:00+00:00|' ||
      replace(j #>> '{card,name}', 'LG ' || v_s || ' ', '') || ' · ' || (j #>> '{card,quantity}') || ' · ' || (j ->> 'balance') || ' · ' || (j ->> 'ends_at'));
    r := r || ('…y los segundos que faltan, calculados por la base con la hora del juego (28 días menos medio día, con un minuto de margen)|sí|' ||
      case when abs((j ->> 'seconds_left')::integer - 2376000) <= 90 then 'sí' else 'no (' || (j ->> 'seconds_left') || ')' end);
    r := r || ('…y trae el extra vacío (lo llena 2.10), el artículo para comprar y any_cycle verdadero|null · sí · true|' || coalesce(j ->> 'extra', 'null') || ' · ' ||
      case when (j ->> 'item_id')::uuid = v_item1 then 'sí' else 'no' end || ' · ' || (j ->> 'any_cycle'));
    j := pg_temp.como(v_b, 'public.get_my_legendary()');
    r := r || ('Con 100 monedas: saldo_insuficiente y le faltan 1900|saldo_insuficiente · 1900|' || (j ->> 'status') || ' · ' || (j ->> 'missing'));
    j := pg_temp.como(v_c, 'public.get_my_legendary()');
    r := r || ('Quien ya tiene la carta (por un sobre) NO está bloqueado: el estado es ok y se ve que ya tiene 1 copia|ok · 1|' || (j ->> 'status') || ' · ' || (j #>> '{card,quantity}'));
    j := pg_temp.como(v_a, 'public.get_shop()');
    r := r || ('get_shop trae el resumen de la legendaria del ciclo (estado, precio, ciclo)|ok · 2000 · 1|' ||
      (j #>> '{legendary,status}') || ' · ' || (j #>> '{legendary,price}') || ' · ' || (j #>> '{legendary,cycle_number}'));
    r := r || ('…y el artículo legendario NO aparece entre los artículos de la tienda|0|' ||
      (select count(*) from jsonb_array_elements(j -> 'items') x where (x ->> 'id')::uuid = v_item1 or x ->> 'kind' = 'legendary'));

    -- ===== 3. Comprar =====
    v_antes := pg_temp.saldo(v_a);
    j := pg_temp.comprar(v_a, v_item1);
    r := r || ('Comprar la legendaria: cobra 2000 una sola vez|sin error · ' || (v_antes - 2000) || '|' || coalesce(j ->> '__error', 'sin error') || ' · ' || pg_temp.saldo(v_a));
    r := r || ('…entrega la carta en el formato de la animación (carta nueva, cantidad 1)|Legendaria Uno · true · 1|' ||
      replace(j #>> '{delivery,card,name}', 'LG ' || v_s || ' ', '') || ' · ' || (j #>> '{delivery,card,is_new}') || ' · ' || (j #>> '{delivery,card,quantity}'));
    r := r || ('…un solo movimiento de monedas de -2000 con el motivo shop_purchase, una compra y una venta|1 · -2000 · 1 · 1|' ||
      (select count(*) || ' · ' || min(amount) from public.coin_ledger where user_id = v_a and reason = 'shop_purchase') || ' · ' ||
      (select count(*) from public.shop_purchases where user_id = v_a and item_id = v_item1) || ' · ' ||
      (select global_sold from public.shop_items where id = v_item1));
    r := r || ('…la carta quedó en su colección|1|' || (select quantity from public.user_cards where user_id = v_a and card_id = l1));
    v_antes := pg_temp.saldo(v_a);
    j := pg_temp.comprar(v_a, v_item1);
    r := r || ('Comprarla otra vez: «ya_la_compraste» y no se cobra|ya_la_compraste · ' || v_antes || '|' || coalesce(j ->> '__error', 'sin error') || ' · ' || pg_temp.saldo(v_a));
    r := r || ('…get_my_legendary también dice ya_la_compraste|ya_la_compraste|' || (pg_temp.como(v_a, 'public.get_my_legendary()') ->> 'status'));
    -- Aunque se haya desecho de la carta, ya la compró en este ciclo.
    delete from public.user_cards where user_id = v_a and card_id = l1;
    j := pg_temp.comprar(v_a, v_item1);
    r := r || ('Aunque ya no tenga la carta, en este ciclo ya la compró: ya_la_compraste y no se cobra|ya_la_compraste · ' || v_antes || '|' || coalesce(j ->> '__error', 'sin error') || ' · ' || pg_temp.saldo(v_a));
    -- Quien ya tiene la carta por un sobre SÍ puede reclamarla (una vez por ciclo): le llega una copia más.
    j := pg_temp.comprar(v_c, v_item1);
    r := r || ('Quien ya tiene la carta por un sobre puede comprarla: cobra 2000 y le llega una copia más (2)|sin error · 3000 · 2 · false|' ||
      coalesce(j ->> '__error', 'sin error') || ' · ' || pg_temp.saldo(v_c) || ' · ' ||
      (select quantity from public.user_cards where user_id = v_c and card_id = l1) || ' · ' || coalesce(j #>> '{delivery,card,is_new}', 'nada'));
    r := r || ('…y también una sola vez por ciclo: la segunda falla con ya_la_compraste y no se cobra|ya_la_compraste · 3000|' ||
      coalesce(pg_temp.comprar(v_c, v_item1) ->> '__error', 'sin error') || ' · ' || pg_temp.saldo(v_c));
    v_antes := pg_temp.saldo(v_b);
    j := pg_temp.comprar(v_b, v_item1);
    r := r || ('Con saldo insuficiente la compra falla sin cambiar nada|saldo_insuficiente · ' || v_antes || ' · 0|' ||
      coalesce(j ->> '__error', 'sin error') || ' · ' || pg_temp.saldo(v_b) || ' · ' ||
      (select count(*) from public.shop_purchases where user_id = v_b));
    perform set_config('request.jwt.claim.sub', '', true);
    perform set_config('request.jwt.claims', '', true);
    r := r || ('Sin sesión no se puede comprar|Necesitas iniciar sesión.|' || pg_temp.err_servicio('public.buy_shop_item(''' || v_item1 || '''::uuid)'));
    update public.profiles set banned_until = public.game_now() + interval '30 days' where id = v_d;
    r := r || ('Un jugador baneado no puede comprarla|Tu cuenta está inhabilitada temporalmente y no puede hacer compras. · 5000|' ||
      coalesce(pg_temp.comprar(v_d, v_item1) ->> '__error', 'sin error') || ' · ' || pg_temp.saldo(v_d));
    update public.profiles set banned_until = null where id = v_d;

    -- Si falla la entrega, el cobro se revierte (un disparador que hace fallar la entrega a D).
    create function public.zz_fallar_entrega() returns trigger language plpgsql as $f$
    begin
      raise exception 'prueba de fallo en la entrega';
    end;
    $f$;
    execute format('create trigger zz_fallar_entrega before insert on public.user_cards for each row when (new.user_id = %L) execute function public.zz_fallar_entrega()', v_d);
    v_antes := pg_temp.saldo(v_d);
    j := pg_temp.comprar(v_d, v_item1);
    r := r || ('Si falla la entrega, se revierte todo: error, mismo saldo, ninguna compra ni venta nueva|prueba de fallo en la entrega · ' || v_antes || ' · 0 · 2|' ||
      coalesce(j ->> '__error', 'sin error') || ' · ' || pg_temp.saldo(v_d) || ' · ' ||
      (select count(*) from public.shop_purchases where user_id = v_d) || ' · ' || (select global_sold from public.shop_items where id = v_item1));
    drop trigger zz_fallar_entrega on public.user_cards;
    drop function public.zz_fallar_entrega();
    j := pg_temp.comprar(v_d, v_item1);
    r := r || ('Sin el fallo, el mismo jugador la compra bien|sin error · 3000|' || coalesce(j ->> '__error', 'sin error') || ' · ' || pg_temp.saldo(v_d));

    -- ===== 4. Cambiar la carta, el precio y la imagen =====
    r := r || ('Con compras, cambiar la carta se rechaza|Este ciclo ya tiene compras: no se puede cambiar la carta.|' ||
      pg_temp.err_servicio('public.admin_set_legendary_cycle(1, ''' || l2 || '''::uuid, 2000, null)'));
    r := r || ('…y quitarla (dejar el ciclo sin legendaria) también|Este ciclo ya tiene compras: no se puede cambiar la carta.|' ||
      pg_temp.err_servicio('public.admin_set_legendary_cycle(1, null, 2000, null)'));
    j := public.admin_set_legendary_cycle(1, l1, 2500, 'https://ejemplo.test/ciclo1.webp');
    r := r || ('…pero el precio y la imagen sí se pueden cambiar (misma carta)|2500 · https://ejemplo.test/ciclo1.webp · 3|' ||
      (j ->> 'price') || ' · ' || (j ->> 'banner_url') || ' · ' || (j ->> 'purchases'));
    r := r || ('…y la imagen especial se ve en get_my_legendary|https://ejemplo.test/ciclo1.webp|' ||
      coalesce(pg_temp.como(v_b, 'public.get_my_legendary()') ->> 'banner_url', 'nada'));
    j := public.admin_set_legendary_cycle(1, l1, null, null);
    r := r || ('Con precio nulo se conserva el precio y con imagen nula se quita la imagen|2500 · nada|' || (j ->> 'price') || ' · ' || coalesce(j ->> 'banner_url', 'nada'));
    perform public.admin_set_legendary_cycle(1, l1, 2000, null);

    -- ===== 5. Cartas que no se pueden poner =====
    r := r || ('Una variante no se puede poner de legendaria|Esa carta no se puede poner: tiene que existir, estar activa y no ser una variante.|' ||
      pg_temp.err_servicio('public.admin_set_legendary_cycle(2, ''' || cv || '''::uuid, 2000, null)'));
    r := r || ('…ni una carta oculta (inactiva)|Esa carta no se puede poner: tiene que existir, estar activa y no ser una variante.|' ||
      pg_temp.err_servicio('public.admin_set_legendary_cycle(2, ''' || ch || '''::uuid, 2000, null)'));
    r := r || ('…ni una que no existe|Esa carta no se puede poner: tiene que existir, estar activa y no ser una variante.|' ||
      pg_temp.err_servicio('public.admin_set_legendary_cycle(2, gen_random_uuid(), 2000, null)'));
    r := r || ('Un precio de 0 se rechaza|El precio tiene que ser de 1 moneda o más.|' ||
      pg_temp.err_servicio('public.admin_set_legendary_cycle(2, ''' || l2 || '''::uuid, 0, null)'));
    r := r || ('El ciclo 0 (ya terminó) no se puede tocar|Ese ciclo ya terminó.|' ||
      pg_temp.err_servicio('public.admin_set_legendary_cycle(0, ''' || l2 || '''::uuid, 2000, null)'));
    r := r || ('Un número de ciclo absurdo se rechaza|El número de ciclo no es válido.|' ||
      pg_temp.err_servicio('public.admin_set_legendary_cycle(null, ''' || l2 || '''::uuid, 2000, null)'));

    -- ===== 6. Ciclo sin carta, carta que deja de verse, y el ciclo que termina =====
    j := public.admin_set_legendary_cycle(2, l2, 2000, null);
    select id into v_item2 from public.shop_items where kind = 'legendary' and ref_id = l2;
    r := r || ('El ciclo 2 queda «lista» (todavía no empieza)|lista|' || (j ->> 'status'));
    j := public.admin_set_legendary_cycle(2, null, 2000, null);
    r := r || ('Dejar el ciclo 2 sin legendaria (sin compras): «sin carta» y el artículo desactivado|sin carta · false|' ||
      (j ->> 'status') || ' · ' || (select active::text from public.shop_items where id = v_item2));
    r := r || ('Un ciclo sin carta no se puede comprar (aunque se conozca el artículo)|Ese artículo no está disponible.|' ||
      pg_temp.err(v_b, 'public.buy_shop_item(''' || v_item2 || '''::uuid)'));
    perform pg_temp.fecha(date '2027-02-04');
    j := pg_temp.como(v_b, 'public.get_my_legendary()');
    r := r || ('Ciclo 2 sin carta: get_my_legendary dice sin_legendaria, sin precio ni carta, con el saldo del jugador|sin_legendaria · 2 · nada · nada · 100|' ||
      (j ->> 'status') || ' · ' || (j ->> 'cycle_number') || ' · ' || coalesce(j ->> 'price', 'nada') || ' · ' || coalesce(j ->> 'card', 'nada') || ' · ' || (j ->> 'balance'));
    j := pg_temp.como(v_b, 'public.get_shop()');
    r := r || ('…y get_shop no trae resumen de legendaria|nada|' || coalesce(j ->> 'legendary', 'nada'));
    r := r || ('Terminado el ciclo 1, su artículo ya no se puede comprar|Ese artículo no está disponible.|' || pg_temp.err(v_b, 'public.buy_shop_item(''' || v_item1 || '''::uuid)'));
    r := r || ('…y el ciclo 1 ya terminó: tampoco se puede editar|Ese ciclo ya terminó.|' ||
      pg_temp.err_servicio('public.admin_set_legendary_cycle(1, ''' || l1 || '''::uuid, 2000, null)'));
    r := r || ('El listado marca el ciclo 1 como «cerrada» y el 2 como «sin carta»|cerrada · sin carta|' ||
      (pg_temp.ciclo(1) ->> 'status') || ' · ' || (pg_temp.ciclo(2) ->> 'status'));
    -- La del ciclo siguiente aparece al ponerla.
    j := public.admin_set_legendary_cycle(2, l2, 2000, null);
    select id into v_item2 from public.shop_items where kind = 'legendary' and ref_id = l2;
    r := r || ('Al poner la carta del ciclo 2 (ya empezado), queda «activa» y reutiliza el mismo artículo (1 solo del ciclo 2)|activa · 1|' ||
      (j ->> 'status') || ' · ' || (select count(*) from public.shop_items where kind = 'legendary' and starts_at = (select starts_at from public.shop_items where id = v_item2)));
    j := pg_temp.como(v_a, 'public.get_my_legendary()');
    r := r || ('…y quien compró la del ciclo 1 puede comprar la del ciclo 2 (otra carta, otro ciclo)|ok · 2 · Legendaria Dos|' ||
      (j ->> 'status') || ' · ' || (j ->> 'cycle_number') || ' · ' || replace(j #>> '{card,name}', 'LG ' || v_s || ' ', ''));
    -- ===== 6b. El sobre de la compra (2.26): imagen y piel del ciclo, opcionales =====
    -- Sin nada elegido ni imagen base en los ajustes: el sobre base de siempre (sin imagen, piel normal).
    update public.game_settings set pack_image_url = null where id = true;
    j := pg_temp.comprar(v_c, v_item2);
    r := r || ('Un ciclo sin imagen ni piel, sin base en los ajustes: la entrega trae imagen nula y piel normal (igual que hoy)|sin error · nada · normal|' ||
      coalesce(j ->> '__error', 'sin error') || ' · ' || coalesce(j #>> '{delivery,pack_image_url}', 'nada') || ' · ' || coalesce(j #>> '{delivery,skin}', 'nada'));
    -- Con la imagen base de /admin/ajustes: la usa (la misma cadena de /canjear: ciclo, base, degradado).
    update public.game_settings set pack_image_url = 'https://ejemplo.test/base-ajustes.webp' where id = true;
    j := pg_temp.comprar(v_d, v_item2);
    r := r || ('Sin imagen del ciclo pero con la base de los ajustes: la entrega trae la base y piel normal|sin error · https://ejemplo.test/base-ajustes.webp · normal|' ||
      coalesce(j ->> '__error', 'sin error') || ' · ' || coalesce(j #>> '{delivery,pack_image_url}', 'nada') || ' · ' || coalesce(j #>> '{delivery,skin}', 'nada'));
    -- Ciclos que ya existían: nulo y normal.
    r := r || ('Los ciclos sin sobre propio quedan con imagen nula y piel normal|nada · normal · nada · normal|' ||
      coalesce(pg_temp.ciclo(1) ->> 'pack_image_url', 'nada') || ' · ' || (pg_temp.ciclo(1) ->> 'pack_skin') || ' · ' ||
      coalesce(pg_temp.ciclo(2) ->> 'pack_image_url', 'nada') || ' · ' || (pg_temp.ciclo(2) ->> 'pack_skin'));
    -- Poner el sobre con el ciclo ya con compras: funciona (es solo estético).
    v_url := 'https://ejemplo.supabase.co/storage/v1/object/public/card-images/legendary-packs/' || gen_random_uuid() || '.webp';
    j := public.admin_set_legendary_pack(v_item2, v_url, 'dorado');
    r := r || ('Con compras hechas, cambiar el sobre guarda la imagen y la piel y devuelve la imagen anterior|sí · dorado · nada · 2|' ||
      case when j ->> 'pack_image_url' = v_url then 'sí' else 'no' end || ' · ' || (j ->> 'pack_skin') || ' · ' ||
      coalesce(j ->> 'previous_pack_image_url', 'nada') || ' · ' || (pg_temp.ciclo(2) ->> 'purchases'));
    r := r || ('El listado del admin trae el sobre del ciclo|sí · dorado|' ||
      case when pg_temp.ciclo(2) ->> 'pack_image_url' = v_url then 'sí' else 'no' end || ' · ' || (pg_temp.ciclo(2) ->> 'pack_skin'));
    -- Lo demás sigue como estaba: la carta sigue bloqueada con compras, el precio se puede cambiar.
    r := r || ('Con compras, la carta sigue bloqueada|Este ciclo ya tiene compras: no se puede cambiar la carta.|' ||
      pg_temp.err_servicio('public.admin_set_legendary_cycle(2, ''' || l3 || '''::uuid, 2000, null)'));
    j := public.admin_set_legendary_cycle(2, l2, 2200, null);
    r := r || ('…y el precio sí se puede cambiar (y no toca el sobre)|2200 · sí · dorado|' || (j ->> 'price') || ' · ' ||
      case when pg_temp.ciclo(2) ->> 'pack_image_url' = v_url then 'sí' else 'no' end || ' · ' || (pg_temp.ciclo(2) ->> 'pack_skin'));
    perform public.admin_set_legendary_cycle(2, l2, 2000, null);
    -- NO SE ANUNCIA: quien no ha comprado no ve nada del sobre (ni en get_my_legendary ni en get_shop).
    j := pg_temp.como(v_b, 'public.get_my_legendary()');
    j2 := pg_temp.como(v_b, 'public.get_shop()');
    r := r || ('Quien no ha comprado no ve ninguna pista del sobre (get_my_legendary y get_shop)|no · no · no|' ||
      case when j::text like '%pack%' or j::text like '%dorado%' or j::text like '%legendary-packs%' then 'sí' else 'no' end || ' · ' ||
      case when j2::text like '%pack_image%' or j2::text like '%legendary-packs%' or j2::text like '%pack_skin%' or j2::text like '%dorado%' then 'sí' else 'no' end || ' · ' ||
      case when (j ? 'pack_image_url') or (j ? 'pack_skin') or (j ? 'skin') then 'sí' else 'no' end);
    -- Validaciones.
    r := r || ('Una dirección que no es de la carpeta de sobres de la legendaria se rechaza|La imagen del sobre tiene que ser un archivo subido a la carpeta de sobres de la legendaria.|' ||
      pg_temp.err_servicio('public.admin_set_legendary_pack(''' || v_item2 || '''::uuid, ''https://ejemplo.test/otra.webp'', ''normal'')'));
    r := r || ('Una piel que no existe se rechaza|La piel del sobre no es válida.|' ||
      pg_temp.err_servicio('public.admin_set_legendary_pack(''' || v_item2 || '''::uuid, null, ''plateada'')'));
    r := r || ('Un artículo que no es una legendaria se rechaza|Esa no es la legendaria de un ciclo.|' ||
      pg_temp.err_servicio('public.admin_set_legendary_pack(gen_random_uuid(), null, ''normal'')'));
    r := r || ('Un error al guardar no cambia lo que había|sí · dorado|' ||
      case when pg_temp.ciclo(2) ->> 'pack_image_url' = v_url then 'sí' else 'no' end || ' · ' || (pg_temp.ciclo(2) ->> 'pack_skin'));
    begin
      insert into public.shop_items (kind, title, price, pack_skin) values ('shield', 'Escudo con piel', 10, 'dorado');
      v_txt := 'sin error';
    exception when others then
      v_txt := case when sqlerrm like '%shop_items_pack_only_legendary%' then 'solo la legendaria' else sqlerrm end;
    end;
    r := r || ('Solo la legendaria puede llevar piel de sobre (otro tipo de artículo se rechaza por la restricción)|solo la legendaria|' || v_txt);
    begin
      insert into public.shop_items (kind, title, price, pack_image_url) values ('shield', 'Escudo con imagen', 10, 'https://ejemplo.test/x.webp');
      v_txt := 'sin error';
    exception when others then
      v_txt := case when sqlerrm like '%shop_items_pack_only_legendary%' then 'solo la legendaria' else sqlerrm end;
    end;
    r := r || ('…ni imagen de sobre|solo la legendaria|' || v_txt);
    begin
      update public.shop_items set pack_skin = 'plateada' where id = v_item2;
      v_txt := 'sin error';
    exception when others then
      v_txt := case when sqlerrm like '%shop_items_pack_skin_valid%' then 'piel inválida' else sqlerrm end;
    end;
    r := r || ('La base solo acepta las tres pieles (normal, dorado, tornasolado)|piel inválida|' || v_txt);
    -- Permisos.
    r := r || ('admin_set_legendary_pack solo la ejecuta service_role (ni anon ni authenticated)|no · no · sí|' ||
      case when has_function_privilege('anon', 'public.admin_set_legendary_pack(uuid, text, text)', 'execute') then 'sí' else 'no' end || ' · ' ||
      case when has_function_privilege('authenticated', 'public.admin_set_legendary_pack(uuid, text, text)', 'execute') then 'sí' else 'no' end || ' · ' ||
      case when has_function_privilege('service_role', 'public.admin_set_legendary_pack(uuid, text, text)', 'execute') then 'sí' else 'no' end);
    r := r || ('Un jugador no puede llamarla|permission denied for function admin_set_legendary_pack|' ||
      pg_temp.err(v_b, 'public.admin_set_legendary_pack(''' || v_item2 || '''::uuid, null, ''normal'')'));

    v_antes := pg_temp.saldo(v_a);
    j := pg_temp.comprar(v_a, v_item2);
    r := r || ('Comprar la del ciclo 2: cobra 2000|sin error · ' || (v_antes - 2000) || '|' || coalesce(j ->> '__error', 'sin error') || ' · ' || pg_temp.saldo(v_a));
    r := r || ('…y no la puede comprar otra vez en ese ciclo|ya_la_compraste|' || coalesce(pg_temp.comprar(v_a, v_item2) ->> '__error', 'sin error'));
    -- Lo que entrega la compra con imagen y piel propias del ciclo (la compra de A, justo arriba).
    r := r || ('Con imagen y piel del ciclo: la entrega trae la imagen del ciclo (no la base) y su piel, junto a la carta|sin error · sí · dorado · Legendaria Dos|' ||
      coalesce(j ->> '__error', 'sin error') || ' · ' || case when j #>> '{delivery,pack_image_url}' = v_url then 'sí' else 'no' end || ' · ' ||
      coalesce(j #>> '{delivery,skin}', 'nada') || ' · ' || replace(coalesce(j #>> '{delivery,card,name}', 'nada'), 'LG ' || v_s || ' ', ''));
    r := r || ('…y la entrega sigue trayendo la lista de extras (vacía si el ciclo no tiene)|0|' || coalesce(jsonb_array_length(j -> 'delivery' -> 'extras')::text, 'nada'));
    -- Quitar la imagen deja la piel como esté; volver al sobre base deja las dos en nulo y normal.
    j := public.admin_set_legendary_pack(v_item2, null, 'tornasolado');
    r := r || ('Quitar solo la imagen deja la piel elegida|nada · tornasolado|' || coalesce(j ->> 'pack_image_url', 'nada') || ' · ' || (j ->> 'pack_skin'));
    j := public.admin_set_legendary_pack(v_item2, null, null);
    r := r || ('Volver al sobre base: imagen nula y piel normal (una piel nula cuenta como normal)|nada · normal · nada · normal|' ||
      coalesce(j ->> 'pack_image_url', 'nada') || ' · ' || (j ->> 'pack_skin') || ' · ' ||
      coalesce(pg_temp.ciclo(2) ->> 'pack_image_url', 'nada') || ' · ' || (pg_temp.ciclo(2) ->> 'pack_skin'));
    r := r || ('Un ciclo cerrado (el 1) también acepta cambiar el sobre: es solo estético|sin error|' ||
      pg_temp.err_servicio('public.admin_set_legendary_pack(''' || v_item1 || '''::uuid, null, ''dorado'')'));
    -- Una carta que deja de verse: el ciclo se comporta como sin legendaria y no se compra.
    update public.cards set is_active = false where id = l2;
    j := pg_temp.como(v_b, 'public.get_my_legendary()');
    r := r || ('Si la carta del ciclo deja de estar visible, get_my_legendary dice sin_legendaria (nunca revela nada oculto)|sin_legendaria · nada|' ||
      (j ->> 'status') || ' · ' || coalesce(j ->> 'card', 'nada'));
    r := r || ('…y comprarla se rechaza|Esa carta no está disponible.|' || pg_temp.err(v_b, 'public.buy_shop_item(''' || v_item2 || '''::uuid)'));
    update public.cards set is_active = true where id = l2;

    -- ===== 7. El panel de equilibrio =====
    j := public.admin_economy_check();
    r := r || ('El panel muestra la cifra del ciclo perfecto: 28 × (3 × 10 + 20) + 4 × 150|2000|' ||
      (select x ->> 'perfect_cycle' from jsonb_array_elements(j) x where x ->> 'code' = 'ciclo_perfecto'));
    r := r || ('…y el cociente de la legendaria activa (precio 2000 = 1 ciclo perfecto)|1.00|' ||
      (select x ->> 'ratio' from jsonb_array_elements(j) x where x ->> 'code' = 'legendaria_precio'));
    perform public.admin_set_legendary_cycle(2, l2, 5000, null);
    r := r || ('Con precio 5000 el cociente es 2,5|2.50|' ||
      (select x ->> 'ratio' from jsonb_array_elements(public.admin_economy_check()) x where x ->> 'code' = 'legendaria_precio'));
    r := r || ('Con las ventanas bien puestas no hay avisos de ventana|0|' ||
      (select count(*) from jsonb_array_elements(public.admin_economy_check()) x where x ->> 'code' = 'legendaria_ventana'));
    update public.shop_items set starts_at = starts_at + interval '1 hour', ends_at = ends_at + interval '1 hour' where id = v_item2;
    r := r || ('Una ventana que no empieza a las 00:00 de Colombia avisa|1|' ||
      (select count(*) from jsonb_array_elements(public.admin_economy_check()) x where x ->> 'code' = 'legendaria_ventana'));
    update public.shop_items set starts_at = starts_at - interval '1 hour', ends_at = ends_at - interval '1 hour' + interval '1 day' where id = v_item2;
    r := r || ('Una ventana que no dura 28 días avisa|1|' ||
      (select count(*) from jsonb_array_elements(public.admin_economy_check()) x where x ->> 'code' = 'legendaria_ventana'));
    update public.shop_items set starts_at = starts_at + interval '1 day', ends_at = ends_at + interval '1 day' - interval '1 day' where id = v_item2;
    r := r || ('Una ventana que empieza un viernes (aunque dure 28 días) avisa|1|' ||
      (select count(*) from jsonb_array_elements(public.admin_economy_check()) x where x ->> 'code' = 'legendaria_ventana'));
    perform public.admin_set_legendary_cycle(2, l2, 5000, null);
    r := r || ('Volver a guardar el ciclo recalcula las fechas y el aviso desaparece|0|' ||
      (select count(*) from jsonb_array_elements(public.admin_economy_check()) x where x ->> 'code' = 'legendaria_ventana'));
    perform public.admin_upsert_shop_item(null, 'random_card', 'Barata', null, null, null, 1, '{"weights": {"comun": 1}}'::jsonb, 1, true, null, null, null, null, null, 0);
    r := r || ('Las comprobaciones del día 1 siguen: una carta misteriosa de 1 moneda avisa|1|' ||
      (select count(*) from jsonb_array_elements(public.admin_economy_check()) x where x ->> 'code' = 'random_card_barata'));
    delete from public.shop_items where title = 'Barata';
    update public.game_settings set daily_perfect_bonus = 30;
    r := r || ('Si cambian los ajustes del reto diario, la cifra cambia (bono perfecto 30 → 2280)|2280|' ||
      (select x ->> 'perfect_cycle' from jsonb_array_elements(public.admin_economy_check()) x where x ->> 'code' = 'ciclo_perfecto'));
    update public.game_settings set daily_perfect_bonus = 20;

    -- ===== 8. Permisos y bloqueos =====
    r := r || ('Un jugador no lee shop_items directo|permission denied for table shop_items|' || pg_temp.err_sentencia(v_a, 'select * from public.shop_items'));
    r := r || ('Un jugador no lee shop_purchases directo|permission denied for table shop_purchases|' || pg_temp.err_sentencia(v_a, 'select * from public.shop_purchases'));
    r := r || ('Un jugador no puede ejecutar las funciones del admin de la legendaria|permission denied for function admin_set_legendary_cycle|' ||
      pg_temp.err(v_a, 'public.admin_set_legendary_cycle(5, null, null, null)'));
    perform set_config('request.jwt.claim.sub', '', true);
    perform set_config('request.jwt.claims', '', true);
    r := r || ('Sin sesión, get_my_legendary pide iniciar sesión|Necesitas iniciar sesión.|' ||
      pg_temp.err_servicio('public.get_my_legendary()'));
    r := r || ('anon no ejecuta ninguna de las 6 funciones nuevas|0|' || (select count(*) from unnest(array[
      'public.legendary_cycle_index(date)', 'public.legendary_cycle_window(integer)', 'public.legendary_state(uuid)', 'public.get_my_legendary()',
      'public.admin_list_legendary_cycles(integer, integer)', 'public.admin_set_legendary_cycle(integer, uuid, integer, text)']) f
      where has_function_privilege('anon', f, 'execute')));
    r := r || ('authenticated ejecuta solo get_my_legendary de las nuevas|1|' || (select count(*) from unnest(array[
      'public.legendary_cycle_index(date)', 'public.legendary_cycle_window(integer)', 'public.legendary_state(uuid)', 'public.get_my_legendary()',
      'public.admin_list_legendary_cycles(integer, integer)', 'public.admin_set_legendary_cycle(integer, uuid, integer, text)']) f
      where has_function_privilege('authenticated', f, 'execute')));
    r := r || ('service_role ejecuta las 6|6|' || (select count(*) from unnest(array[
      'public.legendary_cycle_index(date)', 'public.legendary_cycle_window(integer)', 'public.legendary_state(uuid)', 'public.get_my_legendary()',
      'public.admin_list_legendary_cycles(integer, integer)', 'public.admin_set_legendary_cycle(integer, uuid, integer, text)']) f
      where has_function_privilege('service_role', f, 'execute')));
    r := r || ('PUBLIC no tiene EXECUTE en ninguna de las 6, y las 6 son SECURITY DEFINER|0 · 6|' ||
      (select count(*) from pg_proc p cross join lateral aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
       where p.pronamespace = 'public'::regnamespace
         and p.proname in ('legendary_cycle_index', 'legendary_cycle_window', 'legendary_state', 'get_my_legendary', 'admin_list_legendary_cycles', 'admin_set_legendary_cycle')
         and a.grantee = 0 and a.privilege_type = 'EXECUTE') || ' · ' ||
      (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and prosecdef
         and proname in ('legendary_cycle_index', 'legendary_cycle_window', 'legendary_state', 'get_my_legendary', 'admin_list_legendary_cycles', 'admin_set_legendary_cycle')));
    v_def := pg_get_functiondef('public.buy_shop_item(uuid)'::regprocedure);
    r := r || ('El orden de bloqueos de la compra sigue: candados del jugador → fila del artículo → cobro → entrega de la carta|sí|' ||
      case when position('hashtextextended(''forge:''' in v_def) > 0
                and position('hashtextextended(''forge:''' in v_def) < position('hashtextextended(''shield:''' in v_def)
                and position('hashtextextended(''shield:''' in v_def) < position('from public.shop_items where id = p_item_id for update' in v_def)
                and position('from public.shop_items where id = p_item_id for update' in v_def) < position('public.spend_coins' in v_def)
                and position('public.spend_coins' in v_def) < position('grant_cards_to_user' in v_def)
           then 'sí' else 'no' end);
    v_def := pg_get_functiondef('public.admin_set_legendary_cycle(integer, uuid, integer, text)'::regprocedure);
    r := r || ('admin_set_legendary_cycle bloquea un candado por ciclo y luego la fila del artículo (no mezcla con los de jugador)|sí|' ||
      case when position('hashtextextended(''legendary-cycle:''' in v_def) > 0
                and position('hashtextextended(''legendary-cycle:''' in v_def) < position('for update' in v_def) then 'sí' else 'no' end);

    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;
      end if;
  end;

  -- No quedó nada.
  r := r || ('Sin datos: cuentas de prueba que quedaron|0|' || (select count(*) from auth.users where email like 'leg-%@prueba.local'));
  r := r || ('Sin datos: cartas de prueba que quedaron|0|' || (select count(*) from public.cards where slug like 'lg-' || v_s || '%'));
  r := r || ('Sin datos: las compras de las cuentas de prueba que quedaron|0|' ||
    (select count(*) from public.shop_purchases where user_id in (v_a, v_b, v_c, v_d)));
  r := r || ('Sin datos: artículos de legendaria (los mismos que había antes de la prueba)|' || v_leg_antes || '|' ||
    (select count(*) from public.shop_items where kind = 'legendary'));
  r := r || ('Sin datos: monedas y cartas de las cuentas de prueba|0|' ||
    ((select count(*) from public.coin_ledger where user_id in (v_a, v_b, v_c, v_d)) + (select count(*) from public.user_cards where user_id in (v_a, v_b, v_c, v_d))));
  r := r || ('El reloj de pruebas quedó como estaba|' || v_clock_antes || '|' || (select allow_test_clock::text || '/' || test_clock_offset_minutes::text from public.game_settings where id = true));
  r := r || ('legendary_cycle_start quedó como estaba|' || v_start_antes || '|' || (select legendary_cycle_start::text from public.game_settings where id = true));
  r := r || ('Las cartas activas siguen siendo las mismas|' || v_activas_antes || '|' || (select count(*) from public.cards where is_active));
  r := r || ('El disparador de la prueba no quedó|0|' || (select count(*) from pg_trigger where tgname = 'zz_fallar_entrega'));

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

select * from pg_temp.prueba_legendaria();
