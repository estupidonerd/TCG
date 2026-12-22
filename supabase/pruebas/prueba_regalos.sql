-- ============================================================================
-- PRUEBA: destinatarios de los regalos (migración 20261114000000_gifts_by_player).
-- Para el SQL Editor de PRUEBAS. NO DEJA DATOS: todo corre dentro de un bloque que siempre se deshace
-- (rollback interno provocado a propósito). Crea cuentas, una expansión, una carta y regalos de mentira; para
-- probar el tope crea además 2001 cuentas, así que tarda unos segundos.
--
--   1. Por jugador, y por jugador y correo a la vez: nadie recibe dos veces.
--   2. La revisión y el envío dan los mismos números, y la revisión no guarda nada.
--   3. Suspendidas: por jugador y por correo les llega; con «Todos» no.
--   4. «Todos» no se combina. Sin destinatarios. Cuentas que ya no existen.
--   5. Tope de 2000 destinatarios entre jugadores y correos.
--   6. La llamada de la aplicación publicada (sin jugadores), permisos y apertura.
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

-- El regalo como lo envían las acciones del admin: la respuesta, o {"__error": …}.
create or replace function pg_temp.regalo(
  p_admin uuid, p_card uuid, p_audience text, p_emails text[], p_user_ids uuid[], p_dry boolean)
returns jsonb
language plpgsql
as $fn$
begin
  return public.create_gift_batch(
    p_admin_id => p_admin, p_title => 'SA regalo de prueba', p_message => null, p_pack_type_id => null,
    p_cards => jsonb_build_array(jsonb_build_object('card_id', p_card, 'quantity', 1)),
    p_audience => p_audience, p_emails => p_emails, p_dry_run => p_dry, p_user_ids => p_user_ids);
exception when others then
  return jsonb_build_object('__error', sqlerrm);
end;
$fn$;

-- Los tres números que la pantalla muestra, para compararlos entre revisión y envío.
create or replace function pg_temp.cifras(p jsonb)
returns text
language sql
as $fn$
  select coalesce(p ->> '__error', (p ->> 'recipients_count') || ' · ' || jsonb_array_length(p -> 'not_found') || ' · ' || (p ->> 'missing_players'));
$fn$;

create or replace function pg_temp.regalos_de(p_batch jsonb)
returns text
language sql
as $fn$
  select count(*)::text || ' · ' || count(distinct user_id)::text from public.gifts where batch_id = (p_batch ->> 'batch_id')::uuid;
$fn$;

create or replace function pg_temp.prueba_regalos()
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
  sus uuid := gen_random_uuid();
  c_set uuid := gen_random_uuid();
  c_card uuid := gen_random_uuid();
  v jsonb;
  w jsonb;
  v_muchos uuid[];
  v_correos text[];
  v_antes bigint;
  v_sin_baneadas bigint;
  v_lotes bigint;
  v_cuentas bigint;
begin
  select count(*) into v_lotes from public.gift_batches;
  select count(*) into v_cuentas from auth.users;

  begin
    -- ===== Datos (todo se deshace al final) =====
    insert into auth.users (id, email, raw_user_meta_data) values
      (adm, 'reg-adm-' || v_tag || '@example.invalid', '{"full_name":"RG Admin"}'),
      (j1, 'reg-j1-' || v_tag || '@example.invalid', '{"full_name":"RG Uno"}'),
      (j2, 'reg-j2-' || v_tag || '@example.invalid', '{"full_name":"RG Dos"}'),
      (j3, 'reg-j3-' || v_tag || '@example.invalid', '{"full_name":"RG Tres"}'),
      (sus, 'reg-sus-' || v_tag || '@example.invalid', '{"full_name":"RG Suspendida"}');
    update public.profiles set is_admin = true where id = adm;
    update public.profiles set banned_until = current_date + 5 where id = sus;
    insert into public.card_sets (id, name, slug, is_active) values (c_set, 'RG ' || v_tag, 'rg-' || v_tag, true);
    insert into public.cards (id, set_id, slug, name, rarity, power, sort_order, is_active)
    values (c_card, c_set, 'rg-' || v_tag, 'RG Carta ' || v_tag, 'comun', 1, 99800, true);

    -- ======================== 1 y 2. SIN DUPLICADOS; REVISIÓN = ENVÍO ========================
    select count(*) into v_antes from public.gift_batches;
    v := pg_temp.regalo(adm, c_card, 'emails', null, array[j1, j2], true);
    r := r || ('Por jugador, revisión: dos elegidos|2 · 0 · 0|' || pg_temp.cifras(v));
    r := r || ('La revisión no guarda nada|0|' || ((select count(*) from public.gift_batches) - v_antes));
    w := pg_temp.regalo(adm, c_card, 'emails', null, array[j1, j2], false);
    r := r || ('Por jugador, envío: los mismos números que la revisión|2 · 0 · 0|' || pg_temp.cifras(w));
    r := r || ('…un regalo por jugador|2 · 2|' || pg_temp.regalos_de(w));

    v := pg_temp.regalo(adm, c_card, 'emails', array['  REG-J1-' || upper(v_tag) || '@EXAMPLE.invalid '], array[j1], true);
    w := pg_temp.regalo(adm, c_card, 'emails', array['  REG-J1-' || upper(v_tag) || '@EXAMPLE.invalid '], array[j1], false);
    r := r || ('El mismo jugador por ficha y por correo cuenta una vez|1 · 0 · 0|' || pg_temp.cifras(v));
    r := r || ('…y recibe un solo regalo|1 · 1|' || pg_temp.regalos_de(w));

    v_correos := array['reg-j2-' || v_tag || '@example.invalid', 'reg-j3-' || v_tag || '@example.invalid', 'nadie-' || v_tag || '@example.invalid'];
    v := pg_temp.regalo(adm, c_card, 'emails', v_correos, array[j1, j2, j1], true);
    w := pg_temp.regalo(adm, c_card, 'emails', v_correos, array[j1, j2, j1], false);
    r := r || ('Fichas y correos mezclados, con repetidos: tres cuentas y un correo sin cuenta|3 · 1 · 0|' || pg_temp.cifras(v));
    r := r || ('…la revisión y el envío dan lo mismo|' || pg_temp.cifras(v) || '|' || pg_temp.cifras(w));
    r := r || ('…tres regalos, uno por cuenta|3 · 3|' || pg_temp.regalos_de(w));

    -- ======================== 3. SUSPENDIDAS ========================
    w := pg_temp.regalo(adm, c_card, 'emails', null, array[sus], false);
    r := r || ('A una cuenta suspendida elegida como jugador le llega|1 · 1|' || pg_temp.regalos_de(w));
    r := r || ('…por correo también, como antes|1 · 0 · 0|' || pg_temp.cifras(pg_temp.regalo(adm, c_card, 'emails', array['reg-sus-' || v_tag || '@example.invalid'], null, true)));
    r := r || ('…y no lo puede abrir mientras esté suspendida|1|' ||
      (pg_temp.como(sus, format('public.open_gift(%L)', (select id from public.gifts where user_id = sus limit 1))) ? '__error')::integer);
    select count(*) into v_sin_baneadas from public.profiles p where not public.is_banned(p.id);
    v := pg_temp.regalo(adm, c_card, 'all', null, null, true);
    r := r || ('«Todos» sigue sin las suspendidas|' || v_sin_baneadas || '|' || (v ->> 'recipients_count'));

    -- ======================== 4. «TODOS», VACÍOS Y CUENTAS QUE NO EXISTEN ========================
    r := r || ('«Todos» no se combina con jugadores|«Todos los jugadores» no se combina con jugadores ni correos.|' || pg_temp.cifras(pg_temp.regalo(adm, c_card, 'all', null, array[j1], true)));
    r := r || ('«Todos» no se combina con correos|«Todos los jugadores» no se combina con jugadores ni correos.|' ||
      pg_temp.cifras(pg_temp.regalo(adm, c_card, 'all', array['reg-j1-' || v_tag || '@example.invalid'], null, false)));
    r := r || ('Sin jugadores ni correos|Elige al menos un jugador o escribe un correo.|' || pg_temp.cifras(pg_temp.regalo(adm, c_card, 'emails', array['  '], '{}', true)));
    r := r || ('Una ficha de una cuenta que ya no existe se informa|1 · 0 · 1|' || pg_temp.cifras(pg_temp.regalo(adm, c_card, 'emails', null, array[j1, gen_random_uuid()], true)));
    r := r || ('Si no queda ninguna cuenta, no se envía|No hay destinatarios para este regalo.|' || pg_temp.cifras(pg_temp.regalo(adm, c_card, 'emails', null, array[gen_random_uuid()], false)));

    -- ======================== 5. TOPE DE 2000 ========================
    select array_agg(gen_random_uuid()) into v_muchos from generate_series(1, 2001);
    insert into auth.users (id, email) select id, 'reg-' || v_tag || '-' || i || '@example.invalid' from unnest(v_muchos) with ordinality as t(id, i);
    r := r || ('2000 jugadores: se puede|2000 · 0 · 0|' || pg_temp.cifras(pg_temp.regalo(adm, c_card, 'emails', null, v_muchos[1:2000], true)));
    r := r || ('2001 jugadores: no|Máximo 2000 destinatarios por regalo, entre jugadores y correos (este tiene 2001).|' ||
      pg_temp.cifras(pg_temp.regalo(adm, c_card, 'emails', null, v_muchos, true)));
    select array_agg('reg-' || v_tag || '-' || i || '@example.invalid') into v_correos from generate_series(1501, 2001) i;
    r := r || ('1500 jugadores más 501 correos distintos pasan el tope|Máximo 2000 destinatarios por regalo, entre jugadores y correos (este tiene 2001).|' ||
      pg_temp.cifras(pg_temp.regalo(adm, c_card, 'emails', v_correos, v_muchos[1:1500], false)));
    select array_agg('nadie-' || i || '@example.invalid') into v_correos from generate_series(1, 2001) i;
    r := r || ('Más de 2000 correos se sigue rechazando como antes|Máximo 2000 correos por regalo.|' || pg_temp.cifras(pg_temp.regalo(adm, c_card, 'emails', v_correos, null, true)));

    -- ======================== 6. COMPATIBILIDAD, PERMISOS Y APERTURA ========================
    v := public.create_gift_batch(p_admin_id => adm, p_title => 'SA antigua', p_message => null, p_pack_type_id => null,
      p_cards => jsonb_build_array(jsonb_build_object('card_id', c_card, 'quantity', 1)), p_audience => 'emails',
      p_emails => array['reg-j1-' || v_tag || '@example.invalid'], p_dry_run => true, p_packs => '[]'::jsonb);
    r := r || ('La llamada de la app publicada (sin jugadores) sigue funcionando|1|' || (v ->> 'recipients_count'));
    r := r || ('Un jugador no puede crear regalos|permission denied for function create_gift_batch|' ||
      coalesce(pg_temp.como(j1, format('public.create_gift_batch(%L, ''x'', null, null, ''[]''::jsonb, ''all'', null, true)', adm)) ->> '__error', 'sin error'));
    w := pg_temp.como(j2, format('public.open_gift(%L)', (select id from public.gifts where user_id = j2 limit 1)));
    r := r || ('El regalo se abre como siempre|1|' || jsonb_array_length(w -> 'cards'));

    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;
      end if;
  end;

  r := r || ('Sin datos: las cuentas son las de antes|' || v_cuentas || '|' || (select count(*) from auth.users));
  r := r || ('Sin datos: los regalos son los de antes|' || v_lotes || '|' || (select count(*) from public.gift_batches));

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

select * from pg_temp.prueba_regalos();
