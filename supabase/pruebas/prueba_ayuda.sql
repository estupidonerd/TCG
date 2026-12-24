-- ============================================================================
-- PRUEBA: Ayuda (2.17), migraciones 20261120000000_help_screen y 20261121000000_help_close_feedback.
-- Para el SQL Editor de PRUEBAS. NO DEJA DATOS: todo corre dentro de un bloque que siempre se deshace (rollback interno
-- provocado a propósito).
-- Se puede correr después de la primera migración o después de las dos: las filas de «inserción directa» esperan lo que
-- corresponde a cada momento y dicen cuál es.
-- ============================================================================

-- Ejecuta algo como un jugador (con su sesión) o como visitante (p_uid nulo) y devuelve «sin error» o el mensaje.
create or replace function pg_temp.como(p_uid uuid, p_sql text)
returns text
language plpgsql
as $$
begin
  perform set_config('request.jwt.claim.sub', coalesce(p_uid::text, ''), true);
  perform set_config('request.jwt.claims', case when p_uid is null then '' else json_build_object('sub', p_uid, 'role', 'authenticated')::text end, true);
  begin
    execute format('set local role %I', case when p_uid is null then 'anon' else 'authenticated' end);
    execute p_sql;
    execute 'reset role';
    return 'sin error';
  exception when others then
    execute 'reset role';
    return sqlerrm;
  end;
end;
$$;

create or replace function pg_temp.enviar(p_uid uuid, p_mensaje text, p_tipo text default 'falla', p_ruta text default '/coleccion', p_dispositivo text default 'Safari 18 · iOS · celular (iPhone)')
returns text
language sql
as $$
  select pg_temp.como(p_uid, format('select public.send_feedback(%L, %L, %L, %L)', p_tipo, p_mensaje, p_ruta, p_dispositivo));
$$;

create or replace function pg_temp.prueba_ayuda()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $$
declare
  a uuid := gen_random_uuid();
  b uuid := gen_random_uuid();
  v_cerrada boolean := not has_table_privilege('authenticated', 'public.feedback', 'insert');
  v_momento text;
  v_antes text;
  v_uuid text := gen_random_uuid()::text;
  txt text;
  i integer;
  r text[] := '{}';
begin
  v_momento := case when v_cerrada then 'tabla ya cerrada' else 'antes de cerrar la tabla' end;
  v_antes := (select count(*) from public.feedback) || ' · ' || (select count(*) from auth.users) || ' · ' ||
             (select coalesce(contact_email, 'sin correo') || ' · ' || coalesce(guide_pdf_url, 'sin pdf') from public.game_settings);

  begin
    insert into auth.users (id, email, raw_user_meta_data) values
      (a, 'ayuda-' || a || '@example.invalid', '{"full_name":"Prueba A"}'),
      (b, 'ayuda-' || b || '@example.invalid', '{"full_name":"Prueba B"}');

    -- ======================== EL LÍMITE DEL DÍA ========================
    txt := '';
    for i in 1..5 loop
      txt := txt || case when pg_temp.enviar(a, 'AYUDA-A ' || i) = 'sin error' then 'ok ' else 'NO ' end;
    end loop;
    r := r || ('A envía 5 reportes|ok ok ok ok ok |' || txt);
    r := r || ('El sexto de A falla con un mensaje claro|Ya enviaste 5 reportes hoy. Mañana puedes enviar más.|' || pg_temp.enviar(a, 'AYUDA-A 6'));
    r := r || ('B todavía puede enviar|sin error|' || pg_temp.enviar(b, 'AYUDA-B 1'));
    txt := '';
    for i in 1..6 loop
      txt := txt || case when pg_temp.enviar(null, 'AYUDA-VISITA ' || i) = 'sin error' then 'ok ' else 'NO ' end;
    end loop;
    r := r || ('Sin sesión se puede enviar, sin límite por jugador|ok ok ok ok ok ok |' || txt);
    update public.feedback set created_at = created_at - interval '1 day' where user_id = a;
    r := r || ('Al día siguiente A vuelve a poder|sin error|' || pg_temp.enviar(a, 'AYUDA-A otro día'));

    -- ======================== LO QUE SE GUARDA ========================
    r := r || ('Guarda quién, el tipo, la pantalla de origen y el dispositivo|true · falla · /coleccion · Safari 18 · iOS · celular (iPhone)|' ||
      (select (user_id = a)::text || ' · ' || type || ' · ' || page_path || ' · ' || device_info from public.feedback where message = 'AYUDA-A 1'));
    r := r || ('El de la visita queda sin cuenta|6|' || (select count(*) from public.feedback where user_id is null and message like 'AYUDA-VISITA%'));
    perform pg_temp.enviar(b, 'AYUDA-B largo', 'otro', '/' || repeat('r', 500), repeat('d', 500));
    r := r || ('El dispositivo y la pantalla se recortan a 300|300 · 300|' ||
      (select char_length(page_path) || ' · ' || char_length(device_info) from public.feedback where message = 'AYUDA-B largo'));
    r := r || ('Un tipo que no existe se rechaza|Elige el tipo de reporte.|' || pg_temp.enviar(b, 'x', 'queja'));
    r := r || ('Un mensaje vacío o de puros espacios se rechaza|Escribe un mensaje antes de enviar.|' || pg_temp.enviar(b, E'  \n\n '));
    r := r || ('Más de 1.000 caracteres se rechaza|El mensaje puede tener hasta 1.000 caracteres.|' || pg_temp.enviar(b, repeat('m', 1001)));
    r := r || ('Justo 1.000 sí pasa|sin error|' || pg_temp.enviar(b, repeat('m', 1000)));

    -- ======================== QUIÉN PUEDE QUÉ ========================
    r := r || ('Inserción directa (' || v_momento || ')|' ||
      case when v_cerrada then 'permission denied for table feedback' else 'sin error' end || '|' ||
      pg_temp.como(b, format('insert into public.feedback (user_id, type, page_path, message) values (%L, ''otro'', ''/'', ''directo'')', b)));
    r := r || ('Nadie del navegador lee los reportes (' || v_momento || ')|0|' ||
      (select case when pg_temp.como(b, 'do $x$ begin if exists (select 1 from public.feedback) then raise exception ''se leen''; end if; end $x$')
                     in ('sin error', 'permission denied for table feedback') then '0' else 'se leen' end));
    r := r || ('send_feedback: visitante y jugador sí; PUBLIC no; SECURITY DEFINER con search_path fijo|true · true · 0 · true|' ||
      has_function_privilege('anon', 'public.send_feedback(text, text, text, text)', 'execute')::text || ' · ' ||
      has_function_privilege('authenticated', 'public.send_feedback(text, text, text, text)', 'execute')::text || ' · ' ||
      (select count(*) from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
       where p.oid = 'public.send_feedback(text, text, text, text)'::regprocedure and x.grantee = 0) || ' · ' ||
      (select (prosecdef and proconfig = array['search_path=public'])::text from pg_proc where oid = 'public.send_feedback(text, text, text, text)'::regprocedure));

    -- ======================== AJUSTES ========================
    update public.game_settings set contact_email = 'ayuda@example.invalid',
      guide_pdf_url = 'https://x.supabase.co/storage/v1/object/public/card-images/guide/' || v_uuid || '.pdf';
    r := r || ('El correo y el PDF se leen, con y sin sesión|sin error · sin error|' ||
      pg_temp.como(a, 'select contact_email, guide_pdf_url from public.game_settings') || ' · ' ||
      pg_temp.como(null, 'select contact_email, guide_pdf_url from public.game_settings'));
    r := r || ('Nadie del navegador cambia los ajustes|permission denied for table game_settings · permission denied for table game_settings|' ||
      pg_temp.como(a, 'update public.game_settings set contact_email = ''otro@example.invalid''') || ' · ' ||
      pg_temp.como(null, 'update public.game_settings set guide_pdf_url = null'));
    begin
      update public.game_settings set guide_pdf_url = 'https://otro.sitio/guia.pdf';
      txt := 'se aceptó';
    exception when check_violation then txt := 'rechazado';
    end;
    begin
      update public.game_settings set contact_email = 'no es un correo';
      txt := txt || ' · se aceptó';
    exception when check_violation then txt := txt || ' · rechazado';
    end;
    r := r || ('Un PDF de fuera de la carpeta y un correo mal escrito se rechazan|rechazado · rechazado|' || txt);

    -- ======================== BORRAR LA CUENTA ========================
    perform public.delete_user_account(a, 'admin');
    r := r || ('Al borrar la cuenta de A se van sus reportes|0|' || (select count(*) from public.feedback where message like 'AYUDA-A%'));

    -- Deshace TODO lo de arriba (rollback interno a propósito).
    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;
      end if;
  end;

  r := r || ('Sin datos: reportes, cuentas y ajustes son los de antes|' || v_antes || '|' ||
             (select count(*) from public.feedback) || ' · ' || (select count(*) from auth.users) || ' · ' ||
             (select coalesce(contact_email, 'sin correo') || ' · ' || coalesce(guide_pdf_url, 'sin pdf') from public.game_settings));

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

select * from pg_temp.prueba_ayuda();
