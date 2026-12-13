-- ============================================================================
-- PRUEBA: variantes secretas (2.7.C, migración 20261018000000_trade_no_request_variants).
-- Para el SQL Editor de PRUEBAS. NO DEJA DATOS: todo corre dentro de un bloque que siempre se
-- deshace (rollback interno provocado a propósito). Crea dos cuentas de mentira (A y B) y tres
-- cartas de mentira dentro de ese bloque (una base, su variante y otra normal) y las simula con
-- el rol `authenticated` y un `auth.uid()` fijo; no toca a ningún jugador ni carta real.
--
--   1. Pedir una variante con create_trade: falla SIEMPRE con el mismo error, la tenga o no la
--      otra persona, esté activa o no, sola o junto con una carta normal; no crea nada.
--   2. Lo de siempre sigue igual: pedir una carta normal funciona; cartas que no existen,
--      cantidades de más, bloqueos y demás reglas dan sus mismos mensajes.
--   3. Ofrecer una variante funciona: B ve la oferta con la variante en su bandeja y, al aceptar,
--      le llega a su colección (con accept_trade, que no se tocó).
--   4. Lo que se puede pedir (cartas públicas de B sin variantes) no trae la variante.
--   5. Permisos de create_trade como la matriz aprobada.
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

create or replace function pg_temp.nv(p_uid uuid, p_sql text)
returns text
language sql
as $$
  select pg_temp.como(p_uid, p_sql) #>> '{}';
$$;

create or replace function pg_temp.prueba_variantes_secretas()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $$
declare
  v_a uuid := gen_random_uuid();
  v_b uuid := gen_random_uuid();
  v_set uuid;
  v_s text := substr(md5(random()::text), 1, 6);
  v_base uuid := gen_random_uuid();
  v_var uuid := gen_random_uuid();
  v_otra uuid := gen_random_uuid();
  v_trade uuid;
  v_trades_antes integer;
  v_msg text;
  v_msg_con text;
  v_msg_sin text;
  v_msg_inactiva text;
  v_j jsonb;
  r text[] := '{}';
begin
  select id into v_set from public.card_sets limit 1;
  if v_set is null then
    raise exception 'Hace falta al menos una expansión en Pruebas.';
  end if;

  begin
    insert into auth.users (id, email, raw_user_meta_data) values
      (v_a, 'variante-a-' || v_a || '@prueba.local', '{"full_name":"Prueba A"}'),
      (v_b, 'variante-b-' || v_b || '@prueba.local', '{"full_name":"Prueba B"}');
    insert into public.cards (id, set_id, slug, name, rarity, power, sort_order) values
      (v_base, v_set, 'var-' || v_s || '-base', 'VAR ' || v_s || ' Base', 'comun', 1, 99100),
      (v_otra, v_set, 'var-' || v_s || '-otra', 'VAR ' || v_s || ' Otra', 'comun', 1, 99102);
    insert into public.cards (id, set_id, slug, name, rarity, power, sort_order, variant_of) values
      (v_var, v_set, 'var-' || v_s || '-variante', 'VAR ' || v_s || ' Variante', 'rara', 1, 99101, v_base);
    r := r || ('La variante de mentira es variante de la base|sí|' || case when (select variant_of from public.cards where id = v_var) = v_base then 'sí' else 'no' end);

    -- A tiene la variante (4 copias, 2 públicas) y la otra (3, 2 públicas). B tiene la base (3, 2
    -- públicas) y, por ahora, también la variante (2, 1 pública). La base de datos exige que de
    -- cada carta quede al menos 1 copia sin marcar como pública.
    perform public.increase_user_card(v_a, v_var, 4);
    perform public.increase_user_card(v_a, v_otra, 3);
    perform public.increase_user_card(v_b, v_base, 3);
    perform public.increase_user_card(v_b, v_var, 2);
    update public.user_cards set public_quantity = 2 where user_id = v_a and card_id in (v_var, v_otra);
    update public.user_cards set public_quantity = 2 where user_id = v_b and card_id = v_base;
    update public.user_cards set public_quantity = 1 where user_id = v_b and card_id = v_var;

    -- ===== 1. Pedir una variante =====
    select count(*) into v_trades_antes from public.trades;
    v_msg_con := pg_temp.err(v_a, 'public.create_trade(''' || v_b || ''', null, ''[{"card_id":"' || v_otra || '","quantity":1}]''::jsonb, ''[{"card_id":"' || v_var || '","quantity":1}]''::jsonb)');
    r := r || ('A pide la variante y B la TIENE pública: error|Esa carta no se puede pedir.|' || v_msg_con);
    r := r || ('…y no se creó ningún intercambio|0|' || ((select count(*) from public.trades) - v_trades_antes));

    delete from public.user_cards where user_id = v_b and card_id = v_var;      -- ahora B NO la tiene
    v_msg_sin := pg_temp.err(v_a, 'public.create_trade(''' || v_b || ''', null, ''[{"card_id":"' || v_otra || '","quantity":1}]''::jsonb, ''[{"card_id":"' || v_var || '","quantity":1}]''::jsonb)');
    r := r || ('A pide la variante y B NO la tiene: el MISMO error (no revela quién la tiene)|' || v_msg_con || '|' || v_msg_sin);

    update public.cards set is_active = false where id = v_var;
    v_msg_inactiva := pg_temp.err(v_a, 'public.create_trade(''' || v_b || ''', null, ''[{"card_id":"' || v_otra || '","quantity":1}]''::jsonb, ''[{"card_id":"' || v_var || '","quantity":1}]''::jsonb)');
    r := r || ('Pedir la variante cuando está inactiva: el mismo error|' || v_msg_con || '|' || v_msg_inactiva);
    update public.cards set is_active = true where id = v_var;

    v_msg := pg_temp.err(v_a, 'public.create_trade(''' || v_b || ''', null, ''[{"card_id":"' || v_otra || '","quantity":1}]''::jsonb, ''[{"card_id":"' || v_base || '","quantity":1},{"card_id":"' || v_var || '","quantity":1}]''::jsonb)');
    r := r || ('Pedir una carta normal JUNTO con la variante: falla igual|' || v_msg_con || '|' || v_msg);
    r := r || ('…y no se creó ningún intercambio|0|' || ((select count(*) from public.trades) - v_trades_antes));

    -- ===== 2. Lo de siempre sigue igual =====
    v_j := pg_temp.como(v_a, 'public.create_trade(''' || v_b || ''', ''hola'', ''[{"card_id":"' || v_otra || '","quantity":1}]''::jsonb, ''[{"card_id":"' || v_base || '","quantity":1}]''::jsonb)');
    r := r || ('Pedir una carta NORMAL que B tiene pública: se crea|sí|' || case when v_j ? '__error' then 'no: ' || (v_j ->> '__error') else 'sí' end);
    r := r || ('…con sus dos lados guardados (1 ofrecida y 1 pedida)|2|' || (select count(*) from public.trade_items ti join public.trades t on t.id = ti.trade_id where t.sender_id = v_a and t.receiver_id = v_b and ti.card_id in (v_otra, v_base)));
    delete from public.trade_items where trade_id in (select id from public.trades where sender_id = v_a);
    delete from public.trades where sender_id = v_a;
    r := r || ('Pedir una carta que no existe: el mensaje de siempre|Una de las cartas pedidas ya no existe.|' || pg_temp.err(v_a, 'public.create_trade(''' || v_b || ''', null, ''[{"card_id":"' || v_otra || '","quantity":1}]''::jsonb, ''[{"card_id":"' || gen_random_uuid() || '","quantity":1}]''::jsonb)'));
    r := r || ('Pedir más copias de las que B tiene públicas: el mensaje de siempre|"VAR ' || v_s || ' Base" no tiene suficientes copias disponibles para intercambio.|' || pg_temp.err(v_a, 'public.create_trade(''' || v_b || ''', null, ''[{"card_id":"' || v_otra || '","quantity":1}]''::jsonb, ''[{"card_id":"' || v_base || '","quantity":5}]''::jsonb)'));
    r := r || ('Ofrecer más de lo que A tiene público: el mensaje de siempre|No puedes ofrecer esa cantidad de "VAR ' || v_s || ' Otra": solo tienes 2 copias disponibles para intercambio ahora mismo (contando lo ya comprometido en otras ofertas). Revisa la privacidad de esa carta en tu colección.|' || pg_temp.err(v_a, 'public.create_trade(''' || v_b || ''', null, ''[{"card_id":"' || v_otra || '","quantity":9}]''::jsonb, ''[]''::jsonb)'));
    r := r || ('Sin cartas ofrecidas: el mensaje de siempre|Elige al menos una carta para ofrecer.|' || pg_temp.err(v_a, 'public.create_trade(''' || v_b || ''', null, ''[]''::jsonb, ''[]''::jsonb)'));
    r := r || ('Proponerse un intercambio a uno mismo: el mensaje de siempre|No puedes proponerte un intercambio a ti mismo.|' || pg_temp.err(v_a, 'public.create_trade(''' || v_a || ''', null, ''[{"card_id":"' || v_otra || '","quantity":1}]''::jsonb, ''[]''::jsonb)'));
    perform pg_temp.como(v_b, 'public.block_user(''' || v_a || ''')');
    r := r || ('Con un bloqueo: el mensaje de siempre|No puedes proponer un intercambio con este jugador.|' || pg_temp.err(v_a, 'public.create_trade(''' || v_b || ''', null, ''[{"card_id":"' || v_otra || '","quantity":1}]''::jsonb, ''[]''::jsonb)'));
    delete from public.blocked_users where blocker_id = v_b;

    -- ===== 3. Ofrecer una variante =====
    v_j := pg_temp.como(v_a, 'public.create_trade(''' || v_b || ''', null, ''[{"card_id":"' || v_var || '","quantity":1}]''::jsonb, ''[]''::jsonb)');
    r := r || ('A ofrece la variante (sin pedir nada): se crea|sí|' || case when v_j ? '__error' then 'no: ' || (v_j ->> '__error') else 'sí' end);
    select id into v_trade from public.trades where sender_id = v_a and receiver_id = v_b and status = 'pendiente' order by created_at desc limit 1;
    r := r || ('B ve la variante dentro de la oferta, en su bandeja|1|' || pg_temp.nv(v_b, '(select count(*) from public.trade_items where trade_id = ''' || v_trade || ''' and card_id = ''' || v_var || ''')'));
    r := r || ('…y puede leer esa carta para mostrarla|1|' || pg_temp.nv(v_b, '(select count(*) from public.cards where id = ''' || v_var || ''')'));
    r := r || ('Antes de aceptar, B no tiene la variante|0|' || (select count(*) from public.user_cards where user_id = v_b and card_id = v_var));
    v_j := pg_temp.como(v_b, 'public.accept_trade(''' || v_trade || ''')');
    r := r || ('B acepta (accept_trade, sin tocar): sin error|nulo|' || coalesce(v_j ->> '__error', 'nulo'));
    r := r || ('La variante llegó a la colección de B|1|' || coalesce((select quantity::text from public.user_cards where user_id = v_b and card_id = v_var), '0'));
    r := r || ('Y A se quedó con una copia menos (4 → 3)|3|' || (select quantity from public.user_cards where user_id = v_a and card_id = v_var));

    -- ===== 4. Lo que se puede pedir a B no trae la variante =====
    perform public.increase_user_card(v_b, v_var, 1);
    update public.user_cards set public_quantity = 1 where user_id = v_b and card_id = v_var;   -- ahora B la tiene pública
    r := r || ('B tiene 2 cartas públicas distintas (la base y la variante)|2|' || (select count(*) from public.user_cards where user_id = v_b and public_quantity > 0 and card_id in (v_base, v_var)));
    r := r || ('Las que se pueden pedir (públicas y sin variante): solo la base|1|' || (select count(*) from public.user_cards uc join public.cards c on c.id = uc.card_id where uc.user_id = v_b and uc.public_quantity > 0 and c.variant_of is null and uc.card_id in (v_base, v_var)));
    r := r || ('…y es la base, no la variante|sí|' || case when (select min(uc.card_id::text) from public.user_cards uc join public.cards c on c.id = uc.card_id where uc.user_id = v_b and uc.public_quantity > 0 and c.variant_of is null and uc.card_id in (v_base, v_var)) = v_base::text then 'sí' else 'no' end);

    -- ===== 5. Permisos de create_trade (como la matriz aprobada) =====
    r := r || ('anon no ejecuta create_trade|no|' || case when has_function_privilege('anon', 'public.create_trade(uuid, text, jsonb, jsonb)', 'execute') then 'sí' else 'no' end);
    r := r || ('authenticated sí ejecuta create_trade|sí|' || case when has_function_privilege('authenticated', 'public.create_trade(uuid, text, jsonb, jsonb)', 'execute') then 'sí' else 'no' end);
    r := r || ('service_role sí ejecuta create_trade|sí|' || case when has_function_privilege('service_role', 'public.create_trade(uuid, text, jsonb, jsonb)', 'execute') then 'sí' else 'no' end);
    r := r || ('PUBLIC no tiene EXECUTE en create_trade|no|' || case when exists (
      select 1 from pg_proc p cross join lateral aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
      where p.oid = 'public.create_trade(uuid, text, jsonb, jsonb)'::regprocedure and a.grantee = 0 and a.privilege_type = 'EXECUTE') then 'sí' else 'no' end);
    r := r || ('create_trade sigue SECURITY DEFINER|sí|' || case when (select prosecdef from pg_proc where oid = 'public.create_trade(uuid, text, jsonb, jsonb)'::regprocedure) then 'sí' else 'no' end);
    r := r || ('accept_trade sigue como estaba (SECURITY DEFINER, authenticated sí, anon no)|sí, sí, no|' ||
      case when (select prosecdef from pg_proc where oid = 'public.accept_trade(uuid)'::regprocedure) then 'sí' else 'no' end || ', ' ||
      case when has_function_privilege('authenticated', 'public.accept_trade(uuid)', 'execute') then 'sí' else 'no' end || ', ' ||
      case when has_function_privilege('anon', 'public.accept_trade(uuid)', 'execute') then 'sí' else 'no' end);

    -- Deshace TODO lo de arriba (rollback interno a propósito).
    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;  -- un error de verdad: se muestra tal cual
      end if;
  end;

  -- No quedó nada.
  r := r || ('Sin datos: cuentas de prueba que quedaron|0|' || (select count(*) from auth.users where email like 'variante-%@prueba.local'));
  r := r || ('Sin datos: cartas de prueba que quedaron|0|' || (select count(*) from public.cards where slug like 'var-' || v_s || '%'));
  r := r || ('Sin datos: intercambios de prueba que quedaron|0|' || (select count(*) from public.trades where sender_id in (v_a, v_b) or receiver_id in (v_a, v_b)));
  r := r || ('Sin datos: cartas de jugadores de prueba que quedaron|0|' || (select count(*) from public.user_cards where user_id in (v_a, v_b)));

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

select * from pg_temp.prueba_variantes_secretas();
