-- ============================================================================
-- PRUEBA: al borrar una cuenta también se van los mensajes de intercambio que escribió (migración
-- 20261119000000_delete_trade_messages).
-- Para el SQL Editor de PRUEBAS. NO DEJA DATOS: todo corre dentro de un bloque que siempre se deshace (rollback interno
-- provocado a propósito). Crea cuentas de mentira y solo borra esas.
-- ============================================================================

create or replace function pg_temp.con_rol(p_rol text, p_sql text)
returns text
language plpgsql
as $$
begin
  begin
    execute format('set local role %I', p_rol);
    execute p_sql;
    execute 'reset role';
    return 'sin error';
  exception when others then
    execute 'reset role';
    return sqlerrm;
  end;
end;
$$;

create or replace function pg_temp.trueque(p_de uuid, p_para uuid, p_estado text, p_mensaje text)
returns uuid
language sql
as $$
  insert into public.trades (sender_id, receiver_id, status, message)
  values (p_de, p_para, p_estado::public.trade_status, p_mensaje) returning id;
$$;

-- Estado y mensaje de un intercambio: «estado · mensaje · remitente».
create or replace function pg_temp.ver(p_id uuid)
returns text
language sql
as $$
  select coalesce((select status::text || ' · ' || coalesce(message, 'sin mensaje') || ' · ' ||
                          case when sender_id is null then 'sin remitente' else 'con remitente' end
                   from public.trades where id = p_id), 'ya no existe');
$$;

create or replace function pg_temp.prueba_borrar()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $$
declare
  a uuid := gen_random_uuid();
  b uuid := gen_random_uuid();
  c uuid := gen_random_uuid();
  t_ab uuid; t_ab_pend uuid; t_ba uuid; t_ac uuid; t_cb uuid; t_bc uuid;
  v_admin uuid;
  v_antes text;
  j jsonb;
  r text[] := '{}';
begin
  v_antes := (select count(*) from auth.users) || ' · ' || (select count(*) from public.trades) || ' · ' ||
             (select count(*) from public.trades where message is not null) || ' · ' || (select count(*) from public.account_deletions);

  begin
    insert into auth.users (id, email, raw_user_meta_data) values
      (a, 'borrar-' || a || '@example.invalid', '{"full_name":"Prueba A"}'),
      (b, 'borrar-' || b || '@example.invalid', '{"full_name":"Prueba B"}'),
      (c, 'borrar-' || c || '@example.invalid', '{"full_name":"Prueba C"}');

    t_ab := pg_temp.trueque(a, b, 'aceptado', 'MSG-A aceptado');
    t_ab_pend := pg_temp.trueque(a, b, 'pendiente', 'MSG-A pendiente');
    t_ac := pg_temp.trueque(a, c, 'rechazado', 'MSG-A rechazado');
    t_ba := pg_temp.trueque(b, a, 'aceptado', 'MSG-B para A');
    t_cb := pg_temp.trueque(c, b, 'aceptado', 'MSG-C para B');
    insert into public.decks (user_id, name) values (a, 'Mazo de A'), (b, 'Mazo de B');
    insert into public.contacts (user_id, contact_user_id, nickname) values (a, b, 'B'), (b, a, 'Apodo de A');
    insert into public.feedback (user_id, type, page_path, message) values (a, 'otro', '/', 'feedback de A'), (b, 'otro', '/', 'feedback de B');

    j := public.delete_user_account(a, 'admin');
    r := r || ('Al borrar A se vacían sus 3 mensajes|3|' || coalesce(j ->> 'trade_messages_deleted', '—'));
    r := r || ('No queda ningún mensaje escrito por A|0|' || (select count(*) from public.trades where message like 'MSG-A%'));
    r := r || ('Su intercambio aceptado sigue en el historial de B, sin mensaje|aceptado · sin mensaje · sin remitente|' || pg_temp.ver(t_ab));
    r := r || ('El pendiente queda cancelado y sin mensaje|cancelado · sin mensaje · sin remitente|' || pg_temp.ver(t_ab_pend));
    r := r || ('El rechazado, igual, sin mensaje|rechazado · sin mensaje · sin remitente|' || pg_temp.ver(t_ac));
    r := r || ('El mensaje que B le escribió a A se queda (es de B)|aceptado · MSG-B para A · con remitente|' || pg_temp.ver(t_ba));
    r := r || ('Los intercambios entre otros no se tocan|aceptado · MSG-C para B · con remitente|' || pg_temp.ver(t_cb));
    r := r || ('De A no quedan mazos, feedback, contactos (ni en la lista de B) ni perfil|0 · 0 · 0 · 0|' ||
      (select count(*) from public.decks where user_id = a or name = 'Mazo de A') || ' · ' ||
      (select count(*) from public.feedback where message = 'feedback de A') || ' · ' ||
      (select count(*) from public.contacts where user_id = a or contact_user_id = a) || ' · ' ||
      (select count(*) from public.profiles where id = a));
    r := r || ('Lo de B sigue|1 · 1|' || (select count(*) from public.decks where user_id = b) || ' · ' ||
      (select count(*) from public.feedback where user_id = b));
    j := public.delete_user_account(a, 'admin');
    r := r || ('Reintentar el borrado no falla ni toca nada más|0 · MSG-B para A|' || coalesce(j ->> 'trade_messages_deleted', '—') || ' · ' ||
      (select message from public.trades where id = t_ba));

    j := public.delete_user_account(b, 'player');
    r := r || ('Al borrar también B se van sus mensajes|1|' || coalesce(j ->> 'trade_messages_deleted', '—'));
    r := r || ('…y los intercambios entre A y B desaparecen enteros|ya no existe · ya no existe|' || pg_temp.ver(t_ab) || ' · ' || pg_temp.ver(t_ba));
    r := r || ('…el de C para B queda con el mensaje de C|aceptado · MSG-C para B · con remitente|' || pg_temp.ver(t_cb));

    r := r || ('Nadie del navegador puede borrar cuentas|permission denied for function delete_user_account · permission denied for function delete_user_account|' ||
      pg_temp.con_rol('anon', format('select public.delete_user_account(%L)', c)) || ' · ' ||
      pg_temp.con_rol('authenticated', format('select public.delete_user_account(%L)', c)));
    update public.profiles set is_admin = true where id = c;
    begin
      perform public.delete_user_account(c, 'admin');
      r := r || ('Una cuenta admin no se borra|rechazado|se borró'::text);
    exception when others then
      r := r || ('Una cuenta admin no se borra|rechazado|rechazado'::text);
    end;

    -- Deshace TODO lo de arriba (rollback interno a propósito).
    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;
      end if;
  end;

  r := r || ('Sin datos: cuentas, intercambios, mensajes y borrados contados son los de antes|' || v_antes || '|' ||
             (select count(*) from auth.users) || ' · ' || (select count(*) from public.trades) || ' · ' ||
             (select count(*) from public.trades where message is not null) || ' · ' || (select count(*) from public.account_deletions));

  return query
  select k::integer,
         split_part(r[k], '|', 1),
         split_part(r[k], '|', 2),
         split_part(r[k], '|', 3),
         case when split_part(r[k], '|', 2) = split_part(r[k], '|', 3) then 'OK' else 'FALLA' end
  from generate_subscripts(r, 1) as k
  order by k;
end;
$$;

select * from pg_temp.prueba_borrar();
