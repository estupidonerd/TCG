-- ============================================================================
-- PRUEBA: permisos de escritura del perfil (migración 20261125000000_profile_write_grants).
-- Para el SQL Editor de PRUEBAS. NO DEJA DATOS: todo corre dentro de un bloque que siempre se deshace.
-- ============================================================================

create or replace function pg_temp.como(p_uid uuid, p_sql text)
returns jsonb
language plpgsql
as $fn$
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
$fn$;

create or replace function pg_temp.err(p_uid uuid, p_sql text)
returns text
language sql
as $fn$
  select coalesce(pg_temp.como(p_uid, p_sql) ->> '__error', 'sin error');
$fn$;

-- Una sentencia como jugador (o como anon si p_rol = 'anon'): su error, o «sin error».
create or replace function pg_temp.err_sentencia(p_uid uuid, p_sql text, p_rol text default 'authenticated')
returns text
language plpgsql
as $fn$
begin
  perform set_config('request.jwt.claim.sub', coalesce(p_uid::text, ''), true);
  perform set_config('request.jwt.claims', case when p_uid is null then '' else json_build_object('sub', p_uid, 'role', p_rol)::text end, true);
  begin
    execute 'set local role ' || p_rol;
    execute p_sql;
    execute 'reset role';
    return 'sin error';
  exception when others then
    execute 'reset role';
    return sqlerrm;
  end;
end;
$fn$;

-- Lo que llaman las acciones del admin (sin sesión de jugador): su error, o «sin error».
create or replace function pg_temp.prueba_permisos_perfil()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $fn$
#variable_conflict use_column
declare
  r text[] := '{}';
  t text := substr(md5(random()::text), 1, 6);
  a uuid := gen_random_uuid();
  b uuid := gen_random_uuid();
  v jsonb;
  q record;
  v_cuentas bigint;
  negado constant text := 'permission denied for table profiles';
begin
  select count(*) into v_cuentas from public.profiles;

  begin
    insert into auth.users (id, email, raw_user_meta_data)
    select x.id, 'temp-' || x.k || '-' || t || '@example.invalid', jsonb_build_object('full_name', 'PP ' || x.k)
    from (values (a, 'a'), (b, 'b')) as x(id, k);
    r := r || ('El registro sigue creando el perfil con su nombre y sin foto|PP a · sin foto|' ||
      (select display_name || ' · ' || coalesce(avatar_url, 'sin foto') from public.profiles where id = a));

    for q in
      select * from (values ('A', a, a), ('A sobre B', a, b), ('B', b, b), ('B sobre A', b, a)) as x(quien, actor, objetivo)
    loop
      r := r || (q.quien || ': no escribe la foto|' || negado || '|' ||
        pg_temp.err_sentencia(q.actor, format('update public.profiles set avatar_url = %L where id = %L', 'x', q.objetivo)));
      r := r || (q.quien || ': no escribe el nombre|' || negado || '|' ||
        pg_temp.err_sentencia(q.actor, format('update public.profiles set display_name = %L where id = %L', 'x', q.objetivo)));
    end loop;
    r := r || ('Sin sesión no escribe|' || negado || '|' ||
      pg_temp.err_sentencia(null, format('update public.profiles set display_name = %L where id = %L', 'x', a), 'anon'));
    r := r || ('Nada cambió|PP a · PP b|' || (select string_agg(display_name, ' · ' order by display_name) from public.profiles where id in (a, b)));

    v := to_jsonb(pg_temp.err_sentencia(a, format('update public.profiles set trade_default = %L where id = %L', 'privadas', a)));
    -- Ninguna otra columna del perfil, propia ni ajena.
    r := r || ('Ninguna otra columna se puede modificar|ninguna|' || coalesce((
      select string_agg(c.column_name::text, ', ' order by c.column_name::text)
      from information_schema.columns c
      where c.table_schema = 'public' and c.table_name = 'profiles' and c.column_name not in ('trade_default', 'has_seen_welcome')
        and pg_temp.err_sentencia(a, format('update public.profiles set %I = %I where id = %L', c.column_name, c.column_name, a)) <> negado
    ), 'ninguna'));
    r := r || ('No puede crear filas|new row violates row-level security policy for table "profiles"|' ||
      pg_temp.err_sentencia(a, 'insert into public.profiles (id, player_code, is_patron) values (gen_random_uuid(), ''ZZZZZZZZ'', true)'));
    r := r || ('Ni reescribir la suya insertando encima|true|' || (pg_temp.err_sentencia(a, format(
      'insert into public.profiles (id, player_code) values (%L, ''ZZZZZZZZ'') on conflict (id) do update set is_admin = true', a)) <> 'sin error')::text);
    v := to_jsonb(pg_temp.err_sentencia(a, format('delete from public.profiles where id = %L', a)));
    r := r || ('Ni borrarla|1|' || (select count(*) from public.profiles where id = a));
    r := r || ('Sigue sin ser admin ni Patreon|false · false|' || (select is_admin::text || ' · ' || is_patron::text from public.profiles where id = a));

    r := r || ('La preferencia de intercambio se sigue guardando|sin error · privadas|' || (v #>> '{}') || ' · ' ||
      (select trade_default::text from public.profiles where id = a));
    v := pg_temp.como(b, format('(select display_name from public.get_public_profiles(array[%L::uuid]))', a));
    r := r || ('Los demás siguen viendo el nombre|PP a|' || coalesce(v #>> '{}', v ->> '__error', 'nada'));

    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;
      end if;
  end;

  r := r || ('Sin datos: las cuentas son las de antes|' || v_cuentas || '|' || (select count(*) from public.profiles));
  r := r || ('No queda ninguna foto guardada|0|' || (select count(*) from public.profiles where avatar_url is not null));

  return query
  select k::integer,
         split_part(r[k], '|', 1),
         split_part(r[k], '|', 2),
         split_part(r[k], '|', 3),
         case when split_part(r[k], '|', 2) = split_part(r[k], '|', 3) then 'OK' else 'FALLA' end
  from generate_subscripts(r, 1) as k
  order by k;
end;
$fn$;

select * from pg_temp.prueba_permisos_perfil();
