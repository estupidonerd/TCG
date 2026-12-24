-- ============================================================================
-- PRUEBA: sobres automáticos (migración 20261113000000_auto_packs).
-- Para el SQL Editor de PRUEBAS. NO DEJA DATOS: todo corre dentro de un bloque que siempre se deshace
-- (rollback interno provocado a propósito). Crea jugadores, cartas, tipos de sobre y reglas de mentira,
-- apaga dentro del bloque las reglas y medallas que ya hubiera y mueve el reloj de pruebas solo ahí dentro.
--
--   1. Fechas: mensual, cada N días, zona horaria y fecha de inicio.
--   2. Regla para todos: aviso previo con el número exacto, creación idempotente, primer sobre de inmediato.
--   3. Lo que ve el jugador; acumulación, máximo y tope de 240.
--   4. Reclamar: entrega, registro, errores, medallas y que no toca los canjes.
--   5. Apagar y pausar sin reponer; quitar (nunca vuelve sola).
--   6. Patrons: marcar, quitar, volver y reemplazar la lista.
--   7. Lista de correos, personalizadas y masivo.
--   8. Tipos de sobre archivados y en uso.
--   9. Permisos, privacidad, borrado de cuentas y que no queda nada.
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

create or replace function pg_temp.guardados(p_rule uuid, p_user uuid)
returns text
language sql
as $fn$
  select coalesce((select stored_count::text from public.pack_rule_players where rule_id = p_rule and user_id = p_user), 'sin fila');
$fn$;

create or replace function pg_temp.fila(p_rule uuid, p_user uuid)
returns uuid
language sql
as $fn$
  select id from public.pack_rule_players where rule_id = p_rule and user_id = p_user;
$fn$;

create or replace function pg_temp.reloj(p_dias numeric)
returns void
language sql
as $fn$
  update public.game_settings set test_clock_offset_minutes = round(p_dias * 1440)::integer where id = true;
$fn$;

create or replace function pg_temp.bog(p_texto text)
returns timestamptz
language sql
as $fn$
  select p_texto::timestamp at time zone 'America/Bogota';
$fn$;

create or replace function pg_temp.fecha(p_ts timestamptz)
returns text
language sql
as $fn$
  select to_char(p_ts at time zone 'America/Bogota', 'YYYY-MM-DD HH24:MI');
$fn$;

create or replace function pg_temp.prueba_sobres_auto()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $fn$
#variable_conflict use_column
declare
  r text[] := '{}';
  v_tag text := substr(md5(random()::text), 1, 6);
  adm uuid := gen_random_uuid();
  j1 uuid := gen_random_uuid();
  j2 uuid := gen_random_uuid();
  j3 uuid := gen_random_uuid();
  nueva uuid := gen_random_uuid();
  tarde uuid := gen_random_uuid();
  c_set uuid := gen_random_uuid();
  c_vacio uuid := gen_random_uuid();
  p1 uuid;
  p2 uuid;
  p_vacio uuid;
  p_arch uuid;
  medalla uuid;
  r_todos uuid := gen_random_uuid();
  r_nuevos uuid := gen_random_uuid();
  r_patrons uuid := gen_random_uuid();
  r_lista uuid := gen_random_uuid();
  r_futura uuid := gen_random_uuid();
  r_mes uuid := gen_random_uuid();
  fila_p uuid := gen_random_uuid();
  fila_d uuid := gen_random_uuid();
  d_todos jsonb;
  v jsonb;
  w jsonb;
  v_cuentas integer;
  v_filas integer;
  v_canjes bigint;
  v_antes text;
  v_reloj text;
  v_reglas bigint;
  v_programaciones bigint;
begin
  select allow_test_clock::text || '/' || test_clock_offset_minutes::text into v_reloj from public.game_settings where id = true;
  select count(*) into v_reglas from public.pack_rules;
  select count(*) into v_programaciones from public.pack_rule_players;

  begin
    -- ===== Datos (todo se deshace al final) =====
    update public.game_settings set allow_test_clock = true, test_clock_offset_minutes = 0, schedule_timezone = 'America/Bogota' where id = true;
    update public.pack_rules set is_active = false;
    -- Las medallas que ya haya pueden regalar cartas al reclamar y descuadrar los conteos: se apagan aquí dentro.
    update public.medals set is_active = false;
    -- Las cuentas que ya sean Patreons entrarían en los conteos de «Reemplazar»: se desmarcan aquí dentro.
    update public.profiles set is_patron = false where is_patron;

    insert into auth.users (id, email, raw_user_meta_data) values
      (adm,'temp-adm-' || v_tag || '@example.invalid', '{"full_name":"SA Admin"}'),
      (j1, 'temp-j1-' || v_tag || '@example.invalid', '{"full_name":"SA Uno"}'),
      (j2, 'temp-j2-' || v_tag || '@example.invalid', '{"full_name":"SA Dos"}'),
      (j3, 'temp-j3-' || v_tag || '@example.invalid', '{"full_name":"SA Tres"}');
    update public.profiles set is_admin = true where id = adm;

    insert into public.card_sets (id, name, slug, is_active) values
      (c_set, 'SA ' || v_tag, 'sa-' || v_tag, true), (c_vacio, 'SA vacío ' || v_tag, 'sav-' || v_tag, true);
    insert into public.cards (id, set_id, slug, name, rarity, power, sort_order, is_active)
    select gen_random_uuid(), c_set, 'sa-' || v_tag || '-' || g, 'SA ' || v_tag || ' ' || g, 'comun', 1, 99700 + g, true
    from generate_series(1, 3) g;

    insert into public.pack_types (name, cards_count, rarity_weights, allowed_set_ids)
      values ('SA Sobre ' || v_tag, 2, '{"comun":100}', array[c_set]) returning id into p1;
    insert into public.pack_types (name, cards_count, rarity_weights, allowed_set_ids, image_url, skin)
      values ('SA Dorado ' || v_tag, 1, '{"comun":100}', array[c_set], 'https://ejemplo.invalid/sobre.png', 'dorado') returning id into p2;
    insert into public.pack_types (name, cards_count, rarity_weights, allowed_set_ids)
      values ('SA Vacío ' || v_tag, 1, '{"comun":100}', array[c_vacio]) returning id into p_vacio;
    insert into public.pack_types (name, cards_count, rarity_weights, allowed_set_ids, archived_at)
      values ('SA Archivado ' || v_tag, 1, '{"comun":100}', array[c_set], now()) returning id into p_arch;
    insert into public.medals (slug, name, is_automatic, auto_rule)
      values ('sa-' || v_tag, 'SA Primera ' || v_tag, true, '{"type":"card_count","threshold":1}') returning id into medalla;

    select count(*) into v_cuentas from public.profiles;

    -- ======================== 1. FECHAS ========================
    r := r || ('Mensual: antes del día, este mes a las 00:00|2026-03-15 00:00|' || pg_temp.fecha(public.pack_schedule_next('monthly', 15, null, pg_temp.bog('2026-03-10 12:00'))));
    r := r || ('Mensual: justo en la fecha, el mes siguiente (estrictamente posterior)|2026-04-15 00:00|' || pg_temp.fecha(public.pack_schedule_next('monthly', 15, null, pg_temp.bog('2026-03-15 00:00'))));
    r := r || ('Mensual: cambia de año|2027-01-05 00:00|' || pg_temp.fecha(public.pack_schedule_next('monthly', 5, null, pg_temp.bog('2026-12-20 08:00'))));
    r := r || ('Mensual: día 28 después de enero cae en febrero|2027-02-28 00:00|' || pg_temp.fecha(public.pack_schedule_next('monthly', 28, null, pg_temp.bog('2027-01-28 00:00'))));
    r := r || ('Cada N días: la referencia más N días|2026-03-17 12:30|' || pg_temp.fecha(public.pack_schedule_next('every_days', null, 7, pg_temp.bog('2026-03-10 12:30'))));
    update public.game_settings set schedule_timezone = 'Europe/Madrid' where id = true;
    r := r || ('La zona horaria manda en las mensuales|2026-05-31 17:00|' || pg_temp.fecha(public.pack_schedule_next('monthly', 1, null, pg_temp.bog('2026-05-10 00:00'))));
    update public.game_settings set schedule_timezone = 'America/Bogota' where id = true;
    r := r || ('Con fecha de inicio futura, el propio día cuenta en las mensuales|2027-03-01 00:00|' || pg_temp.fecha(public.pack_schedule_first('monthly', 1, null, false, date '2027-03-01', pg_temp.bog('2026-12-01 10:00'))));
    r := r || ('Con fecha de inicio futura, cada N días cuenta desde el inicio|2027-03-08 00:00|' || pg_temp.fecha(public.pack_schedule_first('every_days', null, 7, false, date '2027-03-01', pg_temp.bog('2026-12-01 10:00'))));
    r := r || ('Con fecha de inicio futura y primer sobre inmediato, llega el día del inicio|2027-03-01 00:00|' || pg_temp.fecha(public.pack_schedule_first('every_days', null, 7, true, date '2027-03-01', pg_temp.bog('2026-12-01 10:00'))));

    -- ======================== 2. REGLA PARA TODOS ========================
    d_todos := jsonb_build_object('name', 'SA Todos ' || v_tag, 'pack_type_id', p1, 'audience', 'everyone', 'cadence', 'every_days',
      'every_days', 7, 'quantity', 1, 'first_immediately', true, 'apply_to_existing', true);
    v := public.admin_save_pack_rule(adm, r_todos, d_todos, null, true);
    r := r || ('Aviso previo: cuenta a todos los jugadores|' || v_cuentas || '|' || (v ->> 'new_players'));
    r := r || ('Aviso previo: con primer sobre inmediato, todos lo reciben|' || v_cuentas || '|' || (v ->> 'immediate'));
    r := r || ('Aviso previo: no guarda nada|0 · 0|' || (select count(*) from public.pack_rules where id = r_todos) || ' · ' || (select count(*) from public.pack_rule_players where rule_id = r_todos));
    v := public.admin_save_pack_rule(adm, r_todos, d_todos);
    r := r || ('Guardar: crea las mismas filas que dijo el aviso|' || v_cuentas || ' · ' || v_cuentas || '|' || (v ->> 'new_players') || ' · ' || (v ->> 'immediate'));
    r := r || ('Guardar: cada uno con su primer sobre|' || v_cuentas || '|' || (select count(*) from public.pack_rule_players where rule_id = r_todos and stored_count = 1));
    v := public.admin_save_pack_rule(adm, r_todos, d_todos);
    r := r || ('Guardar dos veces no duplica ni regala otro|0 · 0 · ' || v_cuentas || ' · 1|' || (v ->> 'new_players') || ' · ' || (v ->> 'immediate') || ' · ' ||
      (select count(*) from public.pack_rule_players where rule_id = r_todos) || ' · ' || pg_temp.guardados(r_todos, j1));

    v := public.admin_save_pack_rule(adm, r_nuevos, jsonb_build_object('name', 'SA Nuevos ' || v_tag, 'pack_type_id', p2, 'audience', 'everyone',
      'cadence', 'monthly', 'day_of_month', 10, 'quantity', 2, 'first_immediately', true));
    r := r || ('Sin aplicar a existentes: nadie recibe nada al guardar|0 · 0|' || (v ->> 'new_players') || ' · ' || (v ->> 'immediate'));
    insert into auth.users (id, email, raw_user_meta_data) values (nueva, 'temp-nueva-' || v_tag || '@example.invalid', '{"full_name":"SA Nueva"}');
    update public.profiles set created_at = now() + interval '1 second' where id = nueva;
    perform pg_temp.como(nueva, 'public.get_my_pack_schedules()');
    r := r || ('Cuenta nueva: al entrar recibe el primer sobre de la regla de nuevos|2|' || pg_temp.guardados(r_nuevos, nueva));
    r := r || ('Cuenta nueva: también entra a la regla para todos|1|' || pg_temp.guardados(r_todos, nueva));
    perform pg_temp.como(j1, 'public.get_my_pack_schedules()');
    r := r || ('Cuenta que ya existía: no entra a la regla de nuevos|sin fila|' || pg_temp.guardados(r_nuevos, j1));
    perform pg_temp.como(nueva, 'public.get_my_pack_schedules()');
    r := r || ('Entrar otra vez no duplica|2 · 2|' || (select count(*) from public.pack_rule_players where user_id = nueva) || ' · ' || pg_temp.guardados(r_nuevos, nueva));

    -- ======================== 3. LO QUE VE EL JUGADOR Y LA ACUMULACIÓN ========================
    v := pg_temp.como(j1, 'public.get_my_pack_schedules()');
    r := r || ('El jugador ve su programación con 1 listo y el próximo en 7 días|1 · 1 · 7|' || jsonb_array_length(v) || ' · ' || (v -> 0 ->> 'stored_count') || ' · ' || (v -> 0 ->> 'days_left'));
    w := pg_temp.como(nueva, 'public.get_my_pack_schedules()');
    r := r || ('Trae la imagen y la piel del tipo de sobre|https://ejemplo.invalid/sobre.png · dorado · nula · normal|' ||
      (select (x ->> 'pack_image_url') || ' · ' || (x ->> 'skin') from jsonb_array_elements(w) x where x ->> 'cadence' = 'monthly') || ' · ' ||
      (select coalesce(x ->> 'pack_image_url', 'nula') || ' · ' || (x ->> 'skin') from jsonb_array_elements(w) x where x ->> 'cadence' = 'every_days'));

    perform pg_temp.reloj(15);
    perform pg_temp.como(j1, 'public.get_my_pack_schedules()');
    r := r || ('Pasan 15 días en una de cada 7: suma 2|3|' || pg_temp.guardados(r_todos, j1));
    update public.pack_rule_players set max_stored = 4 where id = pg_temp.fila(r_todos, j2);
    perform pg_temp.reloj(50);
    perform pg_temp.como(j2, 'public.get_my_pack_schedules()');
    r := r || ('Con máximo 4, lo que sobra se pierde|4|' || pg_temp.guardados(r_todos, j2));
    update public.pack_rule_players set max_stored = 2 where id = pg_temp.fila(r_todos, j2);
    perform pg_temp.reloj(57);
    perform pg_temp.como(j2, 'public.get_my_pack_schedules()');
    r := r || ('Bajar el máximo no quita lo ya guardado|4|' || pg_temp.guardados(r_todos, j2));
    perform pg_temp.reloj(0);

    update public.pack_rule_players set cadence = 'monthly', day_of_month = 1, every_days = null, stored_count = 0,
      next_due_at = (date_trunc('month', now() at time zone 'America/Bogota') - interval '2 months') at time zone 'America/Bogota'
    where id = pg_temp.fila(r_todos, j3);
    perform pg_temp.como(j3, 'public.get_my_pack_schedules()');
    r := r || ('Mensual con tres fechas vencidas: suma 3|3|' || pg_temp.guardados(r_todos, j3));
    update public.pack_rule_players set cadence = 'every_days', day_of_month = null, every_days = 1, stored_count = 0,
      next_due_at = now() - interval '300 days' where id = pg_temp.fila(r_todos, j3);
    perform pg_temp.como(j3, 'public.get_my_pack_schedules()');
    r := r || ('Tope de 240 vueltas por vez|240|' || pg_temp.guardados(r_todos, j3));
    perform pg_temp.como(j3, 'public.get_my_pack_schedules()');
    r := r || ('La siguiente vez completa el resto|301|' || pg_temp.guardados(r_todos, j3));

    -- ======================== 4. RECLAMAR ========================
    select count(*) into v_canjes from public.redemptions;
    update public.pack_rule_players set stored_count = 2, next_due_at = public.game_now() + interval '7 days' where id = pg_temp.fila(r_todos, j1);
    select coalesce(sum(quantity), 0)::text into v_antes from public.user_cards where user_id = j1;
    v := pg_temp.como(j1, format('public.claim_scheduled_pack(%L)', pg_temp.fila(r_todos, j1)));
    r := r || ('Reclamar: devuelve las cartas y los datos de la apertura|2 · SA Sobre ' || v_tag || ' · normal|' ||
      jsonb_array_length(v -> 'cards') || ' · ' || (v ->> 'pack_type_name') || ' · ' || (v ->> 'skin'));
    r := r || ('Reclamar: mismo formato que el canje|cards,claim_id,pack_image_url,pack_type_name,skin,stored_count,trade_default|' ||
      (select string_agg(k, ',' order by k) from jsonb_object_keys(v) k));
    r := r || ('Reclamar: descuenta 1 y lo registra|1 · 1 · 1|' || pg_temp.guardados(r_todos, j1) || ' · ' || (v ->> 'stored_count') || ' · ' ||
      (select count(*) from public.pack_rule_claims where user_id = j1));
    r := r || ('Reclamar: las cartas quedan en la colección|2|' || ((select sum(quantity) from public.user_cards where user_id = j1) - v_antes::bigint));
    r := r || ('Reclamar: no toca los canjes de códigos|0|' || ((select count(*) from public.redemptions) - v_canjes));
    r := r || ('Reclamar: entrega la medalla de colección|1|' || (select count(*) from public.user_medals where user_id = j1 and medal_id = medalla));
    perform pg_temp.como(j1, format('public.claim_scheduled_pack(%L)', pg_temp.fila(r_todos, j1)));
    r := r || ('Reclamar sin sobres listos falla y no descuenta|No tienes sobres listos para abrir. · 0|' ||
      pg_temp.err(j1, format('public.claim_scheduled_pack(%L)', pg_temp.fila(r_todos, j1))) || ' · ' || pg_temp.guardados(r_todos, j1));
    r := r || ('No se puede reclamar el sobre de otro|Ese sobre no existe.|' || pg_temp.err(j1, format('public.claim_scheduled_pack(%L)', pg_temp.fila(r_todos, j2))));
    update public.profiles set banned_until = current_date + 1 where id = j2;
    r := r || ('Una cuenta baneada no puede abrir|Tu cuenta está inhabilitada temporalmente y no puede abrir sobres.|' ||
      pg_temp.err(j2, format('public.claim_scheduled_pack(%L)', pg_temp.fila(r_todos, j2))));
    update public.profiles set banned_until = null where id = j2;
    update public.pack_rule_players set pack_type_id = p_vacio where id = pg_temp.fila(r_todos, j2);
    r := r || ('Si la entrega falla, el sobre sigue guardado|No hay cartas disponibles para este sobre. Contacta a un admin. · 4 · 0|' ||
      pg_temp.err(j2, format('public.claim_scheduled_pack(%L)', pg_temp.fila(r_todos, j2))) || ' · ' || pg_temp.guardados(r_todos, j2) || ' · ' ||
      (select count(*) from public.pack_rule_claims where user_id = j2));
    update public.pack_rule_players set pack_type_id = p1 where id = pg_temp.fila(r_todos, j2);

    -- ======================== 5. APAGAR, PAUSAR Y QUITAR ========================
    update public.pack_rule_players set stored_count = 1, max_stored = null, next_due_at = public.game_now() + interval '7 days'
    where rule_id = r_todos;
    perform public.admin_save_pack_rule(adm, r_todos, d_todos || '{"is_active":false}');
    perform pg_temp.reloj(30);
    v := pg_temp.como(j1, 'public.get_my_pack_schedules()');
    r := r || ('Regla apagada: no acumula y lo guardado se ve sin fecha|1 · sin fecha|' || pg_temp.guardados(r_todos, j1) || ' · ' || coalesce(v -> 0 ->> 'next_due_day', 'sin fecha'));
    r := r || ('Regla apagada: lo guardado se puede reclamar|1|' || (pg_temp.como(j2, format('public.claim_scheduled_pack(%L)', pg_temp.fila(r_todos, j2))) -> 'cards' is not null)::integer);
    insert into auth.users (id, email, raw_user_meta_data) values (tarde, 'temp-tarde-' || v_tag || '@example.invalid', '{"full_name":"SA Tarde"}');
    update public.profiles set created_at = now() + interval '2 seconds' where id = tarde;
    perform public.admin_save_pack_rule(adm, r_todos, d_todos);
    perform pg_temp.como(j1, 'public.get_my_pack_schedules()');
    r := r || ('Encender no repone el tiempo apagado|1|' || pg_temp.guardados(r_todos, j1));
    r := r || ('Encender deja la siguiente fecha en el futuro|1|' || (select (next_due_at > public.game_now())::integer from public.pack_rule_players where id = pg_temp.fila(r_todos, j1)));
    r := r || ('Quien se registró con la regla apagada recibe solo su primer sobre al encender|1|' || pg_temp.guardados(r_todos, tarde));

    perform public.admin_update_pack_schedules(adm, array[pg_temp.fila(r_todos, j1)], '{"is_active":false}');
    perform pg_temp.reloj(60);
    perform pg_temp.como(j1, 'public.get_my_pack_schedules()');
    r := r || ('Pausada: no acumula|1|' || pg_temp.guardados(r_todos, j1));
    perform public.admin_update_pack_schedules(adm, array[pg_temp.fila(r_todos, j1)], '{"is_active":true}');
    perform pg_temp.como(j1, 'public.get_my_pack_schedules()');
    r := r || ('Reactivada: no regala lo que estuvo pausada|1|' || pg_temp.guardados(r_todos, j1));

    update public.pack_rule_players set stored_count = 3 where id = pg_temp.fila(r_todos, j1);
    v := public.admin_remove_pack_schedules(adm, array[pg_temp.fila(r_todos, j1)], true);
    r := r || ('Quitar, aviso previo: dice cuántos sobres se pierden y no quita|1 · 3 · 3|' || (v ->> 'removed') || ' · ' || (v ->> 'unclaimed') || ' · ' || pg_temp.guardados(r_todos, j1));
    v := public.admin_remove_pack_schedules(adm, array[pg_temp.fila(r_todos, j1)]);
    r := r || ('Quitar: se pierden|1 · 3 · 0|' || (v ->> 'removed') || ' · ' || (v ->> 'unclaimed') || ' · ' || pg_temp.guardados(r_todos, j1));
    perform pg_temp.como(j1, 'public.get_my_pack_schedules()');
    perform public.admin_save_pack_rule(adm, r_todos, d_todos);
    perform pg_temp.reloj(90);
    w := pg_temp.como(j1, 'public.get_my_pack_schedules()');
    r := r || ('Quitada: no vuelve sola al entrar ni al guardar la regla|1 · 0 · 0|' ||
      (select count(*) from public.pack_rule_players where rule_id = r_todos and user_id = j1) || ' · ' || jsonb_array_length(w) || ' · ' || pg_temp.guardados(r_todos, j1));
    r := r || ('Quitada: no se puede reclamar|Ese sobre no existe.|' || pg_temp.err(j1, format('public.claim_scheduled_pack(%L)', pg_temp.fila(r_todos, j1))));
    perform pg_temp.reloj(0);
    perform public.admin_save_pack_rule(adm, r_todos, d_todos || '{"is_active":false}');

    -- ======================== 6. PATRONS ========================
    perform public.admin_save_pack_rule(adm, r_patrons, jsonb_build_object('name', 'SA Patrons ' || v_tag, 'pack_type_id', p2, 'audience', 'patrons', 'patron_tier', 'iniciado',
      'cadence', 'every_days', 'every_days', 10, 'first_immediately', true));
    update public.pack_rule_players set stored_count = 0 where rule_id = r_patrons;
    perform pg_temp.como(j1, 'public.get_my_pack_schedules()');
    r := r || ('Regla de patrons: quien no es patron no la recibe|sin fila|' || pg_temp.guardados(r_patrons, j1));
    -- Desde Patreon (2.16.B) los sobres salen del nivel: quitar lo borra, así que se vuelve a poner antes de marcar.
    update public.profiles set patron_tier = 'iniciado' where id in (j1, j2);
    v := public.set_patron(adm, array[j1, j2], true);
    r := r || ('Marcar patrons: crea sus filas y entrega el primero|2 · 2 · 1|' || (v ->> 'changed') || ' · ' || (v ->> 'created') || ' · ' || pg_temp.guardados(r_patrons, j1));
    v := public.set_patron(adm, array[j1, j2], true);
    r := r || ('Marcar dos veces no duplica|0 · 0 · 1|' || (v ->> 'changed') || ' · ' || (v ->> 'created') || ' · ' || pg_temp.guardados(r_patrons, j1));
    perform public.admin_update_pack_schedules(adm, array[pg_temp.fila(r_patrons, j2)], '{"is_active":false}');
    v := public.set_patron(adm, array[j1, j2], false);
    r := r || ('Quitar patron: pausa las filas activas y conserva lo guardado|1 · 1 · false|' || (v ->> 'paused') || ' · ' || pg_temp.guardados(r_patrons, j1) || ' · ' ||
      (select is_active::text from public.pack_rule_players where id = pg_temp.fila(r_patrons, j1)));
    perform pg_temp.reloj(35);
    perform pg_temp.como(j1, 'public.get_my_pack_schedules()');
    r := r || ('Sin patron no acumula|1|' || pg_temp.guardados(r_patrons, j1));
    update public.profiles set patron_tier = 'iniciado' where id in (j1, j2);
    v := public.set_patron(adm, array[j1, j2], true);
    r := r || ('Volver a marcar: reactiva sin reponer ni dar otro inmediato|1 · 0 · 1 · true|' || (v ->> 'resumed') || ' · ' || (v ->> 'created') || ' · ' ||
      pg_temp.guardados(r_patrons, j1) || ' · ' || (select is_active::text from public.pack_rule_players where id = pg_temp.fila(r_patrons, j1)));
    r := r || ('La que pausó el admin a mano sigue pausada|false|' || (select is_active::text from public.pack_rule_players where id = pg_temp.fila(r_patrons, j2)));
    perform pg_temp.reloj(0);

    v := public.admin_replace_patrons(adm, array[j2, j3], true);
    r := r || ('Reemplazar, revisión: cuántos entran, salen y siguen, sin cambiar nada|1 · 1 · 1 · true|' || (v ->> 'entering') || ' · ' || (v ->> 'leaving') || ' · ' || (v ->> 'staying') || ' · ' ||
      (select is_patron::text from public.profiles where id = j1));
    perform public.admin_replace_patrons(adm, array[j2, j3]);
    r := r || ('Reemplazar: quedan solo los pegados|false · true · true|' ||
      (select string_agg(is_patron::text, ' · ' order by array_position(array[j1, j2, j3], id)) from public.profiles where id in (j1, j2, j3)));
    r := r || ('Reemplazar con una lista vacía no deja a todos sin patron|La lista no tiene ninguna cuenta. Para quitar patrons usa «Quitar de patrons».|' ||
      pg_temp.err_servicio(format('select public.admin_replace_patrons(%L, %L::uuid[])', adm, '{}')));
    r := r || ('Un jugador no puede marcarse como patron|permission denied for table profiles|' ||
      pg_temp.err_sentencia(j1, format('update public.profiles set is_patron = true where id = %L', j1)));
    perform public.admin_save_pack_rule(adm, r_patrons, jsonb_build_object('name', 'SA Patrons ' || v_tag, 'pack_type_id', p2, 'audience', 'patrons', 'patron_tier', 'iniciado',
      'cadence', 'every_days', 'every_days', 10, 'first_immediately', true, 'is_active', false));

    -- ======================== 7. LISTA, PERSONALIZADAS Y MASIVO ========================
    v := public.admin_lookup_emails(adm, array['  TEMP-J1-' || upper(v_tag) || '@example.invalid ', 'temp-j1-' || v_tag || '@example.invalid', 'nadie-' || v_tag || '@ejemplo.invalid']);
    r := r || ('Correos: normaliza, quita repetidos y separa los que no tienen cuenta|1 · 1 · SA Uno|' ||
      jsonb_array_length(v -> 'found') || ' · ' || jsonb_array_length(v -> 'not_found') || ' · ' || (v -> 'found' -> 0 ->> 'name'));
    r := r || ('Correos: más de 500 por operación se rechaza|Máximo 500 correos por operación.|' ||
      pg_temp.err_servicio(format('select public.admin_lookup_emails(%L, (select array_agg(g || ''@ejemplo.invalid'') from generate_series(1, 501) g))', adm)));

    v := public.admin_save_pack_rule(adm, r_lista, jsonb_build_object('name', 'SA Lista ' || v_tag, 'pack_type_id', p1, 'audience', 'list',
      'cadence', 'monthly', 'day_of_month', 5),
      array['temp-j1-' || v_tag || '@example.invalid', 'temp-j2-' || v_tag || '@example.invalid', 'nadie-' || v_tag || '@ejemplo.invalid']);
    r := r || ('Lista: crea filas solo para los correos con cuenta|2 · 1 · sin fila|' || (v ->> 'new_players') || ' · ' || jsonb_array_length(v -> 'not_found') || ' · ' || pg_temp.guardados(r_lista, j3));
    perform pg_temp.como(j3, 'public.get_my_pack_schedules()');
    r := r || ('Lista: quien no está no la recibe al entrar|sin fila|' || pg_temp.guardados(r_lista, j3));
    perform public.admin_remove_pack_schedules(adm, array[pg_temp.fila(r_lista, j1)]);
    v := public.admin_save_pack_rule(adm, r_lista, jsonb_build_object('name', 'SA Lista ' || v_tag, 'pack_type_id', p1, 'audience', 'list',
      'cadence', 'monthly', 'day_of_month', 5), array['temp-j1-' || v_tag || '@example.invalid']);
    r := r || ('Lista: volver a pegar el correo de uno quitado lo devuelve|1 · 1|' || (v ->> 'new_players') || ' · ' ||
      (select count(*) from public.pack_rule_players where id = pg_temp.fila(r_lista, j1) and removed_at is null));

    v := public.admin_create_pack_schedule(adm, fila_p, j3, jsonb_build_object('pack_type_id', p2, 'cadence', 'every_days', 'every_days', 14, 'quantity', 2, 'first', 'now', 'note', '  regalo  '));
    r := r || ('Personalizada «de inmediato»: ya tiene sus sobres y la nota|1 · 2 · regalo|' || (v ->> 'created') || ' · ' || (v ->> 'stored_count') || ' · ' ||
      (select note from public.pack_rule_players where id = fila_p));
    v := public.admin_create_pack_schedule(adm, fila_p, j3, jsonb_build_object('pack_type_id', p2, 'cadence', 'every_days', 'every_days', 14, 'quantity', 2, 'first', 'now'));
    r := r || ('Personalizada guardada dos veces no duplica|0 · 2|' || (v ->> 'created') || ' · ' || (v ->> 'stored_count'));
    perform public.admin_create_pack_schedule(adm, fila_d, j3, jsonb_build_object('pack_type_id', p1, 'cadence', 'monthly', 'day_of_month', 5, 'first', 'days', 'first_days', 3));
    w := pg_temp.como(j3, 'public.get_my_pack_schedules()');
    r := r || ('Personalizada «dentro de 3 días»|0 · 3|' || (select (x ->> 'stored_count') || ' · ' || (x ->> 'days_left') from jsonb_array_elements(w) x where x ->> 'id' = fila_d::text));
    r := r || ('Editar: solo se aceptan los campos previstos|No se puede cambiar «stored_count».|' ||
      pg_temp.err_servicio(format('select public.admin_update_pack_schedules(%L, array[%L]::uuid[], ''{"stored_count":99}'')', adm, fila_d)));
    perform public.admin_update_pack_schedules(adm, array[fila_d], '{"cadence":"every_days","every_days":5,"quantity":3,"max_stored":9}');
    r := r || ('Editar la cadencia recalcula el próximo sobre|every_days · 5 · 3 · 9 · 1|' ||
      (select cadence || ' · ' || every_days || ' · ' || quantity || ' · ' || max_stored || ' · ' ||
        (abs(extract(epoch from next_due_at - (public.game_now() + interval '5 days'))) < 1)::integer from public.pack_rule_players where id = fila_d));
    perform public.admin_update_pack_schedules(adm, array[fila_d], '{"max_stored":null}');
    r := r || ('Editar: máximo «sin límite»|sin límite|' || (select coalesce(max_stored::text, 'sin límite') from public.pack_rule_players where id = fila_d));
    r := r || ('La lista del admin trae correo y no trae quitadas|1 · 0|' ||
      (select (count(*) filter (where x ->> 'id' = fila_p::text and x ->> 'email' like 'temp-j3-%'))::text || ' · ' ||
              count(*) filter (where x ->> 'id' = pg_temp.fila(r_todos, j1)::text) from jsonb_array_elements(public.admin_list_pack_schedules(adm)) x));

    v := public.admin_apply_pack_schedules(adm, array[j1, j3], jsonb_build_object('pack_type_id', p2, 'cadence', 'every_days', 'every_days', 30, 'quantity', 1, 'first', 'now'), 'skip', true);
    r := r || ('Masivo, revisión: cuántos se crean y cuántos se omiten, sin guardar|0 · 2 · 0|' || (v ->> 'updated') || ' · ' || ((v ->> 'created')::integer + (v ->> 'skipped')::integer) || ' · ' ||
      (select count(*) from public.pack_rule_players where user_id in (j1, j3) and rule_id is null and every_days = 30));
    v := public.admin_apply_pack_schedules(adm, array[j3, tarde], jsonb_build_object('pack_type_id', p2, 'cadence', 'every_days', 'every_days', 30, 'quantity', 1, 'first', 'now'), 'skip');
    r := r || ('Masivo omitiendo: crea solo a quien no tiene ese sobre|1 · 1 · 0 · 14|' || (v ->> 'created') || ' · ' || (v ->> 'skipped') || ' · ' || (v ->> 'updated') || ' · ' ||
      (select every_days from public.pack_rule_players where id = fila_p));
    v := public.admin_apply_pack_schedules(adm, array[j3], jsonb_build_object('pack_type_id', p2, 'cadence', 'every_days', 'every_days', 21, 'quantity', 4, 'first', 'now'), 'update');
    r := r || ('Masivo actualizando: cambia las que ya tenía y no crea otra|1 · 0 · 21 · 4|' || (v ->> 'updated') || ' · ' || (v ->> 'created') || ' · ' ||
      (select every_days || ' · ' || quantity from public.pack_rule_players where id = fila_p));

    -- ======================== 8. TIPOS DE SOBRE ========================
    r := r || ('Regla con un tipo archivado se rechaza|Ese tipo de sobre está archivado.|' ||
      pg_temp.err_servicio(format('select public.admin_save_pack_rule(%L, gen_random_uuid(), %L::jsonb)', adm, d_todos || jsonb_build_object('pack_type_id', p_arch))));
    r := r || ('Personalizada con un tipo archivado se rechaza|Ese tipo de sobre está archivado.|' ||
      pg_temp.err_servicio(format('select public.admin_create_pack_schedule(%L, gen_random_uuid(), %L, %L::jsonb)', adm, j1,
        jsonb_build_object('pack_type_id', p_arch, 'cadence', 'every_days', 'every_days', 1))));
    update public.pack_types set archived_at = now() where id = p1;
    r := r || ('Una regla cuyo tipo se archivó después se puede seguir editando|sin error|' ||
      pg_temp.err_servicio(format('select public.admin_save_pack_rule(%L, %L, %L::jsonb)', adm, r_todos, d_todos || '{"name":"SA otro nombre"}')));
    perform pg_temp.reloj(8);
    perform pg_temp.como(j3, 'public.get_my_pack_schedules()');
    r := r || ('Y sigue entregando sobres|1|' || (select (stored_count >= 1 and next_due_at > public.game_now())::integer from public.pack_rule_players where id = pg_temp.fila(r_todos, j3)));
    perform pg_temp.reloj(0);
    v := public.admin_pack_type_usage(p1);
    r := r || ('El uso del tipo de sobre cuenta reglas y programaciones|2 · ' || (select count(*) from public.pack_rule_players where pack_type_id = p1) || '|' || (v ->> 'rules') || ' · ' || (v ->> 'schedules'));
    v := public.admin_delete_pack_type(p1);
    r := r || ('No se borra un tipo de sobre en uso|false · 1|' || (v ->> 'deleted') || ' · ' || (select count(*) from public.pack_types where id = p1));
    r := r || ('La base misma lo impide|update or delete on table "pack_types" violates foreign key constraint|' ||
      substr(pg_temp.err_servicio(format('delete from public.pack_types where id = %L', p1)), 1, 70));
    v := public.admin_delete_pack_type(p_arch);
    r := r || ('Un tipo sin uso sí se borra|true|' || (v ->> 'deleted'));

    -- ======================== 9. PERMISOS, PRIVACIDAD Y BORRADO ========================
    r := r || ('Solo un admin (según su id) usa las funciones de admin|No autorizado: se requiere acceso de administrador.|' ||
      pg_temp.err_servicio(format('select public.set_patron(%L, array[%L]::uuid[], true)', j1, j1)));
    r := r || ('El jugador no ejecuta las funciones de admin|permission denied for function set_patron · permission denied for function admin_lookup_emails|' ||
      pg_temp.err_sentencia(j1, format('select public.set_patron(%L, array[%L]::uuid[], true)', adm, j1)) || ' · ' ||
      pg_temp.err_sentencia(j1, format('select public.admin_lookup_emails(%L, array[''a@b.c''])', adm)));
    r := r || ('Sin sesión no se usan|permission denied for function get_my_pack_schedules|' || pg_temp.err_sentencia(null, 'select public.get_my_pack_schedules()', 'anon'));
    r := r || ('Sin sesión no se leen las reglas|permission denied for table pack_rules|' || pg_temp.err_sentencia(null, 'select 1 from public.pack_rules', 'anon'));
    -- j3 tiene programaciones propias, una con la nota «regalo», y ni así las lee de la tabla.
    r := r || ('El jugador tiene filas propias, una con nota del admin|1 · 1|' ||
      (select (count(*) > 0)::integer::text || ' · ' || (count(*) filter (where note = 'regalo') > 0)::integer from public.pack_rule_players where user_id = j3));
    r := r || ('No lee la nota, ni la de sus propias filas|permission denied for table pack_rule_players|' ||
      pg_temp.err_sentencia(j3, 'select note from public.pack_rule_players where user_id = auth.uid()'));
    r := r || ('No lee ninguna fila, ni las suyas|permission denied for table pack_rule_players · permission denied for table pack_rule_players|' ||
      pg_temp.err_sentencia(j3, 'select id, stored_count from public.pack_rule_players where user_id = auth.uid()') || ' · ' ||
      pg_temp.err_sentencia(j3, 'select count(*) from public.pack_rule_players'));
    r := r || ('No lee ningún reclamo, ni los suyos|permission denied for table pack_rule_claims · permission denied for table pack_rule_claims|' ||
      pg_temp.err_sentencia(j1, 'select id from public.pack_rule_claims where user_id = auth.uid()') || ' · ' ||
      pg_temp.err_sentencia(j1, 'select count(*) from public.pack_rule_claims'));
    r := r || ('Sin sesión tampoco|permission denied for table pack_rule_players · permission denied for table pack_rule_claims|' ||
      pg_temp.err_sentencia(null, 'select note from public.pack_rule_players', 'anon') || ' · ' ||
      pg_temp.err_sentencia(null, 'select id from public.pack_rule_claims', 'anon'));
    v := pg_temp.como(j3, 'public.get_my_pack_schedules()');
    r := r || ('Sigue viendo sus sobres por la función, sin la nota|1 · 0|' ||
      (jsonb_array_length(v) > 0)::integer || ' · ' || (select count(*) from jsonb_array_elements(v) x where x ? 'note' or x::text like '%regalo%'));
    v := pg_temp.como(j3, '(select count(*) from public.pack_rules)');
    r := r || ('Las reglas sí las lee cualquier jugador con sesión|1|' || ((v #>> '{}')::integer > 0)::integer);
    r := r || ('El jugador no escribe en las tablas|permission denied for table pack_rule_players · permission denied for table pack_rule_claims · permission denied for table pack_rules|' ||
      pg_temp.err_sentencia(j1, 'update public.pack_rule_players set stored_count = 99') || ' · ' ||
      pg_temp.err_sentencia(j1, 'delete from public.pack_rule_claims') || ' · ' ||
      pg_temp.err_sentencia(j1, 'insert into public.pack_rules (name) values (''x'')'));
    select count(*) into v_filas from public.pack_rule_claims where user_id = j1;
    perform public.delete_user_account(j1, 'system');
    r := r || ('Borrar una cuenta se lleva sus programaciones y reclamos|1 · 0 · 0|' || (v_filas > 0)::integer || ' · ' ||
      (select count(*) from public.pack_rule_players where user_id = j1) || ' · ' || (select count(*) from public.pack_rule_claims where user_id = j1));

    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;
      end if;
  end;

  r := r || ('Sin datos: cuentas de prueba que quedaron|0|' || (select count(*) from auth.users where email like 'temp-%' || v_tag || '@example.invalid'));
  r := r || ('Sin datos: las reglas y programaciones son las de antes|' || v_reglas || ' · ' || v_programaciones || '|' ||
    (select count(*) from public.pack_rules) || ' · ' || (select count(*) from public.pack_rule_players));
  r := r || ('El reloj de pruebas quedó como estaba|' || v_reloj || '|' || (select allow_test_clock::text || '/' || test_clock_offset_minutes::text from public.game_settings where id = true));

  return query
  select i::integer,
         split_part(r[i], '|', 1),
         split_part(r[i], '|', 2),
         split_part(r[i], '|', 3),
         case when split_part(r[i], '|', 2) = split_part(r[i], '|', 3) then 'OK' else 'FALLA' end
  from generate_subscripts(r, 1) as i
  order by i;
end;
$fn$;

select * from pg_temp.prueba_sobres_auto();
