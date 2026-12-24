-- ============================================================================
-- PRUEBA: Patreon (migración 20261122000000_patreon).
-- Para el SQL Editor de PRUEBAS. NO DEJA DATOS: todo corre dentro de un bloque que siempre se deshace
-- (rollback interno provocado a propósito), incluidos los cambios a tus reglas, niveles y medallas y
-- las identidades de Discord de mentira. Correos y nombres inventados.
--
--   1. Verificación automática por nivel, medallas y estado del botón.
--   2. Reparto el último día del mes, «extra», 0 sobres y cantidad editable.
--   3. Regla de honor: conflicto, popup, asignar (fraude), correo bloqueado y rechazo.
--   4. Correcciones del correo, pendientes e importaciones (vista previa y aplicar).
--   5. Marcados de antes, Discord, niveles a mano.
--   6. Permisos, borrado de cuenta y que no queda nada.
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

-- Una sentencia como jugador (o anon): su error, o «sin error».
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

-- Lo que llaman las acciones del admin: su error, o «sin error».
create or replace function pg_temp.err_servicio(p_sql text)
returns text
language plpgsql
as $fn$
begin
  execute p_sql;
  return 'sin error';
exception when others then
  return sqlerrm;
end;
$fn$;

create or replace function pg_temp.ir_a(p_texto text)
returns void
language sql
as $fn$
  update public.game_settings
  set test_clock_offset_minutes = round(extract(epoch from ((p_texto::timestamp at time zone 'America/Bogota') - now())) / 60)::integer
  where id = true;
$fn$;

create or replace function pg_temp.pedir(p_uid uuid, p_correo text, p_nombre text default 'Nombre Prueba')
returns text
language plpgsql
as $fn$
declare
  v jsonb;
begin
  v := pg_temp.como(p_uid, format('public.request_patron_check(%L, %L)', p_nombre, p_correo));
  return coalesce(v ->> '__error', v ->> 'state');
end;
$fn$;

create or replace function pg_temp.estado(p_uid uuid)
returns jsonb
language sql
as $fn$
  select pg_temp.como(p_uid, 'public.my_patron_status()');
$fn$;

-- nivel / is_patron
create or replace function pg_temp.nivel(p_uid uuid)
returns text
language sql
as $fn$
  select coalesce(patron_tier, 'ninguno') || '/' || is_patron::text from public.profiles where id = p_uid;
$fn$;

-- Niveles de medalla de prueba que tiene (1 = Patreon … 4 = Heraldo).
create or replace function pg_temp.medallas(p_uid uuid)
returns text
language sql
as $fn$
  select coalesce(string_agg(m.level_order::text, '' order by m.level_order), 'ninguna')
  from public.user_medals um join public.medals m on m.id = um.medal_id
  where um.user_id = p_uid and m.name like 'PT %';
$fn$;

create or replace function pg_temp.solicitud(p_uid uuid)
returns text
language sql
as $fn$
  select status || coalesce(':' || reason, '') from public.patron_requests where user_id = p_uid
  order by case status when 'conflict' then 0 when 'review' then 1 when 'pending' then 2 else 3 end,
           coalesce(reviewed_at, created_at) desc, id
  limit 1;
$fn$;

create or replace function pg_temp.guardados(p_rule uuid, p_user uuid)
returns text
language sql
as $fn$
  select coalesce((select stored_count::text || case when is_active then '' else ' (pausada)' end
                   from public.pack_rule_players where rule_id = p_rule and user_id = p_user), 'sin fila');
$fn$;

create or replace function pg_temp.m(p_correo text, p_nivel text, p_discord text default null, p_motivo text default null)
returns jsonb
language sql
as $fn$
  select jsonb_build_object('email', p_correo, 'name', 'CSV ' || split_part(p_correo, '@', 1), 'discord', p_discord,
                            'patreon_tier', coalesce(p_nivel, 'Raro'), 'amount', 5, 'tier', p_nivel, 'reason', p_motivo);
$fn$;

create or replace function pg_temp.prueba_patreon()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $fn$
#variable_conflict use_column
declare
  r text[] := '{}';
  t text := substr(md5(random()::text), 1, 6);
  adm uuid := gen_random_uuid();
  a uuid := gen_random_uuid();   -- acólito
  b uuid := gen_random_uuid();   -- reclama el correo de A
  c uuid := gen_random_uuid();   -- tercero
  d uuid := gen_random_uuid();   -- gratis
  e uuid := gen_random_uuid();   -- todavía no está en el CSV
  g uuid := gen_random_uuid();   -- entra tarde en el mes
  h uuid := gen_random_uuid();   -- heraldo que luego sale
  i uuid := gen_random_uuid();   -- iniciado
  mo uuid := gen_random_uuid();  -- moneda distinta
  l uuid := gen_random_uuid();   -- marcado de antes, su correo está en el CSV
  nn uuid := gen_random_uuid();  -- marcado de antes, sin coincidencia
  p uuid := gen_random_uuid();   -- Discord: pierde
  q uuid := gen_random_uuid();   -- Discord: gana
  rr uuid := gen_random_uuid();  -- conflicto que se rechaza
  correos text[];
  c_set uuid := gen_random_uuid();
  pt uuid;
  familia uuid;
  med1 uuid; med2 uuid; med3 uuid; med4 uuid;
  r_gratis uuid := gen_random_uuid();
  r_ini uuid := gen_random_uuid();
  r_aco uuid := gen_random_uuid();
  r_her uuid := gen_random_uuid();
  base jsonb;
  csv1 jsonb;
  csv2 jsonb;
  csv3 jsonb;
  v jsonb;
  w jsonb;
  v_id uuid;
  v_antes text;
  v_reloj text;
  v_cuentas bigint;
  v_vinculos bigint;
  v_reglas bigint;
begin
  select allow_test_clock::text || '/' || test_clock_offset_minutes::text into v_reloj from public.game_settings where id = true;
  select count(*) into v_cuentas from public.profiles;
  select count(*) into v_vinculos from public.patron_links;
  select count(*) into v_reglas from public.pack_rules;

  begin
    -- ===== Datos (todo se deshace al final) =====
    update public.game_settings set allow_test_clock = true, schedule_timezone = 'America/Bogota' where id = true;
    perform pg_temp.ir_a('2027-03-05 12:00');
    update public.pack_rules set is_active = false where true;
    delete from public.patron_requests where true;
    delete from public.patron_links where true;
    delete from public.patron_csv_members where true;
    delete from public.patron_import_runs where true;
    update public.profiles set patron_tier = null, is_patron = false where true;

    insert into auth.users (id, email, raw_user_meta_data)
    select x.id, 'temp-' || x.k || '-' || t || '@example.invalid', jsonb_build_object('full_name', 'PT ' || x.k)
    from (values (adm,'adm'), (a,'a'), (b,'b'), (c,'c'), (d,'d'), (e,'e'), (g,'g'), (h,'h'), (i,'i'), (mo,'mo'),
                 (l,'l'), (nn,'nn'), (p,'p'), (q,'q'), (rr,'rr')) as x(id, k);
    update public.profiles set is_admin = true where id = adm;

    insert into public.card_sets (id, name, slug, is_active) values (c_set, 'PT ' || t, 'pt-' || t, true);
    insert into public.cards (id, set_id, slug, name, rarity, power, sort_order, is_active)
    values (gen_random_uuid(), c_set, 'pt-' || t, 'PT ' || t, 'comun', 1, 99800, true);
    insert into public.pack_types (name, cards_count, rarity_weights, allowed_set_ids)
    values ('PT Sobre ' || t, 1, '{"comun":100}', array[c_set]) returning id into pt;

    insert into public.medal_families (slug, name) values ('pt-' || t, 'PT Patreon ' || t) returning id into familia;
    insert into public.medals (slug, name, is_automatic, family_id, level_order) values ('pt1-' || t, 'PT Patreon ' || t, false, familia, 1) returning id into med1;
    insert into public.medals (slug, name, is_automatic, family_id, level_order) values ('pt2-' || t, 'PT Iniciado ' || t, false, familia, 2) returning id into med2;
    insert into public.medals (slug, name, is_automatic, family_id, level_order) values ('pt3-' || t, 'PT Acólito ' || t, false, familia, 3) returning id into med3;
    insert into public.medals (slug, name, is_automatic, family_id, level_order) values ('pt4-' || t, 'PT Heraldo ' || t, false, familia, 4) returning id into med4;
    update public.patron_tier_medals set medal_id = case game_tier when 'gratis' then med1 when 'iniciado' then med2 when 'acolito' then med3 else med4 end where true;

    -- Una regla por nivel, el último día del mes.
    for v in select * from jsonb_array_elements(jsonb_build_array(
      jsonb_build_object('id', r_gratis, 'tier', 'gratis', 'q', 0), jsonb_build_object('id', r_ini, 'tier', 'iniciado', 'q', 1),
      jsonb_build_object('id', r_aco, 'tier', 'acolito', 'q', 2), jsonb_build_object('id', r_her, 'tier', 'heraldo', 'q', 3)))
    loop
      perform public.admin_save_pack_rule(adm, (v ->> 'id')::uuid, jsonb_build_object('name', 'PT ' || (v ->> 'tier') || ' ' || t,
        'pack_type_id', pt, 'audience', 'patrons', 'patron_tier', v ->> 'tier', 'cadence', 'monthly', 'day_of_month', 0,
        'quantity', (v ->> 'q')::integer));
    end loop;
    r := r || ('Último día: desde el 5 de marzo es el 31; desde el 31, el 30 de abril|2027-03-31 · 2027-04-30|' ||
      (public.pack_schedule_next('monthly', 0, null, public.game_now()) at time zone 'America/Bogota')::date || ' · ' ||
      (public.pack_schedule_next('monthly', 0, null, '2027-03-31 00:00'::timestamp at time zone 'America/Bogota') at time zone 'America/Bogota')::date);
    r := r || ('Una regla «Solo Patreons» exige nivel|Elige el nivel de Patreon.|' || pg_temp.err_servicio(format(
      'select public.admin_save_pack_rule(%L, %L, %L::jsonb)', adm, gen_random_uuid(),
      jsonb_build_object('name', 'x', 'pack_type_id', pt, 'audience', 'patrons', 'cadence', 'monthly', 'day_of_month', 0))));
    r := r || ('Cantidad 0 solo en reglas de nivel|La cantidad de sobres va de 1 a 1000.|' || pg_temp.err_servicio(format(
      'select public.admin_save_pack_rule(%L, %L, %L::jsonb)', adm, gen_random_uuid(),
      jsonb_build_object('name', 'x', 'pack_type_id', pt, 'audience', 'everyone', 'cadence', 'monthly', 'day_of_month', 0, 'quantity', 0))));

    base := jsonb_build_array(
      pg_temp.m('paga-a-' || t || '@example.invalid', 'acolito'),
      pg_temp.m('gratis-d-' || t || '@example.invalid', 'gratis'),
      pg_temp.m('tarde-g-' || t || '@example.invalid', 'acolito'),
      pg_temp.m('heraldo-h-' || t || '@example.invalid', 'heraldo'),
      pg_temp.m('ini-i-' || t || '@example.invalid', 'iniciado'),
      pg_temp.m('euros-' || t || '@example.invalid', null, null, 'moneda_distinta'));
    csv1 := base;
    r := r || ('Un archivo sin nadie con nivel no cambia nada|El archivo no tiene ningún miembro con nivel. No se cambió nada.|' ||
      pg_temp.err_servicio(format('select public.patron_csv_apply(%L, %L::jsonb)', adm, '[]')));
    perform public.patron_csv_apply(adm, csv1);

    -- ======================== 1. VERIFICACIÓN AUTOMÁTICA ========================
    r := r || ('A verifica con un correo del CSV: se activa sola|patron · acolito/true · 123|' ||
      pg_temp.pedir(a, '  PAGA-A-' || t || '@Example.invalid ') || ' · ' || pg_temp.nivel(a) || ' · ' || pg_temp.medallas(a));
    r := r || ('Gratis: medalla Patreon y nada más|patron · gratis/true · 1|' ||
      pg_temp.pedir(d, 'gratis-d-' || t || '@example.invalid') || ' · ' || pg_temp.nivel(d) || ' · ' || pg_temp.medallas(d));
    r := r || ('Heraldo: los cuatro niveles|patron · 1234|' || pg_temp.pedir(h, 'heraldo-h-' || t || '@example.invalid') || ' · ' || pg_temp.medallas(h));
    r := r || ('Iniciado: Patreon e Iniciado|patron · 12|' || pg_temp.pedir(i, 'ini-i-' || t || '@example.invalid') || ' · ' || pg_temp.medallas(i));
    r := r || ('Ya es Patreon: no puede solicitar otra vez|Ya eres Patreon.|' || pg_temp.pedir(a, 'otro-' || t || '@example.invalid'));
    v := pg_temp.estado(a);
    r := r || ('Tarjeta de gracias: nivel y fecha del próximo reparto|acolito · 2027-03-31|' || (v ->> 'tier') || ' · ' || (v ->> 'next_pack_day'));
    r := r || ('Moneda distinta: queda pendiente con su motivo|pending · pending:moneda_distinta|' ||
      pg_temp.pedir(mo, 'euros-' || t || '@example.invalid') || ' · ' || pg_temp.solicitud(mo));
    r := r || ('No está en el CSV: queda pendiente|pending · pending:no_csv|' ||
      pg_temp.pedir(e, 'nuevo-e-' || t || '@example.invalid', 'Eva') || ' · ' || pg_temp.solicitud(e));
    v := pg_temp.estado(e);
    r := r || ('El mensaje lleva nombre, código y correo|true|' || (
      v ->> 'message' like 'Hola, soy Eva.%' and v ->> 'message' like '%' || (select player_code from public.profiles where id = e) || '%'
      and v ->> 'message' like '%nuevo-e-' || t || '@example.invalid%')::text);
    r := r || ('Correo mal escrito se rechaza|Escribe un correo válido.|' || pg_temp.pedir(c, 'sin-arroba'));

    -- ======================== 2. SOBRES ========================
    w := pg_temp.como(d, 'public.get_my_pack_schedules()');
    r := r || ('Regla con 0 sobres: el jugador no ve nada|0|' || jsonb_array_length(w));
    perform public.admin_set_pack_extra(adm, r_gratis, 1);
    w := pg_temp.como(d, 'public.get_my_pack_schedules()');
    r := r || ('Con extra, la de 0 sobres sí se ve|1|' || jsonb_array_length(w));
    perform public.admin_set_pack_extra(adm, r_gratis, 0);
    v := public.admin_set_pack_extra(adm, r_aco, 5);
    r := r || ('El extra queda en la próxima fecha de reparto|2027-03-31 · 5|' || (v ->> 'due_day') || ' · ' || (v ->> 'quantity'));
    perform pg_temp.ir_a('2027-03-20 12:00');
    r := r || ('G entra tarde en el mes|patron · 0|' || pg_temp.pedir(g, 'tarde-g-' || t || '@example.invalid') || ' · ' || pg_temp.guardados(r_aco, g));
    perform pg_temp.ir_a('2027-04-03 12:00');
    perform pg_temp.como(a, 'public.get_my_pack_schedules()');
    perform pg_temp.como(g, 'public.get_my_pack_schedules()');
    perform pg_temp.como(i, 'public.get_my_pack_schedules()');
    r := r || ('Entran después del reparto y reciben 2 + 5 (también quien entró tarde)|7 · 7|' || pg_temp.guardados(r_aco, a) || ' · ' || pg_temp.guardados(r_aco, g));
    r := r || ('El extra de acólito no le llega a otro nivel|1|' || pg_temp.guardados(r_ini, i));
    select x ->> 'quantity' || ' · ' || (x ->> 'due_day') into v_antes from jsonb_array_elements(public.admin_pack_extras(adm)) x where x ->> 'rule_id' = r_aco::text;
    r := r || ('El extra vuelve a 0 en la fecha siguiente|0 · 2027-04-30|' || v_antes);
    perform pg_temp.ir_a('2027-05-02 12:00');
    perform pg_temp.como(g, 'public.get_my_pack_schedules()');
    r := r || ('El extra se sumó una sola vez (7 + 2)|9|' || pg_temp.guardados(r_aco, g));
    perform public.admin_save_pack_rule(adm, r_aco, jsonb_build_object('name', 'PT acolito ' || t, 'pack_type_id', pt,
      'audience', 'patrons', 'patron_tier', 'acolito', 'cadence', 'monthly', 'day_of_month', 0, 'quantity', 4));
    r := r || ('Cambiar la cantidad: lo vencido con la vieja (7 + 2) y la nueva queda copiada|9 · 4|' || pg_temp.guardados(r_aco, a) || ' · ' ||
      (select quantity from public.pack_rule_players where rule_id = r_aco and user_id = a));
    r := r || ('No se puede cambiar el nivel de una regla con jugadores|No se puede cambiar el nivel de una regla que ya tiene jugadores. Crea otra regla.|' ||
      pg_temp.err_servicio(format('select public.admin_save_pack_rule(%L, %L, %L::jsonb)', adm, r_aco,
        jsonb_build_object('name', 'x', 'pack_type_id', pt, 'audience', 'patrons', 'patron_tier', 'heraldo', 'cadence', 'monthly', 'day_of_month', 0))));

    -- ======================== 3. REGLA DE HONOR ========================
    perform public.award_medal(b, med1, null); -- B traía la medalla de antes.
    r := r || ('B usa el correo de A sin Discord que decida: se suspenden las dos|conflict · conflict:conflicto · conflict:conflicto|' ||
      pg_temp.pedir(b, 'paga-a-' || t || '@example.invalid') || ' · ' || pg_temp.solicitud(a) || ' · ' || pg_temp.solicitud(b));
    r := r || ('Suspendida: sin nivel ni is_patron, las medallas y lo guardado siguen|ninguno/false · 123 · 9 (pausada)|' ||
      pg_temp.nivel(a) || ' · ' || pg_temp.medallas(a) || ' · ' || pg_temp.guardados(r_aco, a));
    r := r || ('Popup para las dos|conflict · conflict|' || (pg_temp.estado(a) ->> 'popup') || ' · ' || (pg_temp.estado(b) ->> 'popup'));
    perform pg_temp.como(a, 'public.mark_patron_notice_seen()');
    r := r || ('Visto: no vuelve a salir|sin popup|' || coalesce(pg_temp.estado(a) ->> 'popup', 'sin popup'));
    v := public.admin_patron_bar(adm);
    r := r || ('La barra del admin avisa del conflicto|2|' || (v ->> 'conflicts'));
    select x into v from jsonb_array_elements(public.admin_patron_overview(adm) -> 'requests') x where x ->> 'user_id' = b::text;
    r := r || ('«Por resolver» muestra motivo, datos del CSV y la otra cuenta|conflicto · acolito · PT a|' ||
      (v ->> 'reason') || ' · ' || (v -> 'csv' ->> 'tier') || ' · ' || (v -> 'others' -> 0 ->> 'name'));
    v := public.admin_assign_patron_email(adm, 'paga-a-' || t || '@example.invalid', a, null, 'Es de A');
    r := r || ('El admin asigna el correo a A|acolito · 1|' || (v ->> 'tier') || ' · ' || (v ->> 'losers'));
    r := r || ('A recupera nivel y sobres|acolito/true · 123 · 9|' || pg_temp.nivel(a) || ' · ' || pg_temp.medallas(a) || ' · ' || pg_temp.guardados(r_aco, a));
    r := r || ('B pierde la medalla, con registro|ninguna · rejected:correo_asignado_a_otra_cuenta · 1|' || pg_temp.medallas(b) || ' · ' ||
      pg_temp.solicitud(b) || ' · ' || (select count(*) from public.patron_medal_log where user_id = b));
    r := r || ('Correo bloqueado: un tercero va a revisión sin tocar a A|review · review:correo_bloqueado · acolito/true|' ||
      pg_temp.pedir(c, 'paga-a-' || t || '@example.invalid') || ' · ' || pg_temp.solicitud(c) || ' · ' || pg_temp.nivel(a));
    r := r || ('En revisión no puede corregir|Tu solicitud está en revisión con el equipo.|' || pg_temp.pedir(c, 'x-' || t || '@example.invalid'));
    select id into v_id from public.patron_requests where user_id = c and status = 'review';
    perform public.review_patron_request(adm, v_id, false, null, null, null, 'No es tu correo');
    r := r || ('Rechazada: espera 3 días|Todavía no puedes volver a intentarlo. Hay que esperar 3 días desde el rechazo.|' ||
      pg_temp.pedir(c, 'z-' || t || '@example.invalid'));
    v := pg_temp.estado(c);
    r := r || ('La pantalla dice cuándo|rejected · 2027-05-05|' || (v ->> 'state') || ' · ' || (v ->> 'retry_day'));
    perform pg_temp.ir_a('2027-05-05 13:00');
    r := r || ('Pasados 3 días puede reintentar|pending|' || pg_temp.pedir(c, 'z-' || t || '@example.invalid'));

    -- ======================== 4. CORRECCIONES E IMPORTACIONES ========================
    r := r || ('Corregir el correo: tres veces al día|pending · pending · pending|' ||
      pg_temp.pedir(e, 'e1-' || t || '@example.invalid', 'Eva') || ' · ' ||
      pg_temp.pedir(e, 'e2-' || t || '@example.invalid', 'Eva') || ' · ' ||
      pg_temp.pedir(e, 'e3-' || t || '@example.invalid', 'Eva'));
    r := r || ('La cuarta no|Ya corregiste tu solicitud 3 veces hoy. Intenta mañana.|' || pg_temp.pedir(e, 'e4-' || t || '@example.invalid', 'Eva'));
    r := r || ('Reenviar lo mismo no cuenta ni falla|pending · 0|' || pg_temp.pedir(e, 'e3-' || t || '@example.invalid', 'Eva') || ' · ' ||
      (pg_temp.estado(e) ->> 'corrections_left'));
    perform pg_temp.ir_a('2027-05-06 09:00');
    r := r || ('Al día siguiente vuelve a poder|pending · 1|' || pg_temp.pedir(e, 'nuevo-e-' || t || '@example.invalid', 'Eva') || ' · ' ||
      (select count(*) from public.patron_requests where user_id = e));

    update public.profiles set is_patron = true where id in (l, nn); -- marcados de antes, sin verificar
    v := public.admin_patron_overview(adm);
    r := r || ('Marcados de antes: salen como sin verificar|2|' || jsonb_array_length(v -> 'unverified'));

    csv2 := jsonb_build_array(
      pg_temp.m('paga-a-' || t || '@example.invalid', 'heraldo'),
      pg_temp.m('gratis-d-' || t || '@example.invalid', 'gratis'),
      pg_temp.m('tarde-g-' || t || '@example.invalid', 'acolito'),
      pg_temp.m('ini-i-' || t || '@example.invalid', 'acolito'),
      pg_temp.m('nuevo-e-' || t || '@example.invalid', 'iniciado'),
      pg_temp.m('temp-l-' || t || '@example.invalid', 'iniciado'),
      pg_temp.m('euros-' || t || '@example.invalid', null, null, 'moneda_distinta'));
    v_antes := pg_temp.nivel(a) || pg_temp.nivel(e) || pg_temp.nivel(h) || pg_temp.solicitud(e) ||
      (select count(*) from public.patron_csv_members) || '-' || (select count(*) from public.patron_import_runs) || '-' ||
      (select count(*) from public.patron_links) || pg_temp.medallas(a);
    v := public.patron_csv_preview(adm, csv2);
    r := r || ('Vista previa: se mantienen, suben, entran, salen y solicitudes resueltas|2 · 2 · 2 · 1 · 1|' ||
      (v ->> 'kept') || ' · ' || jsonb_array_length(v -> 'up') || ' · ' || jsonb_array_length(v -> 'entering') || ' · ' ||
      jsonb_array_length(v -> 'leaving') || ' · ' || (v ->> 'requests_resolved'));
    r := r || ('La vista previa nombra a quien sale|PT h|' || (v -> 'leaving' -> 0 ->> 'name'));
    r := r || ('La vista previa no guarda nada|true|' || (v_antes = pg_temp.nivel(a) || pg_temp.nivel(e) || pg_temp.nivel(h) || pg_temp.solicitud(e) ||
      (select count(*) from public.patron_csv_members) || '-' || (select count(*) from public.patron_import_runs) || '-' ||
      (select count(*) from public.patron_links) || pg_temp.medallas(a))::text);
    perform public.patron_csv_apply(adm, csv2);
    r := r || ('El pendiente se aprueba solo al importar un CSV que lo incluye|iniciado/true · 12|' || pg_temp.nivel(e) || ' · ' || pg_temp.medallas(e));
    r := r || ('Sube de nivel: recibe el nuevo|heraldo/true · 1234|' || pg_temp.nivel(a) || ' · ' || pg_temp.medallas(a));
    r := r || ('Cambia de regla sin perder lo guardado|9 (pausada) · 0 · acolito/true|' || pg_temp.guardados(r_aco, a) || ' · ' || pg_temp.guardados(r_her, a) || ' · ' || pg_temp.nivel(i));
    r := r || ('Quien ya no aparece pierde el nivel, conserva medallas y sobres|ninguno/false · 1234 · 6 (pausada)|' ||
      pg_temp.nivel(h) || ' · ' || pg_temp.medallas(h) || ' · ' || pg_temp.guardados(r_her, h));
    v := pg_temp.como(h, format('public.claim_scheduled_pack(%L)', (select id from public.pack_rule_players where rule_id = r_her and user_id = h)));
    r := r || ('Y puede abrir lo guardado|sin error · 5|' || coalesce(v ->> '__error', 'sin error') || ' · ' || (v ->> 'stored_count'));
    r := r || ('El botón vuelve a «Soy Patreon»|none|' || (pg_temp.estado(h) ->> 'state'));
    r := r || ('Marcado de antes con correo en el CSV: vínculo y nivel|iniciado/true · auto|' || pg_temp.nivel(l) || ' · ' ||
      (select source from public.patron_links where user_id = l));
    r := r || ('Sin coincidencia: no se le quita nada|ninguno/true · 1|' || pg_temp.nivel(nn) || ' · ' ||
      jsonb_array_length(public.admin_patron_overview(adm) -> 'unverified'));
    r := r || ('Aprobar a mano sin correo|approved · iniciado/true|' || (public.review_patron_request(adm,
      (select id from public.patron_requests where user_id = mo and status = 'pending'), true, 'iniciado') ->> 'status') || ' · ' || pg_temp.nivel(mo));
    v := public.admin_patron_bar(adm);
    r := r || ('La barra cuenta los días del CSV|0|' || (v ->> 'csv_days'));
    perform pg_temp.ir_a('2027-06-10 09:00');
    v := public.admin_patron_bar(adm);
    r := r || ('CSV viejo: la barra lo dice|35|' || (v ->> 'csv_days'));
    perform pg_temp.como(a, 'public.get_my_pack_schedules()');
    r := r || ('Con CSV viejo los sobres siguen llegando|3|' || pg_temp.guardados(r_her, a));

    -- ======================== 5. CONFLICTO RECHAZADO, DISCORD Y A MANO ========================
    r := r || ('Otro conflicto|conflict · ninguno/false|' || pg_temp.pedir(rr, 'tarde-g-' || t || '@example.invalid') || ' · ' || pg_temp.nivel(g));
    perform public.review_patron_request(adm, (select id from public.patron_requests where user_id = rr and status = 'conflict'), false, null, null, null, null);
    r := r || ('Rechazar al que reclamaba devuelve el nivel a quien lo tenía|acolito/true · approved|' || pg_temp.nivel(g) || ' · ' || pg_temp.solicitud(g));

    -- Identidades de Discord como las guarda Supabase. El nombre para mostrar (global_name) de P imita al dueño:
    -- no debe contar. Q solo trae «name», con el sufijo.
    insert into auth.identities (provider_id, user_id, provider, identity_data, created_at, updated_at)
    select 'pt-' || t || '-' || x.k, x.id, 'discord', x.data, now(), now()
    from (values
      ('i', i, '{"full_name":"el.dueno","name":"el.dueno#0","custom_claims":{"global_name":"Dueño"}}'::jsonb),
      ('p', p, '{"full_name":"otra","name":"otra#0","custom_claims":{"global_name":"El.Dueno"}}'::jsonb),
      ('e', e, '{"full_name":"nadie","name":"nadie#0"}'::jsonb),
      ('q', q, '{"name":"La_Verdadera#0"}'::jsonb)) as x(k, id, data);
    r := r || ('Discord sale de la identidad: usuario, sin nombre para mostrar|el.dueno · otra · la_verdadera · ninguno|' ||
      public.patron_discord_norm(public.patron_discord_username(i)) || ' · ' ||
      public.patron_discord_norm(public.patron_discord_username(p)) || ' · ' ||
      public.patron_discord_norm(public.patron_discord_username(q)) || ' · ' ||
      coalesce(public.patron_discord_username(c), 'ninguno'));
    csv3 := jsonb_build_array(
      pg_temp.m('paga-a-' || t || '@example.invalid', 'heraldo'),
      pg_temp.m('gratis-d-' || t || '@example.invalid', 'gratis'),
      pg_temp.m('tarde-g-' || t || '@example.invalid', 'acolito'),
      pg_temp.m('ini-i-' || t || '@example.invalid', 'acolito', 'El.Dueno'),
      pg_temp.m('nuevo-e-' || t || '@example.invalid', 'iniciado', 'La_Verdadera#0042'),
      pg_temp.m('temp-l-' || t || '@example.invalid', 'iniciado'));
    perform public.patron_csv_apply(adm, csv3);
    r := r || ('Discord: gana quien ya lo tenía; el otro queda rechazado|rejected · acolito/true|' ||
      pg_temp.pedir(p, 'ini-i-' || t || '@example.invalid') || ' · ' || pg_temp.nivel(i));
    r := r || ('Con aviso para el rechazado|discord_rejected|' || (pg_temp.estado(p) ->> 'popup'));
    r := r || ('Discord: gana quien reclama; quien lo tenía pierde nivel y medalla|patron · iniciado/true · ninguno/false · ninguna|' ||
      pg_temp.pedir(q, 'nuevo-e-' || t || '@example.invalid') || ' · ' || pg_temp.nivel(q) || ' · ' || pg_temp.nivel(e) || ' · ' || pg_temp.medallas(e));
    r := r || ('Y queda con su aviso y el registro|rejected:discord_otra_cuenta · discord_rejected · 2|' || pg_temp.solicitud(e) || ' · ' ||
      (pg_temp.estado(e) ->> 'popup') || ' · ' || (select count(*) from public.patron_medal_log where user_id = e));

    perform public.admin_set_patron_tier(adm, nn, 'iniciado');
    r := r || ('Nivel a mano sin correo|iniciado/true · 12|' || pg_temp.nivel(nn) || ' · ' || pg_temp.medallas(nn));
    v := public.patron_csv_apply(adm, csv3);
    r := r || ('El siguiente CSV lo quita (no tiene correo)|ninguno/false · true|' || pg_temp.nivel(nn) || ' · ' ||
      (exists (select 1 from jsonb_array_elements(v -> 'leaving') x where x ->> 'name' = 'PT nn'))::text);
    perform public.admin_set_patron_tier(adm, nn, 'heraldo');
    perform public.admin_set_patron_tier(adm, nn, null);
    r := r || ('Quitar a mano borra el vínculo y deja las medallas|ninguno/false · 0 · 1234|' || pg_temp.nivel(nn) || ' · ' ||
      (select count(*) from public.patron_links where user_id = nn) || ' · ' || pg_temp.medallas(nn));
    -- ----- Fijado a mano -----
    perform public.admin_assign_patron_email(adm, 'tarde-g-' || t || '@example.invalid', g, 'heraldo', null, true);
    v := public.patron_csv_apply(adm, csv3);
    r := r || ('Fijado: el CSV dice Acólito y sigue en Heraldo|heraldo/true|' || pg_temp.nivel(g));
    r := r || ('Y la vista no lo cuenta como cambio|0|' ||
      (select count(*) from jsonb_array_elements((v -> 'down') || (v -> 'leaving')) x where x ->> 'name' = 'PT g'));
    perform public.review_patron_request(adm, (select id from public.patron_requests where user_id = c and status = 'pending'),
      true, 'acolito', null, null, null, true);
    perform public.patron_csv_apply(adm, csv3);
    r := r || ('Aprobado y fijado sin correo: el CSV no se lo quita|acolito/true|' || pg_temp.nivel(c));
    select x into v from jsonb_array_elements(public.admin_patron_overview(adm) -> 'pinned') x where x ->> 'user_id' = g::text;
    r := r || ('La lista de fijados dice quién y cuándo|PT adm · true · heraldo|' || (v ->> 'pinned_by') || ' · ' ||
      ((v ->> 'pinned_at') is not null)::text || ' · ' || (v ->> 'tier'));
    perform public.admin_release_patron_pin(adm, g);
    r := r || ('Soltar no cambia nada hoy|heraldo/true|' || pg_temp.nivel(g));
    perform public.patron_csv_apply(adm, csv3);
    r := r || ('Desde el siguiente CSV vuelve a mandar la lista|acolito/true|' || pg_temp.nivel(g));
    r := r || ('Soltar dos veces avisa|Esa cuenta no tiene un nivel fijado.|' ||
      pg_temp.err_servicio(format('select public.admin_release_patron_pin(%L, %L)', adm, g)));
    perform public.admin_set_patron_tier(adm, c, null);
    r := r || ('Quitar a mano un fijado borra el vínculo|ninguno/false · 0|' || pg_temp.nivel(c) || ' · ' ||
      (select count(*) from public.patron_links where user_id = c));

    perform public.set_patron(adm, array[d], false);
    r := r || ('set_patron sigue funcionando: quitar borra el nivel|ninguno/false|' || pg_temp.nivel(d));
    select x into v from jsonb_array_elements(public.admin_search_patrons(adm, 'temp-a-' || t)) x;
    r := r || ('Buscar jugador por correo|PT a · heraldo|' || (v ->> 'player') || ' · ' || (v ->> 'tier'));

    -- ======================== 6. PERMISOS Y BORRADO ========================
    r := r || ('Sin sesión no se puede pedir|permission denied for function request_patron_check|' ||
      pg_temp.err_sentencia(null, 'select public.request_patron_check(''x'', ''x@example.invalid'')', 'anon'));
    r := r || ('Un jugador no llama las funciones del admin|permission denied for function patron_csv_apply|' ||
      pg_temp.err_sentencia(a, format('select public.patron_csv_apply(%L, %L::jsonb)', adm, '[]')));
    r := r || ('Ni las internas|permission denied for function patron_apply_tier|' ||
      pg_temp.err_sentencia(a, format('select public.patron_apply_tier(%L, %L)', a, 'heraldo')));
    r := r || ('Ni lee las tablas|permission denied for table patron_links · permission denied for table patron_csv_members · permission denied for table patron_requests|' ||
      pg_temp.err_sentencia(a, 'select * from public.patron_links') || ' · ' || pg_temp.err_sentencia(a, 'select * from public.patron_csv_members') || ' · ' ||
      pg_temp.err_sentencia(a, 'select * from public.patron_requests'));
    r := r || ('Ni se pone el nivel|permission denied for table profiles|' ||
      pg_temp.err_sentencia(a, format('update public.profiles set patron_tier = %L where id = %L', 'heraldo', a)));
    r := r || ('Las funciones del admin revisan el id|No autorizado: se requiere acceso de administrador.|' ||
      pg_temp.err_servicio(format('select public.admin_patron_overview(%L)', a)));
    perform public.delete_user_account(a, 'system');
    r := r || ('Borrar la cuenta se lleva solicitudes y vínculo|0 · 0|' ||
      (select count(*) from public.patron_requests where user_id = a) || ' · ' || (select count(*) from public.patron_links where user_id = a));

    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;
      end if;
  end;

  r := r || ('Sin datos: las cuentas, vínculos y reglas son los de antes|' || v_cuentas || ' · ' || v_vinculos || ' · ' || v_reglas || '|' ||
    (select count(*) from public.profiles) || ' · ' || (select count(*) from public.patron_links) || ' · ' || (select count(*) from public.pack_rules));
  r := r || ('El reloj de pruebas quedó como estaba|' || v_reloj || '|' || (select allow_test_clock::text || '/' || test_clock_offset_minutes::text from public.game_settings where id = true));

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

select * from pg_temp.prueba_patreon();
