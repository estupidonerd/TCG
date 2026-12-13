-- ============================================================================
-- PRUEBA: bloqueos y su privacidad (pantalla /ajustes). Para el SQL Editor de PRUEBAS.
-- NO CAMBIA NINGUNA TABLA NI FUNCIÓN: solo las usa. NO DEJA DATOS: todo corre dentro de un
-- bloque que siempre se deshace (rollback interno provocado a propósito). Crea tres cuentas
-- de mentira (A, B y C) dentro de ese bloque y las simula con el rol `authenticated` y un
-- `auth.uid()` fijo, igual que los demás scripts; no toca a ningún jugador real.
--
--   1. Bloquear (block_user): A bloquea a B; B no ve la fila, no ve ningún bloqueo suyo, y sus
--      amigos no cambian. El intercambio pendiente entre A y B queda «cancelado» (es lo único que
--      ve B) y nada dice que fue un bloqueo.
--   2. Lo que puede hacer cada uno con la tabla: A ve solo sus filas; B no ve las de A; A borra
--      solo las suyas (no las de B); B no puede borrar las de A; nadie inserta directo.
--   3. Desbloquear (borrar la propia fila): B no nota nada, y el intercambio cancelado NO se
--      restaura.
--   4. Mensajes: proponer un intercambio estando bloqueados da el MISMO mensaje en los dos
--      sentidos, y deja de darlo al desbloquear.
--   5. Permisos: anon no lee ni bloquea.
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

create or replace function pg_temp.nv(p_uid uuid, p_sql text)
returns text
language sql
as $$
  select pg_temp.como(p_uid, p_sql) #>> '{}';
$$;

-- Borra filas de blocked_users COMO ese jugador (con RLS) y dice cuántas borró.
create or replace function pg_temp.borrar(p_uid uuid, p_where text)
returns integer
language plpgsql
as $$
declare
  v_n integer;
begin
  perform set_config('request.jwt.claim.sub', p_uid::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  execute 'delete from public.blocked_users where ' || p_where;
  get diagnostics v_n = row_count;
  execute 'reset role';
  return v_n;
exception when others then
  execute 'reset role';
  raise;
end;
$$;

create or replace function pg_temp.prueba_bloqueos()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $$
declare
  v_a uuid := gen_random_uuid();
  v_b uuid := gen_random_uuid();
  v_c uuid := gen_random_uuid();
  v_trade uuid;
  v_j jsonb;
  v_msg_ab text;
  v_msg_ba text;
  v_msg_libre text;
  v_contactos_b integer;
  v_trades_b integer;
  v_msg text;
  r text[] := '{}';
begin
  begin
    -- Tres cuentas de mentira (el perfil lo crea el disparador de siempre).
    insert into auth.users (id, email, raw_user_meta_data) values
      (v_a, 'bloqueo-a-' || v_a || '@prueba.local', '{"full_name":"Prueba A"}'),
      (v_b, 'bloqueo-b-' || v_b || '@prueba.local', '{"full_name":"Prueba B"}'),
      (v_c, 'bloqueo-c-' || v_c || '@prueba.local', '{"full_name":"Prueba C"}');
    r := r || ('Las tres cuentas de mentira tienen perfil|3|' || (select count(*) from public.profiles where id in (v_a, v_b, v_c)));

    -- B tiene a A guardado como amigo, y hay un intercambio pendiente A -> B.
    insert into public.contacts (user_id, contact_user_id) values (v_b, v_a), (v_a, v_b);
    insert into public.trades (sender_id, receiver_id, status) values (v_a, v_b, 'pendiente') returning id into v_trade;
    v_contactos_b := pg_temp.nv(v_b, '(select count(*) from public.contacts)');
    v_trades_b := pg_temp.nv(v_b, '(select count(*) from public.trades)');

    -- ===== 1. A bloquea a B =====
    v_j := pg_temp.como(v_a, 'public.block_user(''' || v_b || ''')');
    r := r || ('A bloquea a B con block_user: sin error|nulo|' || coalesce(v_j ->> '__error', 'nulo'));
    r := r || ('A ve su bloqueo|1|' || pg_temp.nv(v_a, '(select count(*) from public.blocked_users)'));
    r := r || ('B NO ve ninguna fila de blocked_users (ni la que lo nombra)|0|' || pg_temp.nv(v_b, '(select count(*) from public.blocked_users)'));
    r := r || ('B no puede buscar la fila de A ni por su propio id|0|' || pg_temp.nv(v_b, '(select count(*) from public.blocked_users where blocked_id = ''' || v_b || ''')'));
    r := r || ('Los amigos de B no cambiaron (B sigue teniendo a A)|' || v_contactos_b || '|' || pg_temp.nv(v_b, '(select count(*) from public.contacts)'));
    r := r || ('A perdió a B de SUS amigos|0|' || (select count(*) from public.contacts where user_id = v_a and contact_user_id = v_b));
    r := r || ('El intercambio pendiente quedó cancelado|cancelado|' || (select status from public.trades where id = v_trade));
    r := r || ('B ve el mismo número de intercambios (solo cambió su estado, sin ningún campo de bloqueo)|' || v_trades_b || '|' || pg_temp.nv(v_b, '(select count(*) from public.trades)'));
    r := r || ('La fila de intercambio que ve B no trae nada de bloqueos|no|' || case when (pg_temp.como(v_b, '(select to_jsonb(t) from public.trades t limit 1)'))::text ilike '%block%' then 'sí' else 'no' end);

    -- ===== 2. Qué puede hacer cada uno con la tabla =====
    v_j := pg_temp.como(v_b, 'public.block_user(''' || v_c || ''')');          -- B bloquea a C (fila de B)
    v_j := pg_temp.como(v_a, 'public.block_user(''' || v_c || ''')');          -- A bloquea a C
    r := r || ('A ve solo sus 2 bloqueos (B y C), no el de B hacia C|2|' || pg_temp.nv(v_a, '(select count(*) from public.blocked_users)'));
    r := r || ('B ve solo el suyo (hacia C)|1|' || pg_temp.nv(v_b, '(select count(*) from public.blocked_users)'));
    r := r || ('A intenta borrar la fila de B hacia C: borra 0|0|' || pg_temp.borrar(v_a, 'blocker_id = ''' || v_b || ''''));
    r := r || ('…y la fila de B sigue ahí|1|' || (select count(*) from public.blocked_users where blocker_id = v_b));
    r := r || ('B intenta borrar la fila de A hacia B: borra 0|0|' || pg_temp.borrar(v_b, 'blocker_id = ''' || v_a || ''''));
    r := r || ('…y la fila de A sigue ahí|2|' || (select count(*) from public.blocked_users where blocker_id = v_a));
    v_j := pg_temp.como(v_a, '(with i as (insert into public.blocked_users (blocker_id, blocked_id) values (''' || v_a || ''', ''' || gen_random_uuid() || ''') returning 1) select count(*) from i)');
    r := r || ('Nadie inserta directo en la tabla (solo con block_user)|error|' || case when v_j ? '__error' then 'error' else 'pudo' end);
    v_j := pg_temp.como(v_a, 'public.block_user(''' || v_a || ''')');
    r := r || ('Nadie puede bloquearse a sí mismo|No puedes bloquearte a ti mismo.|' || coalesce(v_j ->> '__error', 'pudo'));

    -- ===== 4a. Mensajes mientras están bloqueados (los dos sentidos dan el mismo) =====
    v_msg_ab := coalesce(pg_temp.como(v_a, 'public.create_trade(''' || v_b || ''', ''hola'', ''[]''::jsonb, ''[]''::jsonb)') ->> '__error', 'sin error');
    v_msg_ba := coalesce(pg_temp.como(v_b, 'public.create_trade(''' || v_a || ''', ''hola'', ''[]''::jsonb, ''[]''::jsonb)') ->> '__error', 'sin error');
    r := r || ('Proponer con un bloqueo, A a B: mensaje genérico|No puedes proponer un intercambio con este jugador.|' || v_msg_ab);
    r := r || ('Proponer con un bloqueo, B a A: EL MISMO mensaje (no revela quién bloqueó)|' || v_msg_ab || '|' || v_msg_ba);

    -- ===== 3. Desbloquear =====
    r := r || ('A desbloquea a B (borra su fila): borra 1|1|' || pg_temp.borrar(v_a, 'blocker_id = ''' || v_a || ''' and blocked_id = ''' || v_b || ''''));
    r := r || ('Quedan los demás bloqueos de A (C)|1|' || (select count(*) from public.blocked_users where blocker_id = v_a));
    r := r || ('B sigue sin ver ninguna fila de A después de desbloquear|0|' || pg_temp.nv(v_b, '(select count(*) from public.blocked_users where blocker_id = ''' || v_a || ''')'));
    r := r || ('Desbloquear NO restaura el intercambio cancelado|cancelado|' || (select status from public.trades where id = v_trade));
    r := r || ('…ni crea ninguno nuevo|1|' || (select count(*) from public.trades where (sender_id = v_a and receiver_id = v_b) or (sender_id = v_b and receiver_id = v_a)));
    r := r || ('Los amigos de A no se restauran (A sigue sin tener a B)|0|' || (select count(*) from public.contacts where user_id = v_a and contact_user_id = v_b));
    r := r || ('Los amigos de B siguen igual|' || v_contactos_b || '|' || pg_temp.nv(v_b, '(select count(*) from public.contacts)'));

    -- ===== 4b. Después de desbloquear, ese mensaje ya no sale =====
    v_msg_libre := coalesce(pg_temp.como(v_a, 'public.create_trade(''' || v_b || ''', ''hola'', ''[]''::jsonb, ''[]''::jsonb)') ->> '__error', 'sin error');
    r := r || ('Proponer después de desbloquear: ya no da el mensaje del bloqueo (falla por otra cosa, como no ofrecer cartas)|sí|' || case when v_msg_libre <> v_msg_ab then 'sí' else 'no' end);

    -- ===== 5. Permisos =====
    execute 'set local role anon';
    begin
      select count(*)::text into v_msg from public.blocked_users;
    exception when insufficient_privilege then
      v_msg := '0';
    end;
    execute 'reset role';
    r := r || ('anon no ve ninguna fila de blocked_users (por permisos o por RLS)|0|' || v_msg);
    r := r || ('anon no ejecuta block_user|no|' || case when has_function_privilege('anon', 'public.block_user(uuid)', 'execute') then 'sí' else 'no' end);
    r := r || ('authenticated sí ejecuta block_user|sí|' || case when has_function_privilege('authenticated', 'public.block_user(uuid)', 'execute') then 'sí' else 'no' end);
    r := r || ('No existe ninguna función unblock_user (el desbloqueo es el borrado por RLS)|0|' || (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = 'unblock_user'));

    -- Deshace TODO lo de arriba (rollback interno a propósito).
    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;  -- un error de verdad: se muestra tal cual
      end if;
  end;

  -- No quedó nada.
  r := r || ('Sin datos: cuentas de prueba que quedaron|0|' || (select count(*) from auth.users where email like 'bloqueo-%@prueba.local'));
  r := r || ('Sin datos: bloqueos de prueba que quedaron|0|' || (select count(*) from public.blocked_users where blocker_id in (v_a, v_b, v_c)));
  r := r || ('Sin datos: intercambios de prueba que quedaron|0|' || (select count(*) from public.trades where sender_id in (v_a, v_b, v_c) or receiver_id in (v_a, v_b, v_c)));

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

select * from pg_temp.prueba_bloqueos();
