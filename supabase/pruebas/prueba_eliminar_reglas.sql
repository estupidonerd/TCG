-- ============================================================================
-- PRUEBA: eliminar reglas de sobres automáticos (migración 20261123000000_delete_pack_rule).
-- Para el SQL Editor de PRUEBAS. NO DEJA DATOS: todo corre dentro de un bloque que siempre se deshace (rollback
-- interno provocado a propósito), incluido el reloj de pruebas. Correos y nombres inventados.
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

create or replace function pg_temp.huella_jugador(p_uid uuid)
returns text
language sql
as $fn$
  select (select coalesce(sum(quantity), 0) from public.user_cards where user_id = p_uid)::text || ' cartas · ' ||
         (select count(*) from public.user_medals where user_id = p_uid)::text || ' medallas · ' ||
         coalesce((select packs_opened from public.medal_player_state where user_id = p_uid), 0)::text || ' sobres contados';
$fn$;

create or replace function pg_temp.de_regla(p_rule uuid)
returns text
language sql
as $fn$
  select (select count(*) from public.pack_rules where id = p_rule)::text || ' · ' ||
         (select count(*) from public.pack_rule_players where rule_id = p_rule)::text || ' · ' ||
         (select count(*) from public.pack_rule_claims c join public.pack_rule_players s on s.id = c.player_row_id where s.rule_id = p_rule)::text || ' · ' ||
         (select count(*) from public.pack_rule_extras where rule_id = p_rule)::text;
$fn$;

create or replace function pg_temp.prueba_eliminar_reglas()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $fn$
#variable_conflict use_column
declare
  r text[] := '{}';
  t text := substr(md5(random()::text), 1, 6);
  adm uuid := gen_random_uuid();
  a uuid := gen_random_uuid();
  b uuid := gen_random_uuid();
  c uuid := gen_random_uuid();
  c_set uuid := gen_random_uuid();
  pt uuid;
  r_nueva uuid := gen_random_uuid();
  r_rep uuid := gen_random_uuid();
  r_nivel uuid := gen_random_uuid();
  r_otra uuid := gen_random_uuid();
  a_mano uuid := gen_random_uuid();
  fila_a uuid;
  claims_antes bigint;
  v jsonb;
  v_antes_a text;
  v_antes_b text;
  v_otra text;
  v_reloj text;
  v_reglas bigint;
  v_filas bigint;
  v_cuentas bigint;
begin
  select allow_test_clock::text || '/' || test_clock_offset_minutes::text into v_reloj from public.game_settings where id = true;
  select count(*) into v_reglas from public.pack_rules;
  select count(*) into v_filas from public.pack_rule_players;
  select count(*) into v_cuentas from public.profiles;

  begin
    -- ===== Datos (todo se deshace al final) =====
    update public.game_settings set allow_test_clock = true, schedule_timezone = 'America/Bogota',
      test_clock_offset_minutes = round(extract(epoch from (('2027-03-05 12:00'::timestamp at time zone 'America/Bogota') - now())) / 60)::integer
    where id = true;
    update public.pack_rules set is_active = false where true;

    insert into auth.users (id, email, raw_user_meta_data)
    select x.id, 'temp-' || x.k || '-' || t || '@example.invalid', jsonb_build_object('full_name', 'ER ' || x.k)
    from (values (adm, 'adm'), (a, 'a'), (b, 'b'), (c, 'c')) as x(id, k);
    update public.profiles set is_admin = true where id = adm;
    insert into public.card_sets (id, name, slug, is_active) values (c_set, 'ER ' || t, 'er-' || t, true);
    insert into public.cards (id, set_id, slug, name, rarity, power, sort_order, is_active)
    values (gen_random_uuid(), c_set, 'er-' || t, 'ER ' || t, 'comun', 1, 99810, true);
    insert into public.pack_types (name, cards_count, rarity_weights, allowed_set_ids)
    values ('ER Sobre ' || t, 2, '{"comun":100}', array[c_set]) returning id into pt;
    update public.profiles set patron_tier = 'iniciado', is_patron = true where id in (a, b);

    -- Recién creada: solo para Heraldo, que nadie tiene.
    perform public.admin_save_pack_rule(adm, r_nueva, jsonb_build_object('name', 'ER nueva ' || t, 'pack_type_id', pt,
      'audience', 'patrons', 'patron_tier', 'heraldo', 'cadence', 'every_days', 'every_days', 10));
    -- Repartió a A y a B (lista), con el primero de inmediato a mano después.
    perform public.admin_save_pack_rule(adm, r_rep, jsonb_build_object('name', 'ER repartida ' || t, 'pack_type_id', pt,
      'audience', 'list', 'cadence', 'every_days', 'every_days', 10),
      array['temp-a-' || t || '@example.invalid', 'temp-b-' || t || '@example.invalid']);
    perform public.admin_save_pack_rule(adm, r_nivel, jsonb_build_object('name', 'ER nivel ' || t, 'pack_type_id', pt,
      'audience', 'patrons', 'patron_tier', 'iniciado', 'cadence', 'monthly', 'day_of_month', 0, 'quantity', 1));
    perform public.admin_save_pack_rule(adm, r_otra, jsonb_build_object('name', 'ER otra ' || t, 'pack_type_id', pt,
      'audience', 'list', 'cadence', 'every_days', 'every_days', 10, 'quantity', 3),
      array['temp-a-' || t || '@example.invalid']);
    perform public.admin_create_pack_schedule(adm, a_mano, a, jsonb_build_object('pack_type_id', pt, 'cadence', 'every_days',
      'every_days', 10, 'first', 'now'));
    perform public.admin_set_pack_extra(adm, r_nivel, 2);

    -- Pasan 20 días: la repartida les debe 2 sobres a cada uno. A abre uno, B abre los dos.
    update public.game_settings set test_clock_offset_minutes = test_clock_offset_minutes + 20 * 1440 where id = true;
    perform pg_temp.como(a, 'public.get_my_pack_schedules()');
    select id into fila_a from public.pack_rule_players where rule_id = r_rep and user_id = a;
    perform pg_temp.como(a, format('public.claim_scheduled_pack(%L)', fila_a));
    perform pg_temp.como(b, format('public.claim_scheduled_pack(%L)', (select id from public.pack_rule_players where rule_id = r_rep and user_id = b)));
    perform pg_temp.como(b, format('public.claim_scheduled_pack(%L)', (select id from public.pack_rule_players where rule_id = r_rep and user_id = b)));

    -- ======================== VISTA PREVIA ========================
    v := public.admin_delete_pack_rule(adm, r_nueva);
    r := r || ('Recién creada: la tiene nadie y no hay sobres|0 · 0 · 0 · false|' || (v ->> 'players') || ' · ' || (v ->> 'holders') || ' · ' ||
      (v ->> 'unclaimed') || ' · ' || (v ->> 'deleted'));
    r := r || ('La vista previa no borra|1 · 0 · 0 · 0|' || pg_temp.de_regla(r_nueva));
    v := public.admin_delete_pack_rule(adm, r_rep);
    r := r || ('Repartida: 2 la tienen, solo A tiene 1 sin abrir|2 · 1 · 1|' || (v ->> 'players') || ' · ' || (v ->> 'holders') || ' · ' || (v ->> 'unclaimed'));

    -- Pasan 10 días más sin que entren: lo vencido se cuenta igual, y la vista previa no lo deja guardado.
    update public.game_settings set test_clock_offset_minutes = test_clock_offset_minutes + 10 * 1440 where id = true;
    v := public.admin_delete_pack_rule(adm, r_rep);
    r := r || ('Cuenta lo vencido aunque no hayan entrado|2 · 2 · 3|' || (v ->> 'players') || ' · ' || (v ->> 'holders') || ' · ' || (v ->> 'unclaimed'));
    r := r || ('Y la vista previa no cambia las filas|1|' || (select sum(stored_count) from public.pack_rule_players where rule_id = r_rep)::text);
    v := public.admin_delete_pack_rule(adm, r_nivel);
    r := r || ('Nivel de Patreon: cuenta el reparto de fin de mes con su extra|2 · 2 · 6|' || (v ->> 'players') || ' · ' || (v ->> 'holders') || ' · ' || (v ->> 'unclaimed'));

    -- ======================== ELIMINAR ========================
    v_antes_a := pg_temp.huella_jugador(a);
    v_antes_b := pg_temp.huella_jugador(b);
    select stored_count::text || ' · ' || quantity || ' · ' || next_due_at::text into v_otra
    from public.pack_rule_players where rule_id = r_otra and user_id = a;
    select count(*) into claims_antes from public.pack_rule_claims c join public.pack_rule_players s on s.id = c.player_row_id where s.rule_id = r_rep;
    r := r || ('Antes de borrar hay 3 sobres abiertos registrados|3|' || claims_antes);

    v := public.admin_delete_pack_rule(adm, r_nueva, false);
    r := r || ('Recién creada: se elimina|true · 0 · 0 · 0 · 0|' || (v ->> 'deleted') || ' · ' || pg_temp.de_regla(r_nueva));
    v := public.admin_delete_pack_rule(adm, r_rep, false);
    r := r || ('Repartida: se borra entera (regla, filas, abiertos y extra)|true · 3 · 0 · 0 · 0 · 0|' || (v ->> 'deleted') || ' · ' ||
      (v ->> 'unclaimed') || ' · ' || pg_temp.de_regla(r_rep));
    r := r || ('A conserva cartas, medallas y contador|' || v_antes_a || '|' || pg_temp.huella_jugador(a));
    r := r || ('B también|' || v_antes_b || '|' || pg_temp.huella_jugador(b));
    r := r || ('El sobre borrado ya no se puede abrir|Ese sobre no existe.|' || pg_temp.err(a, format('public.claim_scheduled_pack(%L)', fila_a)));
    v := public.admin_delete_pack_rule(adm, r_nivel, false);
    r := r || ('La regla de un nivel se elimina igual, con su extra|true · 0 · 0 · 0 · 0|' || (v ->> 'deleted') || ' · ' || pg_temp.de_regla(r_nivel));
    r := r || ('Las demás reglas no cambian|' || v_otra || '|' || (select stored_count::text || ' · ' || quantity || ' · ' || next_due_at::text
      from public.pack_rule_players where rule_id = r_otra and user_id = a));
    r := r || ('La hecha a mano tampoco se toca|1|' || (select count(*) from public.pack_rule_players where id = a_mano));

    -- ======================== PERMISOS ========================
    r := r || ('Un jugador no puede llamarla|permission denied for function admin_delete_pack_rule|' ||
      pg_temp.err(a, format('public.admin_delete_pack_rule(%L, %L, false)', adm, r_otra)));
    r := r || ('Sin sesión tampoco|permission denied for function admin_delete_pack_rule|' ||
      pg_temp.err_sentencia(null, format('select public.admin_delete_pack_rule(%L, %L, false)', adm, r_otra), 'anon'));
    r := r || ('Con el id de alguien que no es admin, no|No autorizado: se requiere acceso de administrador.|' ||
      pg_temp.err_servicio(format('select public.admin_delete_pack_rule(%L, %L, false)', a, r_otra)));
    r := r || ('Una regla que no existe|Esa regla no existe.|' ||
      pg_temp.err_servicio(format('select public.admin_delete_pack_rule(%L, %L)', adm, gen_random_uuid())));
    r := r || ('Nada de lo anterior borró la otra|1|' || (select count(*) from public.pack_rules where id = r_otra));

    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;
      end if;
  end;

  r := r || ('Sin datos: cuentas, reglas y programaciones como antes|' || v_cuentas || ' · ' || v_reglas || ' · ' || v_filas || '|' ||
    (select count(*) from public.profiles) || ' · ' || (select count(*) from public.pack_rules) || ' · ' || (select count(*) from public.pack_rule_players));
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

select * from pg_temp.prueba_eliminar_reglas();
