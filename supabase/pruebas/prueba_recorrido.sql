-- ============================================================================
-- PRUEBA: avisos vistos del recorrido de bienvenida (migración 20261124000000_welcome_tour).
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
create or replace function pg_temp.prueba_recorrido()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $fn$
#variable_conflict use_column
declare
  r text[] := '{}';
  t text := substr(md5(random()::text), 1, 6);
  a uuid := gen_random_uuid();
  b uuid := gen_random_uuid();
  v_antes text;
  v_filas bigint;
  v_cuentas bigint;
begin
  select count(*) into v_filas from public.user_notices;
  select count(*) into v_cuentas from public.profiles;

  begin
    insert into auth.users (id, email, raw_user_meta_data)
    select x.id, 'temp-' || x.k || '-' || t || '@example.invalid', jsonb_build_object('full_name', 'RB ' || x.k)
    from (values (a, 'a'), (b, 'b')) as x(id, k);

    r := r || ('Al principio no lo ha visto|false|' || (pg_temp.como(a, 'public.has_seen_notice(''welcome_tour'')') #>> '{}'));
    perform pg_temp.como(a, 'public.mark_notice_seen(''welcome_tour'')');
    r := r || ('Marcado: ya lo vio|true|' || (pg_temp.como(a, 'public.has_seen_notice(''welcome_tour'')') #>> '{}'));
    r := r || ('La marca es solo suya|false|' || (pg_temp.como(b, 'public.has_seen_notice(''welcome_tour'')') #>> '{}'));
    r := r || ('Cada aviso va por separado|false|' || (pg_temp.como(a, 'public.has_seen_notice(''season_prize:1'')') #>> '{}'));
    update public.user_notices set seen_at = '2026-12-01 12:00+00' where user_id = a;
    perform pg_temp.como(a, 'public.mark_notice_seen(''welcome_tour'')');
    r := r || ('Marcar otra vez no duplica ni cambia la fecha|1 · 2026-12-01|' ||
      (select count(*)::text || ' · ' || max((seen_at at time zone 'UTC')::date)::text from public.user_notices where user_id = a));
    r := r || ('Una clave rara se rechaza|Ese aviso no existe.|' || pg_temp.err(a, 'public.mark_notice_seen(''Con Espacios'')'));
    r := r || ('Sin sesión no se puede marcar|permission denied for function mark_notice_seen|' ||
      pg_temp.err_sentencia(null, 'select public.mark_notice_seen(''welcome_tour'')', 'anon'));
    r := r || ('Ni consultar|permission denied for function has_seen_notice|' ||
      pg_temp.err_sentencia(null, 'select public.has_seen_notice(''welcome_tour'')', 'anon'));
    r := r || ('El jugador no lee la tabla|permission denied for table user_notices|' || pg_temp.err_sentencia(a, 'select * from public.user_notices'));
    r := r || ('Ni escribe en ella|permission denied for table user_notices|' ||
      pg_temp.err_sentencia(a, format('insert into public.user_notices (user_id, notice_key) values (%L, ''x'')', b)));
    perform public.delete_user_account(a, 'system');
    r := r || ('Borrar la cuenta borra sus avisos|0|' || (select count(*) from public.user_notices where user_id = a));

    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;
      end if;
  end;

  r := r || ('Sin datos: avisos y cuentas como antes|' || v_filas || ' · ' || v_cuentas || '|' ||
    (select count(*) from public.user_notices) || ' · ' || (select count(*) from public.profiles));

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

select * from pg_temp.prueba_recorrido();
