-- ============================================================================
-- PRUEBA: «Elegir 1 de 3 sobres» (migración 20261127000000_pick_one_of_three). Para el SQL Editor de PRUEBAS.
-- NO DEJA DATOS: crea sus propias cuentas, cartas, sobres y reglas dentro de un bloque que siempre se deshace.
-- Usa correos inventados (@example.invalid). Tarda unos segundos: hace 3000 ofertas y miles de cartas extra.
--
--   1. Estructura y permisos: nadie con sesión lee pack_offers.
--   2. La oferta: solo el id y el aspecto; el mismo bueno al recargar; sin casilla no hay oferta.
--   3. 3000 ofertas: el bueno cae en 1, 2 y 3 cerca de un tercio cada uno.
--   4. Elegir: con y sin acierto, una sola vez, un solo sobre abierto para las medallas.
--   5. La carta extra: mismas expansiones y reglas que el sobre, 84/10/5/1 y reparto si falta una rareza.
--   6. Cancelar, baneo, cuentas ajenas, nivel de Patreon y eliminar la regla.
-- ============================================================================

-- Una llamada como jugador: su resultado, o {"__error": "..."}.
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

-- Pide la oferta y devuelve su id.
create or replace function pg_temp.oferta(p_uid uuid, p_fila uuid)
returns uuid
language sql
as $fn$
  select (pg_temp.como(p_uid, format('public.get_pack_offer(%L)', p_fila)) #>> '{offer,id}')::uuid;
$fn$;

create or replace function pg_temp.elegir(p_uid uuid, p_oferta uuid, p_posicion integer)
returns jsonb
language sql
as $fn$
  select pg_temp.como(p_uid, format('public.choose_pack_offer(%L, %s)', p_oferta, p_posicion));
$fn$;

create or replace function pg_temp.prueba_elegir_sobre()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $$
declare
  v_tag text := substr(md5(random()::text), 1, 8);
  adm uuid := gen_random_uuid();
  a uuid := gen_random_uuid();
  b uuid := gen_random_uuid();
  s1 uuid := gen_random_uuid();
  s2 uuid := gen_random_uuid();
  c_comun uuid := gen_random_uuid();
  c_rara uuid := gen_random_uuid();
  c_epica uuid := gen_random_uuid();
  c_legend uuid := gen_random_uuid();
  c_apagada uuid := gen_random_uuid();
  c_medalla uuid := gen_random_uuid();
  c_otra uuid := gen_random_uuid();
  p1 uuid;
  r1 uuid := gen_random_uuid();
  r2 uuid := gen_random_uuid();
  r3 uuid := gen_random_uuid();
  fa uuid;
  fb uuid;
  fsin uuid;
  o1 uuid;
  v jsonb;
  w jsonb;
  v_bueno integer;
  v_abiertos integer;
  v_guardados integer;
  v_cuenta integer[] := '{0,0,0}';
  v_extra jsonb := '{}';
  v_nombre text;
  v_ofertas integer;
  v_reglas integer;
  v_texto text;
  v_i integer;
  r text[] := '{}';
begin
  select count(*) into v_ofertas from public.pack_offers;
  select count(*) into v_reglas from public.pack_rules;

  -- ======================== 1. ESTRUCTURA Y PERMISOS ========================
  r := r || ('La casilla nace apagada|false NO|' || (select column_default || ' ' || is_nullable from information_schema.columns
    where table_schema = 'public' and table_name = 'pack_rules' and column_name = 'pick_one_of_three'));
  r := r || ('pack_offers: RLS activado y sin políticas|true 0|' || (select relrowsecurity::text from pg_class where oid = 'public.pack_offers'::regclass)
    || ' ' || (select count(*) from pg_policies where schemaname = 'public' and tablename = 'pack_offers'));
  r := r || ('pack_offers: ni anon ni authenticated tienen permisos|false false|' ||
    has_any_column_privilege('anon', 'public.pack_offers', 'select,insert,update')::text || ' ' ||
    has_any_column_privilege('authenticated', 'public.pack_offers', 'select,insert,update')::text);
  r := r || ('anon no ejecuta nada; authenticated no sortea cartas|false false false true true|' ||
    has_function_privilege('anon', 'public.get_pack_offer(uuid)', 'execute')::text || ' ' ||
    has_function_privilege('anon', 'public.choose_pack_offer(uuid, integer)', 'execute')::text || ' ' ||
    has_function_privilege('authenticated', 'public.draw_bonus_card(uuid, uuid)', 'execute')::text || ' ' ||
    has_function_privilege('authenticated', 'public.get_pack_offer(uuid)', 'execute')::text || ' ' ||
    has_function_privilege('authenticated', 'public.choose_pack_offer(uuid, integer)', 'execute')::text);

  begin
    insert into auth.users (id, email, raw_user_meta_data) values
      (adm, 'temp-adm-' || v_tag || '@example.invalid', '{"full_name":"EO Admin"}'),
      (a, 'temp-a-' || v_tag || '@example.invalid', '{"full_name":"EO A"}'),
      (b, 'temp-b-' || v_tag || '@example.invalid', '{"full_name":"EO B"}');
    update public.profiles set is_admin = true where id = adm;

    insert into public.card_sets (id, name, slug, is_active) values
      (s1, 'EO ' || v_tag, 'eo-' || v_tag, true), (s2, 'EO otra ' || v_tag, 'eoo-' || v_tag, true);
    insert into public.cards (id, set_id, slug, name, rarity, power, sort_order, is_active) values
      (c_comun, s1, 'eo-c-' || v_tag, 'EO común', 'comun', 1, 99801, true),
      (c_rara, s1, 'eo-r-' || v_tag, 'EO rara', 'rara', 1, 99802, true),
      (c_epica, s1, 'eo-e-' || v_tag, 'EO épica', 'epica', 1, 99803, true),
      (c_legend, s1, 'eo-l-' || v_tag, 'EO legendaria', 'legendaria', 1, 99804, true),
      (c_apagada, s1, 'eo-x-' || v_tag, 'EO apagada', 'comun', 1, 99805, false),
      (c_medalla, s1, 'eo-m-' || v_tag, 'EO de medalla', 'comun', 1, 99806, true),
      (c_otra, s2, 'eo-o-' || v_tag, 'EO de otra expansión', 'comun', 1, 99807, true);
    update public.cards set is_medal_reward = true where id = c_medalla;
    insert into public.pack_types (name, cards_count, rarity_weights, allowed_set_ids)
      values ('EO Sobre ' || v_tag, 2, '{"comun":100}', array[s1]) returning id into p1;

    perform public.admin_save_pack_rule(adm, r1, jsonb_build_object('name', 'EO 1 ' || v_tag, 'pack_type_id', p1, 'audience', 'list',
      'cadence', 'every_days', 'every_days', 7, 'quantity', 1), array['temp-a-' || v_tag || '@example.invalid', 'temp-b-' || v_tag || '@example.invalid']);
    perform public.admin_save_pack_rule(adm, r2, jsonb_build_object('name', 'EO 2 ' || v_tag, 'pack_type_id', p1, 'audience', 'list',
      'cadence', 'every_days', 'every_days', 7, 'quantity', 1), array['temp-a-' || v_tag || '@example.invalid']);
    select id into fa from public.pack_rule_players where rule_id = r1 and user_id = a;
    select id into fb from public.pack_rule_players where rule_id = r1 and user_id = b;
    select id into fsin from public.pack_rule_players where rule_id = r2 and user_id = a;
    update public.pack_rule_players set stored_count = 10 where id in (fa, fb, fsin);
    update public.pack_rules set pick_one_of_three = true where id = r1;

    -- ======================== 2. LA OFERTA ========================
    r := r || ('Sin la casilla no hay oferta|{"offer": null}|' || pg_temp.como(a, format('public.get_pack_offer(%L)', fsin))::text);
    v := pg_temp.como(a, format('public.get_pack_offer(%L)', fa));
    o1 := (v #>> '{offer,id}')::uuid;
    r := r || ('La oferta solo trae id, imagen y piel|offer · id,pack_image_url,skin|' ||
      (select string_agg(k, ',') from jsonb_object_keys(v) k) || ' · ' || (select string_agg(k, ',' order by k) from jsonb_object_keys(v -> 'offer') k));
    select good_position into v_bueno from public.pack_offers where id = o1;
    w := pg_temp.como(a, format('public.get_pack_offer(%L)', fa));
    r := r || ('Al recargar: la misma oferta y el mismo bueno|true|' ||
      (w = v and (select good_position from public.pack_offers where id = o1) = v_bueno)::text);
    r := r || ('Una sola oferta pendiente por programación|1|' || (select count(*) from public.pack_offers where player_row_id = fa));
    r := r || ('A no puede leer pack_offers|permission denied for table pack_offers|' || pg_temp.err_sentencia(a, 'select * from public.pack_offers'));
    r := r || ('anon tampoco|permission denied for table pack_offers|' || pg_temp.err_sentencia(null, 'select * from public.pack_offers', 'anon'));
    r := r || ('A no puede sortearse una carta|permission denied for function draw_bonus_card|' ||
      pg_temp.err_sentencia(a, format('select public.draw_bonus_card(%L, %L)', a, p1)));
    r := r || ('B no ve ni elige la oferta de A|Ese sobre no existe. · Esa elección ya no existe.|' ||
      (pg_temp.como(b, format('public.get_pack_offer(%L)', fa)) ->> '__error') || ' · ' || (pg_temp.elegir(b, o1, 1) ->> '__error'));
    r := r || ('La posición va de 1 a 3|Elige uno de los tres sobres. · Elige uno de los tres sobres.|' ||
      (pg_temp.elegir(a, o1, 0) ->> '__error') || ' · ' || (pg_temp.elegir(a, o1, 4) ->> '__error'));

    -- ======================== 3. EL SORTEO DE LA POSICIÓN ========================
    delete from public.pack_offers where player_row_id = fa;
    for v_i in 1..3000 loop
      o1 := pg_temp.oferta(a, fa);
      select good_position into v_bueno from public.pack_offers where id = o1;
      v_cuenta[v_bueno] := v_cuenta[v_bueno] + 1;
      delete from public.pack_offers where id = o1;
    end loop;
    r := r || ('3000 ofertas: cada posición entre 880 y 1120 (' || array_to_string(v_cuenta, ', ') || ')|true|' ||
      (v_cuenta[1] + v_cuenta[2] + v_cuenta[3] = 3000 and (select bool_and(x between 880 and 1120) from unnest(v_cuenta) x))::text);

    -- ======================== 4. ELEGIR ========================
    o1 := pg_temp.oferta(a, fa);
    select good_position into v_bueno from public.pack_offers where id = o1;
    -- Apagar la casilla no toca la oferta que ya existe.
    update public.pack_rules set pick_one_of_three = false where id = r1;
    r := r || ('Apagar la casilla no cambia la oferta pendiente|true|' || (pg_temp.oferta(a, fa) = o1 and
      (select good_position from public.pack_offers where id = o1) = v_bueno)::text);
    update public.pack_rules set pick_one_of_three = true where id = r1;

    select coalesce((select packs_opened from public.medal_player_state where user_id = a), 0) into v_abiertos;
    select stored_count into v_guardados from public.pack_rule_players where id = fa;
    v := pg_temp.elegir(a, o1, v_bueno);
    r := r || ('Acierto: dos cartas del sobre y una más|3 · true|' || jsonb_array_length(v -> 'cards') || ' · ' || (v ->> 'won_star'));
    r := r || ('Acierto: la marcada es solo la última|false,false,true|' ||
      (select string_agg(c.card ->> 'is_bonus', ',' order by c.ord) from jsonb_array_elements(v -> 'cards') with ordinality c(card, ord)));
    r := r || ('Acierto: baja 1 sobre y queda un reclamo|1 · 1|' ||
      (v_guardados - (select stored_count from public.pack_rule_players where id = fa)) || ' · ' ||
      (select count(*) from public.pack_rule_claims where player_row_id = fa));
    r := r || ('Acierto: cuenta UN sobre abierto para las medallas|1|' ||
      ((select packs_opened from public.medal_player_state where user_id = a) - v_abiertos));
    r := r || ('La oferta queda elegida y ligada al reclamo|chosen true|' ||
      (select status || ' ' || (claim_id = (v ->> 'claim_id')::uuid)::text from public.pack_offers where id = o1));
    r := r || ('Segundo intento sobre la misma oferta|Ya elegiste un sobre.|' || (pg_temp.elegir(a, o1, v_bueno) ->> '__error'));

    o1 := pg_temp.oferta(a, fa);
    select good_position into v_bueno from public.pack_offers where id = o1;
    w := pg_temp.elegir(a, o1, (v_bueno % 3) + 1);
    r := r || ('Sin acierto: las dos cartas normales|2 · false|' || jsonb_array_length(w -> 'cards') || ' · ' || (w ->> 'won_star'));
    r := r || ('Con y sin acierto, la respuesta trae los mismos campos|' ||
      (select string_agg(k, ',' order by k) from jsonb_object_keys(v) k) || '|' || (select string_agg(k, ',' order by k) from jsonb_object_keys(w) k));
    r := r || ('Y cada carta también|' ||
      (select string_agg(k, ',' order by k) from jsonb_object_keys(v -> 'cards' -> 2) k) || '|' ||
      (select string_agg(k, ',' order by k) from jsonb_object_keys(w -> 'cards' -> 0) k));
    r := r || ('Devuelve lo de claim_scheduled_pack más won_star|cards,claim_id,pack_image_url,pack_type_name,skin,stored_count,trade_default,won_star|' ||
      (select string_agg(k, ',' order by k) from jsonb_object_keys(w) k));

    -- ======================== 5. LA CARTA EXTRA ========================
    for v_i in 1..4000 loop
      v_nombre := public.draw_bonus_card(b, p1) ->> 'name';
      v_extra := jsonb_set(v_extra, array[v_nombre], to_jsonb(coalesce((v_extra ->> v_nombre)::integer, 0) + 1));
    end loop;
    r := r || ('La extra sale solo de las cartas del sobre (ni apagadas, ni de medalla, ni de otra expansión)|EO común,EO legendaria,EO rara,EO épica|' ||
      (select string_agg(k, ',' order by k collate "C") from jsonb_object_keys(v_extra) k));
    r := r || ('4000 extras cerca de 84/10/5/1 (' || v_extra::text || ')|true|' || (
      (v_extra ->> 'EO común')::integer between 3240 and 3480 and (v_extra ->> 'EO rara')::integer between 310 and 490
      and (v_extra ->> 'EO épica')::integer between 135 and 270 and (v_extra ->> 'EO legendaria')::integer between 10 and 75)::text);

    update public.cards set is_active = false where id = c_legend;
    v_extra := '{}';
    for v_i in 1..2000 loop
      v_nombre := public.draw_bonus_card(b, p1) ->> 'name';
      v_extra := jsonb_set(v_extra, array[v_nombre], to_jsonb(coalesce((v_extra ->> v_nombre)::integer, 0) + 1));
    end loop;
    r := r || ('Sin legendarias se reparte 84/10/5 (' || v_extra::text || ')|true|' || (
      v_extra -> 'EO legendaria' is null and (v_extra ->> 'EO común')::integer between 1620 and 1770
      and (v_extra ->> 'EO rara')::integer between 140 and 260 and (v_extra ->> 'EO épica')::integer between 60 and 145)::text);
    update public.cards set is_active = false where id in (c_comun, c_rara, c_epica);
    update public.cards set is_active = true where id = c_legend;
    r := r || ('Si el sobre solo tiene legendarias, sale esa|EO legendaria|' || (public.draw_bonus_card(b, p1) ->> 'name'));
    update public.cards set is_active = true where id in (c_comun, c_rara, c_epica);

    -- Las mismas reglas que open_pack_for_user: cada uno da las mismas cartas posibles.
    select string_agg(distinct x, ',' order by x) into v_texto from (
      select (public.open_pack_for_user(b, p1) -> 'cards' -> 0 ->> 'name') as x from generate_series(1, 200)) t;
    r := r || ('open_pack_for_user con este sobre (solo comunes) da la misma común que la extra|EO común|' || v_texto);

    -- ======================== 6. CASOS ========================
    o1 := pg_temp.oferta(a, fa);
    update public.pack_rule_players set stored_count = 0, next_due_at = public.game_now() + interval '7 days' where id = fa;
    v := pg_temp.elegir(a, o1, 1);
    r := r || ('Sin sobres listos: responde, no falla|true · No tienes sobres listos para abrir.|' || (v ->> 'cancelled') || ' · ' || (v ->> 'message'));
    r := r || ('Y la oferta queda cancelada|0|' || (select count(*) from public.pack_offers where id = o1));
    r := r || ('Sin sobres listos no se crea oferta|{"offer": null}|' || pg_temp.como(a, format('public.get_pack_offer(%L)', fa))::text);
    update public.pack_rule_players set stored_count = 5 where id = fa;

    o1 := pg_temp.oferta(b, fb);
    update public.profiles set banned_until = current_date + 1 where id = b;
    r := r || ('Un baneado no puede pedir ni elegir|Tu cuenta está inhabilitada temporalmente y no puede abrir sobres. · Tu cuenta está inhabilitada temporalmente y no puede abrir sobres.|' ||
      (pg_temp.como(b, format('public.get_pack_offer(%L)', fb)) ->> '__error') || ' · ' || (pg_temp.elegir(b, o1, 1) ->> '__error'));
    update public.profiles set banned_until = null where id = b;

    update public.profiles set patron_tier = 'heraldo', is_patron = true where id = b;
    perform public.admin_save_pack_rule(adm, r3, jsonb_build_object('name', 'EO 3 ' || v_tag, 'pack_type_id', p1, 'audience', 'patrons',
      'patron_tier', 'heraldo', 'cadence', 'monthly', 'day_of_month', 1, 'quantity', 1, 'first_immediately', true));
    update public.pack_rules set pick_one_of_three = true where id = r3;
    update public.pack_rule_players set stored_count = 1 where rule_id = r3 and user_id = b;
    o1 := pg_temp.oferta(b, (select id from public.pack_rule_players where rule_id = r3 and user_id = b));
    r := r || ('Una regla de nivel de Patreon funciona con un Patreon de ese nivel|2 cartas o 3|' ||
      case when jsonb_array_length(pg_temp.elegir(b, o1, 1) -> 'cards') in (2, 3) then '2 cartas o 3' else 'no' end);

    -- Eliminar la regla con una oferta elegida y otra pendiente.
    o1 := pg_temp.oferta(a, fa);
    v_texto := public.admin_delete_pack_rule(adm, r1, false) ->> 'deleted';
    r := r || ('1.4.C elimina la regla con ofertas sin error|true|' || v_texto);
    r := r || ('Y borra sus ofertas|0|' || (select count(*) from public.pack_offers where player_row_id in (fa, fb)));

    perform public.delete_user_account(b, 'system');
    r := r || ('Borrar una cuenta se lleva sus ofertas|0|' || (select count(*) from public.pack_offers where user_id = b));

    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;
      end if;
  end;

  r := r || ('Sin datos: cuentas de prueba que quedaron|0|' || (select count(*) from auth.users where email like 'temp-%' || v_tag || '@example.invalid'));
  r := r || ('Sin datos: ofertas y reglas como antes|' || v_ofertas || ' · ' || v_reglas || '|' ||
    (select count(*) from public.pack_offers) || ' · ' || (select count(*) from public.pack_rules));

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

select * from pg_temp.prueba_elegir_sobre();
