-- ============================================================================
-- PRUEBA: cierre de la lectura directa de user_cards y cards (migración 20261101000000_card_read_lockdown).
-- Para el SQL Editor de PRUEBAS. NO DEJA DATOS: todo corre dentro de un bloque que siempre se deshace (rollback
-- interno provocado a propósito). Crea tres cuentas de mentira (A, B y C, que es admin) y cinco cartas de mentira
-- dentro de ese bloque, y las simula con el rol `authenticated` (o `anon`) y un `auth.uid()` fijo; no toca a ningún
-- jugador ni carta real. Corre DESPUÉS de las migraciones 20261101000000 y 20261103000000.
--
--   1. user_cards: cada uno lee solo sus filas; no puede leer ni contar las de otro.
--   2. cards: una carta normal y activa se lee; una secreta o variante solo si la tienes o aparece en un intercambio
--      tuyo; una inactiva igual; el admin lee todas; anon no lee nada.
--   3. get_player_tradeable_cards: lo público de otro jugador, sin secretas ni inactivas, con las reglas de create_trade.
--   4. get_card_set_ids: id -> set_id, con tope. is_secret_card_slug: sí o no para la ficha censurada, sin datos.
--   5. Nadie escribe en cards ni user_cards con una sesión; las funciones SECURITY DEFINER siguen funcionando.
--   6. Permisos y políticas como la matriz aprobada.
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

-- Lo mismo pero sin sesión: con la llave pública (rol anon).
create or replace function pg_temp.como_anon(p_sql text)
returns jsonb
language plpgsql
as $$
declare
  v jsonb;
begin
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claims', '', true);
  begin
    execute 'set local role anon';
    execute 'select to_jsonb(' || p_sql || ')' into v;
    execute 'reset role';
    return v;
  exception when others then
    execute 'reset role';
    return jsonb_build_object('__error', sqlerrm);
  end;
end;
$$;

-- Corre una sentencia (insert, update, delete, truncate) como un jugador y devuelve el error, o 'sin error'.
create or replace function pg_temp.err_stmt(p_uid uuid, p_stmt text)
returns text
language plpgsql
as $$
begin
  perform set_config('request.jwt.claim.sub', p_uid::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  begin
    execute 'set local role authenticated';
    execute p_stmt;
    execute 'reset role';
    return 'sin error';
  exception when others then
    execute 'reset role';
    return sqlerrm;
  end;
end;
$$;

create or replace function pg_temp.err(p_uid uuid, p_sql text)
returns text
language sql
as $$
  select coalesce(pg_temp.como(p_uid, p_sql) ->> '__error', 'sin error');
$$;

create or replace function pg_temp.nv(p_uid uuid, p_sql text)
returns text
language sql
as $$
  select pg_temp.como(p_uid, p_sql) #>> '{}';
$$;

create or replace function pg_temp.si(b boolean) returns text language sql as $$ select case when b then 'sí' else 'no' end $$;

create or replace function pg_temp.prueba_cierre_lectura_cartas()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $$
declare
  v_a uuid := gen_random_uuid();
  v_b uuid := gen_random_uuid();
  v_c uuid := gen_random_uuid();
  v_set uuid;
  v_s text := substr(md5(random()::text), 1, 6);
  v_norm uuid := gen_random_uuid();     -- activa y normal
  v_norm2 uuid := gen_random_uuid();    -- activa y normal
  v_inact uuid := gen_random_uuid();    -- normal pero inactiva
  v_sec uuid := gen_random_uuid();      -- secreta (is_secret), la tienen A y B
  v_sec2 uuid := gen_random_uuid();     -- secreta, solo la tiene B
  v_var uuid := gen_random_uuid();      -- variante de v_norm, solo la tiene B
  v_trade uuid;
  v_j jsonb;
  v_ids text;
  v_big text;
  r text[] := '{}';
begin
  select id into v_set from public.card_sets limit 1;
  if v_set is null then
    insert into public.card_sets (name, slug) values ('Prueba cierre ' || v_s, 'prueba-cierre-' || v_s) returning id into v_set;
  end if;

  begin
    insert into auth.users (id, email, raw_user_meta_data) values
      (v_a, 'cierre-a-' || v_a || '@prueba.local', '{"full_name":"Prueba A"}'),
      (v_b, 'cierre-b-' || v_b || '@prueba.local', '{"full_name":"Prueba B"}'),
      (v_c, 'cierre-c-' || v_c || '@prueba.local', '{"full_name":"Prueba C admin"}');
    update public.profiles set is_admin = true where id = v_c;

    insert into public.cards (id, set_id, slug, name, rarity, power, sort_order, is_active, is_secret) values
      (v_norm,  v_set, 'cie-' || v_s || '-norm',  'CIE ' || v_s || ' Normal',  'comun', 1, 99200, true,  false),
      (v_norm2, v_set, 'cie-' || v_s || '-norm2', 'CIE ' || v_s || ' Normal2', 'comun', 1, 99201, true,  false),
      (v_inact, v_set, 'cie-' || v_s || '-inact', 'CIE ' || v_s || ' Inactiva','comun', 1, 99202, false, false),
      (v_sec,   v_set, 'cie-' || v_s || '-sec',   'CIE ' || v_s || ' Secreta', 'rara',  1, 99203, true,  true),
      (v_sec2,  v_set, 'cie-' || v_s || '-sec2',  'CIE ' || v_s || ' Secreta2','rara',  1, 99204, true,  true);
    insert into public.cards (id, set_id, slug, name, rarity, power, sort_order, is_active, variant_of) values
      (v_var, v_set, 'cie-' || v_s || '-var', 'CIE ' || v_s || ' Variante', 'rara', 1, 99205, true, v_norm);

    -- A tiene la normal (3, 1 pública) y la secreta (2). B tiene todas (2 de cada una, 1 pública).
    perform public.increase_user_card(v_a, v_norm, 3);
    perform public.increase_user_card(v_a, v_sec, 2);
    update public.user_cards set public_quantity = 1 where user_id = v_a and card_id = v_norm;
    perform public.increase_user_card(v_b, v_norm, 2);
    perform public.increase_user_card(v_b, v_norm2, 2);
    perform public.increase_user_card(v_b, v_inact, 2);
    perform public.increase_user_card(v_b, v_sec, 2);
    perform public.increase_user_card(v_b, v_sec2, 2);
    perform public.increase_user_card(v_b, v_var, 2);
    update public.user_cards set public_quantity = 1 where user_id = v_b;

    -- ===== 1. user_cards: solo las propias filas =====
    r := r || ('A lee sus propias filas de user_cards (2)|2|' || pg_temp.nv(v_a, '(select count(*) from public.user_cards)'));
    r := r || ('A cuenta las filas de B: 0|0|' || pg_temp.nv(v_a, '(select count(*) from public.user_cards where user_id = ''' || v_b || ''')'));
    r := r || ('A pide la colección de B con una consulta directa: 0 filas|0|' || pg_temp.nv(v_a, '(select count(*) from public.user_cards where card_id in (''' || v_norm2 || ''', ''' || v_inact || ''', ''' || v_var || '''))'));
    r := r || ('A no puede ni contar cuántas copias de una carta tiene B|0|' || pg_temp.nv(v_a, '(select coalesce(sum(quantity), 0) from public.user_cards where user_id = ''' || v_b || ''')'));
    r := r || ('B lee sus 6 filas|6|' || pg_temp.nv(v_b, '(select count(*) from public.user_cards)'));
    r := r || ('B no ve las de A|0|' || pg_temp.nv(v_b, '(select count(*) from public.user_cards where user_id = ''' || v_a || ''')'));
    r := r || ('El admin tampoco lee user_cards de otros desde la API|0|' || pg_temp.nv(v_c, '(select count(*) from public.user_cards)'));
    r := r || ('anon no lee user_cards (sin permiso)|permission denied for table user_cards|' || coalesce(pg_temp.como_anon('(select count(*) from public.user_cards)') ->> '__error', 'sin error'));

    -- ===== 2. cards =====
    r := r || ('A lee una carta normal y activa|1|' || pg_temp.nv(v_a, '(select count(*) from public.cards where id = ''' || v_norm || ''')'));
    r := r || ('A lee otra normal y activa que no tiene|1|' || pg_temp.nv(v_a, '(select count(*) from public.cards where id = ''' || v_norm2 || ''')'));
    r := r || ('A lee la secreta que SÍ tiene|1|' || pg_temp.nv(v_a, '(select count(*) from public.cards where id = ''' || v_sec || ''')'));
    r := r || ('A NO lee la secreta que no tiene|0|' || pg_temp.nv(v_a, '(select count(*) from public.cards where id = ''' || v_sec2 || ''')'));
    r := r || ('A NO lee la variante que no tiene|0|' || pg_temp.nv(v_a, '(select count(*) from public.cards where id = ''' || v_var || ''')'));
    r := r || ('A NO lee la carta inactiva que no tiene|0|' || pg_temp.nv(v_a, '(select count(*) from public.cards where id = ''' || v_inact || ''')'));
    r := r || ('A no la encuentra tampoco por slug|0|' || pg_temp.nv(v_a, '(select count(*) from public.cards where slug = ''cie-' || v_s || '-var'')'));
    r := r || ('De las 6 cartas de mentira A ve 3 (normal, normal2 y su secreta)|3|' || pg_temp.nv(v_a, '(select count(*) from public.cards where slug like ''cie-' || v_s || '-%'')'));
    r := r || ('B ve las 6 (las tiene todas)|6|' || pg_temp.nv(v_b, '(select count(*) from public.cards where slug like ''cie-' || v_s || '-%'')'));
    r := r || ('El admin ve las 6 (también la inactiva y la variante)|6|' || pg_temp.nv(v_c, '(select count(*) from public.cards where slug like ''cie-' || v_s || '-%'')'));
    r := r || ('anon no lee cards (sin permiso)|permission denied for table cards|' || coalesce(pg_temp.como_anon('(select count(*) from public.cards)') ->> '__error', 'sin error'));
    r := r || ('anon sigue leyendo las expansiones (card_sets, sin cambios)|sin error|' || coalesce(pg_temp.como_anon('(select count(*) from public.card_sets)') ->> '__error', 'sin error'));
    r := r || ('is_current_user_admin: C sí, A no|sí, no|' || pg_temp.si((select pg_temp.nv(v_c, 'public.is_current_user_admin()')) = 'true') || ', ' || pg_temp.si((select pg_temp.nv(v_a, 'public.is_current_user_admin()')) = 'true'));

    -- Una carta que aparece en un intercambio mío se lee (la bandeja muestra lo que me ofrecen).
    v_j := pg_temp.como(v_b, 'public.create_trade(''' || v_a || ''', null, ''[{"card_id":"' || v_var || '","quantity":1}]''::jsonb, ''[]''::jsonb)');
    r := r || ('B ofrece a A la variante: se crea|sí|' || case when v_j ? '__error' then 'no: ' || (v_j ->> '__error') else 'sí' end);
    select id into v_trade from public.trades where sender_id = v_b and receiver_id = v_a order by created_at desc limit 1;
    r := r || ('A ve los ítems de esa oferta|1|' || pg_temp.nv(v_a, '(select count(*) from public.trade_items where trade_id = ''' || v_trade || ''')'));
    r := r || ('…y ahora SÍ lee la variante (aparece en un intercambio suyo)|1|' || pg_temp.nv(v_a, '(select count(*) from public.cards where id = ''' || v_var || ''')'));
    update public.cards set is_active = false where id = v_var;      -- se desactiva con la oferta pendiente
    r := r || ('…y sigue leyéndola aunque la desactiven mientras la oferta existe|1|' || pg_temp.nv(v_a, '(select count(*) from public.cards where id = ''' || v_var || ''')'));
    update public.cards set is_active = true where id = v_var;
    r := r || ('…pero no la secreta que B tiene y no está en la oferta|0|' || pg_temp.nv(v_a, '(select count(*) from public.cards where id = ''' || v_sec2 || ''')'));
    r := r || ('A acepta la oferta (accept_trade, SECURITY DEFINER): sin error|nulo|' || coalesce(pg_temp.como(v_a, 'public.accept_trade(''' || v_trade || ''')') ->> '__error', 'nulo'));
    r := r || ('La variante llegó a la colección de A (3 filas)|3|' || pg_temp.nv(v_a, '(select count(*) from public.user_cards)'));
    delete from public.user_cards where user_id = v_a and card_id = v_var;
    delete from public.trade_items where trade_id = v_trade;
    delete from public.trades where id = v_trade;
    r := r || ('Sin el intercambio ni las cartas, A deja de leer la variante|0|' || pg_temp.nv(v_a, '(select count(*) from public.cards where id = ''' || v_var || ''')'));

    -- ===== 3. get_player_tradeable_cards =====
    v_ids := pg_temp.nv(v_a, '(select string_agg(card_id::text, '','' order by card_id) from public.get_player_tradeable_cards(''' || v_b || '''))');
    r := r || ('A pide lo público de B: la normal y la normal2 (no la secreta, ni la variante, ni la inactiva)|' ||
      (select string_agg(x, ',' order by x) from unnest(array[v_norm::text, v_norm2::text]) x) || '|' || coalesce(v_ids, ''));
    r := r || ('…con su public_quantity (1)|1|' || pg_temp.nv(v_a, '(select max(public_quantity) from public.get_player_tradeable_cards(''' || v_b || '''))'));
    r := r || ('A no puede pedir lo suyo: error de create_trade|No puedes proponerte un intercambio a ti mismo.|' || pg_temp.err(v_a, '(select count(*) from public.get_player_tradeable_cards(''' || v_a || '''))'));
    r := r || ('Sin elegir jugador|Elige con quién quieres intercambiar.|' || pg_temp.err(v_a, '(select count(*) from public.get_player_tradeable_cards(null))'));
    r := r || ('Un jugador que no existe|Ese jugador no existe.|' || pg_temp.err(v_a, '(select count(*) from public.get_player_tradeable_cards(''' || gen_random_uuid() || '''))'));
    r := r || ('Un tercero (C) también puede pedir lo público de B|2|' || pg_temp.nv(v_c, '(select count(*) from public.get_player_tradeable_cards(''' || v_b || '''))'));
    perform pg_temp.como(v_b, 'public.block_user(''' || v_a || ''')');
    r := r || ('Con un bloqueo (B bloqueó a A): el mensaje de siempre|No puedes proponer un intercambio con este jugador.|' || pg_temp.err(v_a, '(select count(*) from public.get_player_tradeable_cards(''' || v_b || '''))'));
    r := r || ('…y al revés (B pide lo de A, A está bloqueada por B)|No puedes proponer un intercambio con este jugador.|' || pg_temp.err(v_b, '(select count(*) from public.get_player_tradeable_cards(''' || v_a || '''))'));
    delete from public.blocked_users where blocker_id = v_b;
    r := r || ('anon no ejecuta get_player_tradeable_cards|no|' || pg_temp.si(has_function_privilege('anon', 'public.get_player_tradeable_cards(uuid)', 'execute')));
    r := r || ('Y con la llave pública sin sesión da error de permiso|permission denied for function get_player_tradeable_cards|' || coalesce(pg_temp.como_anon('(select count(*) from public.get_player_tradeable_cards(''' || v_b || '''))') ->> '__error', 'sin error'));

    -- ===== 4. get_card_set_ids =====
    r := r || ('A pide el set_id de 3 cartas (también la variante y la inactiva que no ve): 3 filas|3|' || pg_temp.nv(v_a, '(select count(*) from public.get_card_set_ids(array[''' || v_norm || ''', ''' || v_var || ''', ''' || v_inact || ''']::uuid[]))'));
    r := r || ('…con el set_id correcto|sí|' || pg_temp.si((select pg_temp.nv(v_a, '(select min(set_id::text) from public.get_card_set_ids(array[''' || v_var || ''']::uuid[]))')) = v_set::text));
    r := r || ('Sin ids: 0 filas|0|' || pg_temp.nv(v_a, '(select count(*) from public.get_card_set_ids(array[]::uuid[]))'));
    r := r || ('Con null: 0 filas|0|' || pg_temp.nv(v_a, '(select count(*) from public.get_card_set_ids(null))'));
    select string_agg('''' || gen_random_uuid() || '''', ',') into v_big from generate_series(1, 301);
    r := r || ('301 ids: error de tope|Demasiadas cartas en una sola consulta (máximo 300).|' || pg_temp.err(v_a, '(select count(*) from public.get_card_set_ids(array[' || v_big || ']::uuid[]))'));
    select string_agg('''' || gen_random_uuid() || '''', ',') into v_big from generate_series(1, 300);
    r := r || ('300 ids: pasa|sin error|' || pg_temp.err(v_a, '(select count(*) from public.get_card_set_ids(array[' || v_big || ']::uuid[]))'));
    r := r || ('anon no ejecuta get_card_set_ids|no|' || pg_temp.si(has_function_privilege('anon', 'public.get_card_set_ids(uuid[])', 'execute')));

    -- ===== 4b. is_secret_card_slug (la ficha «censurada» de una carta secreta que no tienes) =====
    r := r || ('A pregunta por el slug de la secreta que no tiene: sí|true|' || pg_temp.nv(v_a, 'public.is_secret_card_slug(''cie-' || v_s || '-sec2'')'));
    r := r || ('…por el de la variante que no tiene: sí|true|' || pg_temp.nv(v_a, 'public.is_secret_card_slug(''cie-' || v_s || '-var'')'));
    r := r || ('…por el de una carta normal: no|false|' || pg_temp.nv(v_a, 'public.is_secret_card_slug(''cie-' || v_s || '-norm'')'));
    r := r || ('…por el de una carta inactiva: no (404, como antes)|false|' || pg_temp.nv(v_a, 'public.is_secret_card_slug(''cie-' || v_s || '-inact'')'));
    r := r || ('…por un slug que no existe: no|false|' || pg_temp.nv(v_a, 'public.is_secret_card_slug(''no-existe-' || v_s || ''')'));
    r := r || ('La función solo devuelve un booleano (no filas ni datos de la carta)|boolean|' || (select pg_get_function_result(p.oid) from pg_proc p where p.oid = 'public.is_secret_card_slug(text)'::regprocedure));
    r := r || ('anon no ejecuta is_secret_card_slug|no|' || pg_temp.si(has_function_privilege('anon', 'public.is_secret_card_slug(text)', 'execute')));
    r := r || ('…y sin sesión da error de permiso|permission denied for function is_secret_card_slug|' || coalesce(pg_temp.como_anon('public.is_secret_card_slug(''cie-' || v_s || '-sec2'')') ->> '__error', 'sin error'));
    r := r || ('authenticated sí, PUBLIC no, SECURITY DEFINER y STABLE|sí, no, sí, sí|' ||
      pg_temp.si(has_function_privilege('authenticated', 'public.is_secret_card_slug(text)', 'execute')) || ', ' ||
      pg_temp.si(exists (select 1 from pg_proc p cross join lateral aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a where p.oid = 'public.is_secret_card_slug(text)'::regprocedure and a.grantee = 0 and a.privilege_type = 'EXECUTE')) || ', ' ||
      pg_temp.si((select prosecdef from pg_proc where oid = 'public.is_secret_card_slug(text)'::regprocedure)) || ', ' ||
      pg_temp.si((select provolatile = 's' from pg_proc where oid = 'public.is_secret_card_slug(text)'::regprocedure)));

    -- ===== 5. Nadie escribe con una sesión; lo de siempre sigue funcionando =====
    r := r || ('A no puede insertar en user_cards|permission denied for table user_cards|' || pg_temp.err_stmt(v_a, 'insert into public.user_cards (user_id, card_id, quantity) values (''' || v_a || ''', ''' || v_norm2 || ''', 5)'));
    r := r || ('A no puede subirse las copias de su carta|permission denied for table user_cards|' || pg_temp.err_stmt(v_a, 'update public.user_cards set quantity = 99 where user_id = ''' || v_a || ''''));
    r := r || ('A no puede borrar filas|permission denied for table user_cards|' || pg_temp.err_stmt(v_a, 'delete from public.user_cards where user_id = ''' || v_a || ''''));
    r := r || ('A no puede truncar user_cards|permission denied for table user_cards|' || pg_temp.err_stmt(v_a, 'truncate public.user_cards'));
    r := r || ('A no puede insertar en cards|permission denied for table cards|' || pg_temp.err_stmt(v_a, 'insert into public.cards (set_id, slug, name, rarity, power) values (''' || v_set || ''', ''x-' || v_s || ''', ''x'', ''comun'', 1)'));
    r := r || ('A no puede cambiar cards|permission denied for table cards|' || pg_temp.err_stmt(v_a, 'update public.cards set name = ''x'' where id = ''' || v_norm || ''''));
    r := r || ('El admin (sesión) tampoco escribe en cards: lo hace service_role|permission denied for table cards|' || pg_temp.err_stmt(v_c, 'update public.cards set name = ''x'' where id = ''' || v_norm || ''''));
    r := r || ('A no puede truncar cards|permission denied for table cards|' || pg_temp.err_stmt(v_a, 'truncate public.cards'));
    r := r || ('Las funciones SECURITY DEFINER siguen escribiendo: set_card_public_quantity|sin error|' || coalesce(pg_temp.como(v_a, 'public.set_card_public_quantity(''' || v_norm || ''', 2)') ->> '__error', 'sin error'));
    r := r || ('…y quedó en 2|2|' || (select public_quantity from public.user_cards where user_id = v_a and card_id = v_norm));
    r := r || ('player_collection_progress (los anillos de Colección) sigue funcionando para A|sin error|' || pg_temp.err(v_a, 'public.player_collection_progress()'));
    r := r || ('…y no cuenta la secreta que A no tiene|sí|' || pg_temp.si(pg_temp.nv(v_a, 'public.player_collection_progress()') is not null));

    -- ===== 6. Permisos y políticas =====
    r := r || ('Política de cards: una sola, para authenticated|cards_select_visible:{authenticated}|' || (select string_agg(policyname || ':' || roles::text, ',') from pg_policies where schemaname = 'public' and tablename = 'cards') );
    r := r || ('Política de user_cards: una sola, para authenticated|user_cards_select_own:{authenticated}|' || (select string_agg(policyname || ':' || roles::text, ',') from pg_policies where schemaname = 'public' and tablename = 'user_cards'));
    r := r || ('anon sin ningún permiso en cards y user_cards|0|' || (select count(*) from information_schema.role_table_grants where table_schema = 'public' and table_name in ('cards', 'user_cards') and grantee = 'anon'));
    r := r || ('authenticated sin INSERT, UPDATE, DELETE ni TRUNCATE|0|' || (select count(*) from information_schema.role_table_grants where table_schema = 'public' and table_name in ('cards', 'user_cards') and grantee = 'authenticated' and privilege_type in ('INSERT', 'UPDATE', 'DELETE', 'TRUNCATE')));
    r := r || ('authenticated conserva SELECT|2|' || (select count(*) from information_schema.role_table_grants where table_schema = 'public' and table_name in ('cards', 'user_cards') and grantee = 'authenticated' and privilege_type = 'SELECT'));
    r := r || ('service_role conserva todo (SELECT, INSERT, UPDATE, DELETE en las dos)|8|' || (select count(*) from information_schema.role_table_grants where table_schema = 'public' and table_name in ('cards', 'user_cards') and grantee = 'service_role' and privilege_type in ('SELECT', 'INSERT', 'UPDATE', 'DELETE')));
    r := r || ('Las 3 funciones nuevas: authenticated sí, anon no, PUBLIC no, SECURITY DEFINER|3, 0, 0, 3|' ||
      (select count(*) filter (where has_function_privilege('authenticated', p.oid, 'execute')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('is_current_user_admin', 'get_player_tradeable_cards', 'get_card_set_ids')) || ', ' ||
      (select count(*) filter (where has_function_privilege('anon', p.oid, 'execute')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('is_current_user_admin', 'get_player_tradeable_cards', 'get_card_set_ids')) || ', ' ||
      (select count(*) from pg_proc p cross join lateral aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a where p.pronamespace = 'public'::regnamespace and p.proname in ('is_current_user_admin', 'get_player_tradeable_cards', 'get_card_set_ids') and a.grantee = 0 and a.privilege_type = 'EXECUTE') || ', ' ||
      (select count(*) filter (where p.prosecdef) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('is_current_user_admin', 'get_player_tradeable_cards', 'get_card_set_ids')));
    r := r || ('is_card_secret sigue STABLE y SECURITY DEFINER|sí|' || pg_temp.si((select provolatile = 's' and prosecdef from pg_proc where oid = 'public.is_card_secret(uuid)'::regprocedure)));
    r := r || ('Ninguna función de public está abierta a anon, salvo las 2 de la pantalla de entrada|2|' || (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and has_function_privilege('anon', p.oid, 'execute')));

    -- Deshace TODO lo de arriba (rollback interno a propósito).
    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;  -- un error de verdad: se muestra tal cual
      end if;
  end;

  -- No quedó nada.
  r := r || ('Sin datos: cuentas de prueba que quedaron|0|' || (select count(*) from auth.users where email like 'cierre-%@prueba.local'));
  r := r || ('Sin datos: cartas de prueba que quedaron|0|' || (select count(*) from public.cards where slug like 'cie-' || v_s || '%'));
  r := r || ('Sin datos: filas de user_cards de prueba que quedaron|0|' || (select count(*) from public.user_cards where user_id in (v_a, v_b, v_c)));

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

select * from pg_temp.prueba_cierre_lectura_cartas();
