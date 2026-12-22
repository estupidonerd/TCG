-- ============================================================================
-- PRUEBA: las temporadas (migraciones 20261027000000_seasons y 20261112000000_season_options).
-- Para el SQL Editor de PRUEBAS. NO DEJA DATOS: todo corre dentro de un bloque que siempre se deshace
-- (rollback interno provocado a propósito), así que si ya había temporadas, cartas o jugadores,
-- vuelven a como estaban. Crea 41 jugadores de mentira, cartas de mentira (el resto se apaga dentro del
-- bloque), una legendaria de la tienda y mueve el reloj de pruebas solo ahí dentro.
--
--   1. Qué suma a la temporada y qué no (reto diario sí; consuelo de la forja y regalos del admin no).
--   2. El modo «ritmo» (sin fecha de fin) y el modo «temporada»; el máximo a hoy y el de toda la temporada.
--   3. Poner la fecha de fin: sin el nombre de la siguiente falla; con él la crea justo en ese instante; mover,
--      adelantar, fechas en el pasado, solapes y temporadas abiertas.
--   4. La franja: sin franja con menos de 30 jugadores, con 30 o más la correcta y cuánto falta; el empate; los
--      excluidos y baneados.
--   5. La advertencia amarilla del admin (las rojas ya no existen).
--   6. El premio personalizado: oculto es borrador y no viaja; visible se revela, no se oculta, solo sube y no se quita.
--   7. Cerrar (no antes de la fecha), vista previa, anuncio con el premio por defecto (una sola vez y por grupos, sin
--      repetir), falla sin cartas y no guarda nada; la legendaria solo excluye el ciclo en curso; anuncio por 7 días;
--      ventana de fin.
--   10. Las combinaciones de cartas al top 10 y premio personalizado, y lo que ve cada puesto. Anunciar con el premio
--       oculto lo vuelve visible (quitado antes, no), y se revela en el bloque del anuncio.
--   7b. Cartas secretas (2.19): una carta marcada is_secret entra en el grupo «alta» del premio por defecto y deja de salir en «rara».
--   8. Permisos y privacidad: nada de posiciones, nombres ni totales de otros; season_winners no se lee directo (ni su total ni ninguna otra columna).
--   9. Recalcular los totales y que no queda ningún dato.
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

create or replace function pg_temp.err_sentencia(p_uid uuid, p_sql text)
returns text
language plpgsql
as $fn$
begin
  perform set_config('request.jwt.claim.sub', p_uid::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    execute p_sql;
    execute 'reset role';
    return 'sin error';
  exception when others then
    execute 'reset role';
    return sqlerrm;
  end;
end;
$fn$;

-- Ejecuta una expresión como el admin (sin sesión de jugador): su error, o «sin error».
create or replace function pg_temp.err_servicio(p_expr text)
returns text
language plpgsql
as $fn$
begin
  execute 'select ' || p_expr;
  return 'sin error';
exception when others then
  return sqlerrm;
end;
$fn$;

-- Ejecuta una sentencia como el dueño y devuelve su error, o «sin error».
create or replace function pg_temp.sentencia(p_sql text)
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

create or replace function pg_temp.reloj(p_ts timestamptz)
returns void
language plpgsql
as $fn$
begin
  update public.game_settings set allow_test_clock = true, test_clock_offset_minutes = 0;
  update public.game_settings set test_clock_offset_minutes = round(extract(epoch from (p_ts - now())) / 60)::integer;
end;
$fn$;

-- Las 12:00 (hora de Colombia) de un día, más unos minutos.
create or replace function pg_temp.fecha(p_dia date, p_min integer default 0)
returns void
language sql
as $fn$
  select pg_temp.reloj(((p_dia + time '12:00')::timestamp at time zone 'America/Bogota') + make_interval(mins => p_min));
$fn$;

create or replace function pg_temp.progreso(p_uid uuid)
returns jsonb
language sql
as $fn$
  select pg_temp.como(p_uid, 'public.get_my_season_progress()');
$fn$;

-- El total de un jugador en una temporada (0 si no tiene fila).
create or replace function pg_temp.total(p_season uuid, p_uid uuid)
returns integer
language sql
as $fn$
  select coalesce((select total from public.season_user_totals where season_id = p_season and user_id = p_uid), 0);
$fn$;

-- Cartas entregadas sin contar las que regalan las medallas (si el proyecto tiene medallas de «primera carta»).
create or replace function pg_temp.cartas()
returns bigint
language sql
as $fn$
  select count(*) from public.user_cards uc join public.cards c on c.id = uc.card_id where not c.is_medal_reward;
$fn$;

-- Con 'p_n' jugadores (u[i] gana i×100, así el puesto 1 es u[p_n]) termina la temporada abierta, la cierra y deja la siguiente.
create or replace function pg_temp.temporada_cerrada(p_season uuid, p_u uuid[], p_n integer, p_dia date, p_siguiente text)
returns uuid
language plpgsql
as $fn$
declare
  v_i integer;
  v_next uuid;
begin
  perform pg_temp.fecha(p_dia);
  delete from public.season_user_totals where season_id = p_season;
  for v_i in 1..p_n loop
    perform public.grant_coins(p_u[v_i], v_i * 100, 'daily_correct', null, null, 'tp-c-' || p_season || '-' || v_i);
  end loop;
  v_next := (public.admin_set_season_end(p_season, public.game_now() + interval '1 hour', p_siguiente, null) -> 'next' ->> 'id')::uuid;
  perform pg_temp.fecha(p_dia, 120);
  perform public.admin_close_season(p_season);
  return v_next;
end;
$fn$;

-- «en la lista · con carta · con premio» de una temporada anunciada.
create or replace function pg_temp.resumen(p_season uuid)
returns text
language sql
as $fn$
  select count(*)::text || ' · ' || count(prize_card_id)::text || ' · ' || (count(*) filter (where won_custom_prize))::text
  from public.season_winners where season_id = p_season;
$fn$;

-- Lo que le tocó a un jugador en la temporada anterior: «lista · premio · carta».
create or replace function pg_temp.premios(p_uid uuid)
returns text
language sql
as $fn$
  select coalesce(j #>> '{previous,my_awards,listed}', 'nulo') || ' · ' || coalesce(j #>> '{previous,my_awards,prize}', 'nulo') || ' · ' ||
         coalesce(j #>> '{previous,my_awards,card}', 'nulo')
  from (select pg_temp.progreso(p_uid) as j) t;
$fn$;

create or replace function pg_temp.prueba_temporadas()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $fn$
declare
  u uuid[] := '{}';            -- u[1..40]: los jugadores con monedas; u[41]: sin monedas
  v_set uuid;
  v_s1 uuid;
  v_s2 uuid;
  v_s3 uuid;
  v_s4 uuid;
  v_s5 uuid;
  v_s6 uuid;
  v_s7 uuid;
  i_shop uuid;
  j jsonb;
  j2 jsonb;
  v_text text;
  v_i integer;
  v_cnt integer;
  r text[] := '{}';
  v_clock_antes text;
  v_activas_antes integer;
  v_temporadas_antes integer;
  v_cards_antes integer;
  v_t0 timestamptz;
  l_shop uuid := gen_random_uuid();   -- legendaria de un ciclo de la tienda
  l_libre uuid := gen_random_uuid();  -- legendaria libre
  e1 uuid := gen_random_uuid(); e2 uuid := gen_random_uuid(); e3 uuid := gen_random_uuid(); e4 uuid := gen_random_uuid();
  e5 uuid := gen_random_uuid();       -- épicas (grupo alta)
  r1 uuid := gen_random_uuid(); r2 uuid := gen_random_uuid(); r3 uuid := gen_random_uuid();
  r4 uuid := gen_random_uuid(); r5 uuid := gen_random_uuid(); r6 uuid := gen_random_uuid();  -- raras
  c_com uuid := gen_random_uuid();    -- una común (no es de ningún grupo)
  v_tag text := substr(md5(random()::text), 1, 6);
  v_w jsonb;
begin
  select id into v_set from public.card_sets where is_active order by id limit 1;
  if v_set is null then
    select id into v_set from public.card_sets order by id limit 1;
  end if;
  if v_set is null then
    raise exception 'Hace falta al menos una expansión en Pruebas.';
  end if;
  select allow_test_clock::text || '/' || test_clock_offset_minutes::text into v_clock_antes from public.game_settings where id = true;
  select count(*) into v_activas_antes from public.cards where is_active;
  select count(*) into v_temporadas_antes from public.seasons;

  begin
    -- ===== Datos conocidos (todo se deshace al final) =====
    for v_i in 1..41 loop
      u := u || gen_random_uuid();
      insert into auth.users (id, email, raw_user_meta_data)
      values (u[v_i], 'juandapo+temp-' || v_i || '-' || v_tag || '@gmail.com', jsonb_build_object('full_name', 'JugadorTest_' || v_i));
      update public.profiles set display_name = 'JugadorTest_' || v_i where id = u[v_i];
    end loop;
    update public.card_sets set is_active = false where id <> v_set;
    update public.card_sets set is_active = true where id = v_set;
    update public.cards set is_active = false;
    insert into public.cards (id, set_id, slug, name, rarity, power, sort_order, is_active) values
      (l_shop, v_set, 'tp-' || v_tag || '-ls', 'TP ' || v_tag || ' Legendaria de la tienda', 'legendaria', 1, 99600, true),
      (l_libre, v_set, 'tp-' || v_tag || '-ll', 'TP ' || v_tag || ' Legendaria libre', 'legendaria', 1, 99601, true),
      (e1, v_set, 'tp-' || v_tag || '-e1', 'TP ' || v_tag || ' Épica 1', 'epica', 1, 99602, true),
      (e2, v_set, 'tp-' || v_tag || '-e2', 'TP ' || v_tag || ' Épica 2', 'epica', 1, 99603, true),
      (e3, v_set, 'tp-' || v_tag || '-e3', 'TP ' || v_tag || ' Épica 3', 'epica', 1, 99604, true),
      (e4, v_set, 'tp-' || v_tag || '-e4', 'TP ' || v_tag || ' Épica 4', 'epica', 1, 99605, true),
      (r1, v_set, 'tp-' || v_tag || '-r1', 'TP ' || v_tag || ' Rara 1', 'rara', 1, 99606, true),
      (r2, v_set, 'tp-' || v_tag || '-r2', 'TP ' || v_tag || ' Rara 2', 'rara', 1, 99607, true),
      (r3, v_set, 'tp-' || v_tag || '-r3', 'TP ' || v_tag || ' Rara 3', 'rara', 1, 99608, true),
      (r4, v_set, 'tp-' || v_tag || '-r4', 'TP ' || v_tag || ' Rara 4', 'rara', 1, 99609, true),
      (r5, v_set, 'tp-' || v_tag || '-r5', 'TP ' || v_tag || ' Rara 5', 'rara', 1, 99610, true),
      (r6, v_set, 'tp-' || v_tag || '-r6', 'TP ' || v_tag || ' Rara 6', 'rara', 1, 99611, true),
      (c_com, v_set, 'tp-' || v_tag || '-cc', 'TP ' || v_tag || ' Común', 'comun', 1, 99612, true);
    -- Una variante (de la común): cuenta como carta «secreta» del grupo alta.
    insert into public.cards (id, set_id, slug, name, rarity, power, sort_order, is_active, variant_of)
    values (e5, v_set, 'tp-' || v_tag || '-e5', 'TP ' || v_tag || ' Variante', 'rara', 1, 99613, true, c_com);
    -- No se borra nada de la tienda (puede haber compras reales): se apagan las legendarias que ya existan (dentro del bloque).
    update public.shop_items set active = false where kind = 'legendary';
    insert into public.shop_items (kind, title, price, ref_id, active, starts_at, ends_at, per_user_limit, per_user_period)
    values ('legendary', 'Legendaria del ciclo de prueba', 2000, l_shop, true, timestamptz '2027-02-01', timestamptz '2027-04-01', 1, 'cycle');
    delete from public.seasons;
    update public.game_settings
    set allow_test_clock = true, test_clock_offset_minutes = 0,
        daily_question_count = 3, daily_coins_per_correct = 10, daily_perfect_bonus = 20, weekly_streak_bonus_credits = 150,
        season_min_players_for_bands = 30, season_band_thresholds = '[1, 5, 10, 25, 50]'::jsonb,
        season_warning_days = 30, season_announcement_days = 7,
        season_chest_image_url = 'https://ejemplo.test/cofre.webp';
    v_cards_antes := pg_temp.cartas();

    -- ===== 1. Una temporada abierta y lo que suma =====
    perform pg_temp.fecha(date '2027-03-01');        -- lunes
    v_t0 := public.game_now();
    j := public.admin_create_season('Temporada Uno', null, v_t0, null, null, null);
    v_s1 := (j -> 'season' ->> 'id')::uuid;
    r := r || ('Crear una temporada abierta (sin fecha de fin): queda sin cierre y sin siguiente|nulo · nulo|' ||
      coalesce(j -> 'season' ->> 'ends_at', 'nulo') || ' · ' || coalesce(j ->> 'next', 'nulo'));
    r := r || ('Con una temporada abierta, crear otra falla con el mensaje pedido|Hay una temporada abierta: ponle fecha de fin para programar la siguiente.|' ||
      pg_temp.err_servicio('public.admin_create_season(''Otra'', null, null, null, null, null)'));
    r := r || ('Dos temporadas abiertas o solapadas son imposibles (restricción de la base)|1|' || (select count(*) from public.seasons));

    perform public.grant_coins(u[1], 10, 'daily_correct', null, null, 'tp-1-a');
    r := r || ('Las monedas del reto diario (daily_correct) suman a la temporada|10|' || pg_temp.total(v_s1, u[1]));
    perform public.grant_coins(u[1], 20, 'daily_perfect', null, null, 'tp-1-b');
    perform public.grant_coins(u[1], 150, 'weekly_streak_bonus', null, null, 'tp-1-c');
    perform public.grant_coins(u[1], 5, 'medal', null, null, 'tp-1-d');
    r := r || ('…también el bono perfecto, el bono de la racha semanal y las medallas|185|' || pg_temp.total(v_s1, u[1]));
    perform public.grant_coins(u[1], 5, 'forge_consolation', null, null, 'tp-1-e');
    perform public.grant_coins(u[1], 500, 'admin_gift', null, null, 'tp-1-f');
    perform public.grant_coins(u[1], 50, 'admin_adjust', null, null, 'tp-1-g');
    perform public.grant_coins(u[1], 9, 'refund', null, null, 'tp-1-h');
    r := r || ('El consuelo de la forja, los regalos y ajustes del admin y los reembolsos NO suman|185|' || pg_temp.total(v_s1, u[1]));
    r := r || ('…pero sí entraron al saldo (185 + 5 + 500 + 50 + 9)|749|' || (select balance from public.user_wallets where user_id = u[1]));
    perform public.grant_coins(u[1], 10, 'daily_correct', null, null, 'tp-1-a');
    r := r || ('Repetir una operación con la misma clave no suma dos veces|185|' || pg_temp.total(v_s1, u[1]));
    perform public.spend_coins(u[1], 100, 'shop_purchase', null, null, 'tp-1-s');
    r := r || ('Gastar monedas no resta del total de la temporada|185|' || pg_temp.total(v_s1, u[1]));
    r := r || ('Ganar monedas deja marcado cuándo fue lo último (para desempatar)|sí|' ||
      case when (select last_earned_at from public.season_user_totals where season_id = v_s1 and user_id = u[1]) is not null then 'sí' else 'no' end);

    -- ===== 2. Modo «ritmo» =====
    j := pg_temp.progreso(u[1]);
    r := r || ('Sin fecha de fin: modo ritmo, sin días que quedan y sin el máximo de toda la temporada|ritmo · nulo · false|' ||
      (j #>> '{season,mode}') || ' · ' || coalesce(j #>> '{season,days_left}', 'nulo') || ' · ' || ((j -> 'me') ? 'max_total')::text);
    r := r || ('El máximo a hoy (lunes, día 1): 1 día × (3 × 10 + 20) = 50 y está 0 por debajo (ya lleva 185)|50 · 0|' ||
      (j #>> '{me,max_to_date}') || ' · ' || (j #>> '{me,below_pace}'));
    perform pg_temp.fecha(date '2027-03-03');         -- miércoles
    j := pg_temp.progreso(u[2]);
    r := r || ('Al miércoles (día 3 y primer miércoles): 3 × 50 + 150 = 300 y un jugador sin monedas está 300 por debajo|300 · 300|' ||
      (j #>> '{me,max_to_date}') || ' · ' || (j #>> '{me,below_pace}'));
    perform pg_temp.fecha(date '2027-03-01', 30);
    r := r || ('Sin fecha de fin no se puede cerrar|Ponle fecha de fin primero|' || pg_temp.err_servicio('public.admin_close_season(''' || v_s1 || '''::uuid)'));

    -- ===== 3. Poner la fecha de fin =====
    r := r || ('Poner la fecha de fin sin el nombre de la siguiente falla|Con fecha de fin, el nombre de la temporada siguiente es obligatorio.|' ||
      pg_temp.err_servicio('public.admin_set_season_end(''' || v_s1 || '''::uuid, game_now() + interval ''7 days'', null, null)'));
    r := r || ('…y no cambió nada (sigue abierta y sin siguiente)|nulo · 1|' ||
      coalesce((select ends_at::text from public.seasons where id = v_s1), 'nulo') || ' · ' || (select count(*) from public.seasons));
    v_t0 := public.game_now();
    r := r || ('Una fecha de fin en el pasado falla|La fecha de fin tiene que ser desde ahora en adelante.|' ||
      pg_temp.err_servicio('public.admin_set_season_end(''' || v_s1 || '''::uuid, game_now() - interval ''1 day'', ''Temporada Dos'', null)'));
    j := public.admin_set_season_end(v_s1, v_t0 + interval '7 days', 'Temporada Dos', null);
    v_s2 := (j -> 'next' ->> 'id')::uuid;
    r := r || ('Con el nombre, crea la siguiente empezando justo en la fecha de fin, abierta y sin premio|sí · nulo · Temporada Dos|' ||
      case when (j -> 'next' ->> 'starts_at')::timestamptz = (j -> 'season' ->> 'ends_at')::timestamptz then 'sí' else 'no' end || ' · ' ||
      coalesce(j -> 'next' ->> 'ends_at', 'nulo') || ' · ' || (j -> 'next' ->> 'name'));
    r := r || ('La temporada con fecha de fin queda a 7 días|7 days|' ||
      (((select ends_at from public.seasons where id = v_s1) - v_t0)::text));
    r := r || ('Cerrar antes de la fecha de fin falla|Todavía no termina la temporada: no se puede cerrar antes de su fecha de fin.|' ||
      pg_temp.err_servicio('public.admin_close_season(''' || v_s1 || '''::uuid)'));
    r := r || ('Una temporada que se solapa por fechas la rechaza la base (restricción seasons_no_overlap)|sí|' ||
      case when pg_temp.sentencia('insert into public.seasons (name, starts_at, ends_at) values (''Solapada'', timestamptz ''' || (v_t0 + interval '2 days')::text || ''', timestamptz ''' || (v_t0 + interval '3 days')::text || ''')') like '%seasons_no_overlap%' then 'sí' else 'no' end);
    r := r || ('Con fecha de fin ya no se puede crear otra aparte mientras la siguiente esté abierta|Hay una temporada abierta: ponle fecha de fin para programar la siguiente.|' ||
      pg_temp.err_servicio('public.admin_create_season(''Otra'', null, game_now() - interval ''5 days'', game_now() + interval ''1 day'', ''Y otra'', null)'));
    r := r || ('Hay solo 2 temporadas y una sola abierta|2 · 1|' ||
      (select count(*) from public.seasons) || ' · ' || (select count(*) from public.seasons where ends_at is null));
    -- Mover (atrasar) y adelantar la fecha mueven el inicio de la siguiente.
    j := public.admin_set_season_end(v_s1, v_t0 + interval '9 days', null, null);
    r := r || ('Mover la fecha de fin (atrasarla) funciona y mueve el inicio de la siguiente|sí|' ||
      case when (select starts_at from public.seasons where id = v_s2) = v_t0 + interval '9 days' then 'sí' else 'no' end);
    j := public.admin_set_season_end(v_s1, v_t0 + interval '7 days', null, null);
    r := r || ('Adelantarla funciona y el inicio de la siguiente la sigue|sí|' ||
      case when (select starts_at from public.seasons where id = v_s2) = v_t0 + interval '7 days' then 'sí' else 'no' end);
    r := r || ('Con fecha de fin: modo temporada, 7 días que quedan y el máximo de toda la temporada (8 días × 50 + 1 miércoles × 150 = 550)|temporada · 7 · 550|' ||
      (pg_temp.progreso(u[1]) #>> '{season,mode}') || ' · ' || (pg_temp.progreso(u[1]) #>> '{season,days_left}') || ' · ' || (pg_temp.progreso(u[1]) #>> '{me,max_total}'));

    -- ===== 5 (adelantado). Las barras rojas ya no existen =====
    r := r || ('Fin a 7 días y sin premio: ya no sale ninguna advertencia|0|' || jsonb_array_length(public.admin_season_warnings()));
    update public.seasons set grant_cards = false where id = v_s1;
    r := r || ('…ni apagando las cartas (queda sin cartas y sin premio)|0|' || jsonb_array_length(public.admin_season_warnings()));
    update public.seasons set grant_cards = true where id = v_s1;

    -- ===== 4. Franjas, empate, excluidos y baneados =====
    -- 29 jugadores con monedas (k = 2, 1 y 3 a 29): totales 100 + 10k, salvo k = 1 y k = 2, que empatan en 110.
    perform pg_temp.fecha(date '2027-03-01', 60);
    perform public.grant_coins(u[2], 110, 'daily_correct', null, null, 'tp-2');       -- llega primero
    perform pg_temp.fecha(date '2027-03-01', 90);
    -- u[1] ya lleva 185 de la parte 1: se arma el empate llevando a u[1] a 110 con un reinicio de sus totales
    update public.season_user_totals set total = 0, last_earned_at = null where season_id = v_s1 and user_id = u[1];
    perform public.grant_coins(u[1], 110, 'daily_correct', null, null, 'tp-3');       -- llega después
    for v_i in 3..29 loop
      perform pg_temp.fecha(date '2027-03-01', 100 + v_i);
      perform public.grant_coins(u[v_i], 100 + 10 * v_i, 'daily_correct', null, null, 'tp-k-' || v_i);
    end loop;
    r := r || ('Con 29 jugadores con monedas no sale franja: el motivo es «pocos_jugadores»|nulo · pocos_jugadores|' ||
      coalesce(pg_temp.progreso(u[29]) #>> '{me,band,threshold}', 'nulo') || ' · ' || (pg_temp.progreso(u[29]) #>> '{me,band,reason}'));
    perform pg_temp.fecha(date '2027-03-01', 140);
    perform public.grant_coins(u[30], 400, 'daily_correct', null, null, 'tp-k-30');
    j := pg_temp.progreso(u[30]);
    r := r || ('Con 30 jugadores ya hay franja: el primero queda en el top 5 % (en 30, el 5 % son 1 puesto)|5|' || (j #>> '{me,band,threshold}'));
    r := r || ('…y como es el primero y no hay una franja mejor con puestos (el 1 % de 30 es 0), no le falta nada|nulo|' || coalesce(j #>> '{me,band,coins_to_next_band}', 'nulo'));
    j := pg_temp.progreso(u[29]);
    r := r || ('El segundo (390 monedas) queda en el top 10 % y le faltan 11 para el primero (400 − 390 + 1)|10 · 11 · 5|' ||
      (j #>> '{me,band,threshold}') || ' · ' || (j #>> '{me,band,coins_to_next_band}') || ' · ' || (j #>> '{me,band,next_band}'));
    j := pg_temp.progreso(u[27]);
    r := r || ('Un jugador en el puesto 4 (370): top 25 % y le faltan 11 monedas para el corte del 10 % (el puesto 3 tiene 380 → 380 − 370 + 1)|25 · 11|' ||
      (j #>> '{me,band,threshold}') || ' · ' || (j #>> '{me,band,coins_to_next_band}'));
    j := pg_temp.progreso(u[3]);
    r := r || ('Un jugador fuera del 50 % (el puesto 28 de 30) no tiene franja: motivo «sin_franja»|nulo · sin_franja|' ||
      coalesce(j #>> '{me,band,threshold}', 'nulo') || ' · ' || (j #>> '{me,band,reason}'));
    r := r || ('Un jugador sin monedas: sin franja, motivo «sin_monedas»|sin_monedas|' || (pg_temp.progreso(u[41]) #>> '{me,band,reason}'));
    -- Del 31 al 40.
    for v_i in 31..40 loop
      perform pg_temp.fecha(date '2027-03-01', 150 + v_i);
      perform public.grant_coins(u[v_i], 100 + 10 * v_i, 'daily_correct', null, null, 'tp-k-' || v_i);
    end loop;
    j := pg_temp.progreso(u[38]);
    r := r || ('Con 40 jugadores: el puesto 3 (k = 38, 480) queda en el top 10 % y le faltan 11 para el corte del 5 % (el puesto 2 tiene 490)|10 · 11|' ||
      (j #>> '{me,band,threshold}') || ' · ' || (j #>> '{me,band,coins_to_next_band}'));
    j := pg_temp.progreso(u[32]);
    r := r || ('El puesto 9 (k = 32, 420): top 25 % y 51 monedas para el 10 % (el corte son 4 puestos: el puesto 4 tiene 470 → 470 − 420 + 1)|25 · 51|' ||
      (j #>> '{me,band,threshold}') || ' · ' || (j #>> '{me,band,coins_to_next_band}'));
    -- Empate: u[2] y u[1] tienen 110; u[2] llegó primero y queda arriba.
    j := public.admin_season_leaderboard(v_s1, 100);
    r := r || ('Empate (110 y 110): quien llegó antes (jugador 2) queda arriba del que llegó después (jugador 1)|39 · 40|' ||
      (select (x ->> 'position') from jsonb_array_elements(j) x where x ->> 'user_id' = u[2]::text) || ' · ' ||
      (select (x ->> 'position') from jsonb_array_elements(j) x where x ->> 'user_id' = u[1]::text));
    r := r || ('La lista privada del admin trae los 40 con correo, nombre y total|40 · sí · sí|' ||
      jsonb_array_length(j) || ' · ' ||
      case when (j -> 0 ->> 'email') like 'juandapo+temp-40-%' then 'sí' else 'no' end || ' · ' ||
      case when (j -> 0 ->> 'display_name') = 'JugadorTest_40' and (j -> 0 ->> 'total') = '500' then 'sí' else 'no' end);
    r := r || ('Pedir 0 filas de la lista se rechaza|Se pueden pedir de 1 a 1000 filas.|' || pg_temp.err_servicio('public.admin_season_leaderboard(''' || v_s1 || '''::uuid, 0)'));

    -- Excluidos y baneados: no cuentan en la franja ni ganan, y el top se llena con los siguientes.
    perform public.admin_set_season_exclusion(v_s1, u[40], true, 'Prueba de exclusión');
    update public.profiles set banned_until = current_date + 30 where id = u[39];
    r := r || ('Un jugador excluido no tiene franja|nulo|' || coalesce(pg_temp.progreso(u[40]) #>> '{me,band,threshold}', 'nulo'));
    r := r || ('…y uno baneado tampoco|nulo|' || coalesce(pg_temp.progreso(u[39]) #>> '{me,band,threshold}', 'nulo'));
    r := r || ('Ahora el primero del ranking es el jugador 38 y queda en el top 5 % (38 participantes: el 5 % son 1 puesto)|5|' || (pg_temp.progreso(u[38]) #>> '{me,band,threshold}'));
    j := public.admin_season_leaderboard(v_s1, 100);
    r := r || ('En la lista del admin el excluido y el baneado salen marcados y sin posición|true · true · nulo · nulo|' ||
      (select (x ->> 'excluded') from jsonb_array_elements(j) x where x ->> 'user_id' = u[40]::text) || ' · ' ||
      (select (x ->> 'banned') from jsonb_array_elements(j) x where x ->> 'user_id' = u[39]::text) || ' · ' ||
      coalesce((select (x ->> 'position') from jsonb_array_elements(j) x where x ->> 'user_id' = u[40]::text), 'nulo') || ' · ' ||
      coalesce((select (x ->> 'position') from jsonb_array_elements(j) x where x ->> 'user_id' = u[39]::text), 'nulo'));
    j := public.admin_preview_winners(v_s1);
    r := r || ('La vista previa (sin premio personalizado: los 10 primeros) salta al excluido y al baneado y se llena con los siguientes|10 · 38 · 29 · 0|' ||
      jsonb_array_length(j -> 'winners') || ' · ' ||
      replace((j -> 'winners' -> 0 ->> 'display_name'), 'JugadorTest_', '') || ' · ' ||
      replace((j -> 'winners' -> 9 ->> 'display_name'), 'JugadorTest_', '') || ' · ' ||
      (select count(*) from jsonb_array_elements(j -> 'winners') x where x ->> 'display_name' in ('JugadorTest_40', 'JugadorTest_39')));
    r := r || ('…con el correo para contactarlos y el grupo de cada puesto (1 legendaria; 2 a 5 alta; 6 a 10 rara)|legendaria · alta · alta · rara · rara|' ||
      (j -> 'winners' -> 0 ->> 'group') || ' · ' || (j -> 'winners' -> 1 ->> 'group') || ' · ' || (j -> 'winners' -> 4 ->> 'group') || ' · ' ||
      (j -> 'winners' -> 5 ->> 'group') || ' · ' || (j -> 'winners' -> 9 ->> 'group'));
    r := r || ('…avisa que entrega cartas, que no hay premio personalizado y que nadie lo gana|true · 0 · 0|' ||
      (j ->> 'grant_cards') || ' · ' || (j ->> 'prize_winners') || ' · ' ||
      (select count(*) from jsonb_array_elements(j -> 'winners') x where (x ->> 'custom_prize')::boolean));
    r := r || ('La vista previa no entregó ninguna carta ni guardó ganadores|0 · 0|' ||
      (select count(*) from public.season_winners) || ' · ' || (pg_temp.cartas() - v_cards_antes));
    r := r || ('Con 40 jugadores con monedas, el excluido y el baneado dejan 38 en el ranking|38|' || (select count(*) from public.season_ranking(v_s1)));
    perform public.admin_set_season_exclusion(v_s1, u[40], false, null);
    r := r || ('Quitarle la marca de excluido lo vuelve a contar (39)|39|' || (select count(*) from public.season_ranking(v_s1)));
    perform public.admin_set_season_exclusion(v_s1, u[40], true, 'Prueba de exclusión');

    -- ===== El premio personalizado (en la temporada 2, que está abierta) =====
    j := pg_temp.progreso(u[1]);
    r := r || ('Sin premio: el jugador recibe el cofre de adorno y que hay premio de cartas|false · https://ejemplo.test/cofre.webp · true|' ||
      (j #>> '{prize,configured}') || ' · ' || (j #>> '{prize,chest_image_url}') || ' · ' || (j #>> '{season,cards_prize}'));
    r := r || ('Configurar un premio con 0 ganadores falla|La cantidad de ganadores tiene que ser 1 o más.|' ||
      pg_temp.err_servicio('public.admin_update_season(''' || v_s2 || '''::uuid, null, null, ''Premio'', null, 0)'));
    r := r || ('Mostrar un premio que no está configurado se rechaza|Primero configura el premio (texto y ganadores) para mostrarlo.|' ||
      pg_temp.err_servicio('public.admin_set_season_options(''' || v_s2 || '''::uuid, null, true)'));
    j := public.admin_update_season(v_s2, null, null, 'Una carta firmada', 'https://ejemplo.test/premio1.webp', 3);
    r := r || ('Al configurar el premio queda oculto, con prize_version = 1|sí · false · 1 · 3|' ||
      case when (j ->> 'prize_set_at') is not null then 'sí' else 'no' end || ' · ' || (j ->> 'prize_visible') || ' · ' ||
      (j ->> 'prize_version') || ' · ' || (j ->> 'winners_count'));
    -- Para ver el premio de la 2 como «actual», se adelanta el reloj más allá del inicio de la 2.
    perform pg_temp.fecha(date '2027-03-09');
    j := pg_temp.progreso(u[1]);
    r := r || ('Oculto: el jugador no recibe el premio, solo el cofre de adorno|false · https://ejemplo.test/cofre.webp|' ||
      (j #>> '{prize,configured}') || ' · ' || (j #>> '{prize,chest_image_url}'));
    r := r || ('…y en toda la respuesta no viajan ni el texto ni la imagen del premio|0 · 0|' ||
      position('Una carta firmada' in j::text) || ' · ' || position('premio1.webp' in j::text));
    r := r || ('…no puede marcarlo como visto|Esa temporada no tiene un premio para ver.|' ||
      pg_temp.err_sentencia(u[1], 'select public.mark_season_prize_seen(''' || v_s2 || '''::uuid)'));
    j := public.admin_update_season(v_s2, null, null, 'Otro texto del borrador', 'https://ejemplo.test/borrador.webp', 2);
    r := r || ('Oculto es borrador: se cambia el texto y la imagen y se baja N, sin subir la versión|1 · 2|' ||
      (j ->> 'prize_version') || ' · ' || (j ->> 'winners_count'));
    j := public.admin_update_season(v_s2, null, null, null, null, null);
    r := r || ('…y se puede quitar del todo|nulo · 0 · nulo|' || coalesce(j ->> 'prize_set_at', 'nulo') || ' · ' || (j ->> 'prize_version') || ' · ' ||
      coalesce(j ->> 'winners_count', 'nulo'));
    j := public.admin_update_season(v_s2, null, null, 'Una carta firmada', 'https://ejemplo.test/premio1.webp', 3);
    j := public.admin_set_season_options(v_s2, null, true);
    r := r || ('Encender «mostrar el premio» lo hace visible y no sube la versión|true · 1|' || (j ->> 'prize_visible') || ' · ' || (j ->> 'prize_version'));
    j := pg_temp.progreso(u[1]);
    r := r || ('Visible: el jugador lo recibe y todavía no lo ha visto (punto rojo)|true · Una carta firmada · 3 · false|' ||
      (j #>> '{prize,configured}') || ' · ' || (j #>> '{prize,text}') || ' · ' || (j #>> '{prize,winners_count}') || ' · ' || (j #>> '{prize,seen}'));
    r := r || ('Una vez visible no se puede ocultar|El premio ya se mostró a los jugadores: no se puede ocultar.|' ||
      pg_temp.err_servicio('public.admin_set_season_options(''' || v_s2 || '''::uuid, null, false)'));
    perform pg_temp.err_sentencia(u[1], 'select public.mark_season_prize_seen(''' || v_s2 || '''::uuid)');
    r := r || ('Tras mark_season_prize_seen aparece como visto|true|' || (pg_temp.progreso(u[1]) #>> '{prize,seen}'));
    r := r || ('Otro jugador todavía no lo ha visto|false|' || (pg_temp.progreso(u[2]) #>> '{prize,seen}'));
    j := public.admin_update_season(v_s2, null, null, 'Una carta firmada y un póster', 'https://ejemplo.test/premio1.webp', 3);
    r := r || ('Cambiar el texto sube prize_version a 2 y vuelve a «no visto»|2 · false|' ||
      (j ->> 'prize_version') || ' · ' || (pg_temp.progreso(u[1]) #>> '{prize,seen}'));
    perform pg_temp.err_sentencia(u[1], 'select public.mark_season_prize_seen(''' || v_s2 || '''::uuid)');
    j := public.admin_update_season(v_s2, null, null, 'Una carta firmada y un póster', 'https://ejemplo.test/premio2.webp', 3);
    r := r || ('Cambiar la imagen sube prize_version a 3 y vuelve a «no visto»|3 · false|' ||
      (j ->> 'prize_version') || ' · ' || (pg_temp.progreso(u[1]) #>> '{prize,seen}'));
    j := public.admin_update_season(v_s2, 'Temporada Dos (renombrada)', null, 'Una carta firmada y un póster', 'https://ejemplo.test/premio2.webp', 3);
    r := r || ('Cambiar solo el nombre no sube la versión|3|' || (j ->> 'prize_version'));
    j := public.admin_update_season(v_s2, null, null, 'Una carta firmada y un póster', 'https://ejemplo.test/premio2.webp', 5);
    r := r || ('Subir winners_count (3 a 5) funciona|5|' || (j ->> 'winners_count'));
    r := r || ('Visible: bajar winners_count (5 a 4) falla|La cantidad de ganadores solo puede subir (ahora es 5).|' ||
      pg_temp.err_servicio('public.admin_update_season(''' || v_s2 || '''::uuid, null, null, ''Una carta firmada y un póster'', null, 4)'));
    r := r || ('Visible: quitar el premio (texto vacío) falla|El premio ya configurado no se puede quitar.|' ||
      pg_temp.err_servicio('public.admin_update_season(''' || v_s2 || '''::uuid, null, null, null, null, 5)'));
    r := r || ('…y quitar los ganadores también|El premio ya configurado no se puede quitar.|' ||
      pg_temp.err_servicio('public.admin_update_season(''' || v_s2 || '''::uuid, null, null, ''Algo'', null, null)'));

    -- ===== 7. Cerrar y anunciar (la 1: con cartas y sin premio personalizado) =====
    -- La temporada 2 está abierta (sin fin): no se puede cerrar.
    r := r || ('Una temporada sin fecha de fin no se puede cerrar|Ponle fecha de fin primero|' ||
      pg_temp.err_servicio('public.admin_close_season(''' || v_s2 || '''::uuid)'));
    -- Las monedas ya suman a la temporada 2 y no a la 1.
    perform public.grant_coins(u[10], 40, 'daily_correct', null, null, 'tp-s2-a');
    perform public.grant_coins(u[11], 70, 'daily_correct', null, null, 'tp-s2-b');
    r := r || ('Pasada la fecha de fin, las monedas suman a la temporada siguiente y no a la anterior|40 · 200|' ||
      pg_temp.total(v_s2, u[10]) || ' · ' || pg_temp.total(v_s1, u[10]));
    r := r || ('La temporada terminada sin anunciar devuelve la advertencia amarilla|1|' ||
      (select count(*) from jsonb_array_elements(public.admin_season_warnings()) x where x ->> 'level' = 'yellow'));

    -- Sin cartas en el grupo legendaria: falla y no guarda nada.
    j := public.admin_close_season(v_s1);
    r := r || ('Cerrar guarda el puesto y la franja finales de los que cuentan (38 participantes)|38|' || (j ->> 'participants'));
    r := r || ('…el primero (k = 38) queda con puesto final 1 y franja final 5; el excluido sin puesto|1 · 5 · nulo|' ||
      (select final_rank from public.season_user_totals where season_id = v_s1 and user_id = u[38]) || ' · ' ||
      (select final_band from public.season_user_totals where season_id = v_s1 and user_id = u[38]) || ' · ' ||
      coalesce((select final_rank::text from public.season_user_totals where season_id = v_s1 and user_id = u[40]), 'nulo'));
    r := r || ('La temporada 1 queda cerrada|sí|' || case when (select closed_at from public.seasons where id = v_s1) is not null then 'sí' else 'no' end);
    r := r || ('Cerrar otra vez se rechaza|Esa temporada ya está cerrada.|' || pg_temp.err_servicio('public.admin_close_season(''' || v_s1 || '''::uuid)'));
    r := r || ('Anunciar antes de cerrar se rechaza (la 2 sigue abierta)|La temporada tiene que estar cerrada para anunciarla.|' ||
      pg_temp.err_servicio('public.admin_announce_season(''' || v_s2 || '''::uuid, ''x'', false)'));

    update public.cards set is_active = false where id in (l_libre);      -- el grupo legendaria queda sin cartas elegibles
    -- La legendaria del 1.º: solo la reserva el ciclo de la tienda EN CURSO.
    select id into i_shop from public.shop_items where kind = 'legendary' and ref_id = l_shop and title = 'Legendaria del ciclo de prueba';
    r := r || ('La legendaria del ciclo en curso nunca es premio|nulo|' || coalesce(public.draw_default_season_prize_card(u[1], 'legendaria', null)::text, 'nulo'));
    update public.shop_items set starts_at = public.game_now() + interval '30 days', ends_at = public.game_now() + interval '58 days' where id = i_shop;
    r := r || ('…la de un ciclo futuro sí puede salir|sí|' || case when public.draw_default_season_prize_card(u[1], 'legendaria', null) = l_shop then 'sí' else 'no' end);
    update public.shop_items set starts_at = public.game_now() - interval '28 days', ends_at = public.game_now() where id = i_shop;
    r := r || ('…la de un ciclo que termina justo ahora también|sí|' || case when public.draw_default_season_prize_card(u[1], 'legendaria', null) = l_shop then 'sí' else 'no' end);
    update public.shop_items set ends_at = public.game_now() + interval '20 days', active = false where id = i_shop;
    r := r || ('…y la de un artículo apagado, aunque su ventana esté corriendo|sí|' || case when public.draw_default_season_prize_card(u[1], 'legendaria', null) = l_shop then 'sí' else 'no' end);
    update public.cards set is_secret = true where id = l_shop;
    r := r || ('Una legendaria secreta puede seguir siendo el premio del 1.º (no cambia)|sí|' || case when public.draw_default_season_prize_card(u[1], 'legendaria', null) = l_shop then 'sí' else 'no' end);
    update public.cards set is_secret = false, is_medal_reward = true where id = l_shop;
    r := r || ('Una carta de medalla nunca es premio|nulo|' || coalesce(public.draw_default_season_prize_card(u[1], 'legendaria', null)::text, 'nulo'));
    update public.cards set is_medal_reward = false where id = l_shop;
    update public.shop_items set active = true, starts_at = timestamptz '2027-02-01', ends_at = timestamptz '2027-04-01' where id = i_shop;
    r := r || ('Si el grupo de la legendaria no tiene cartas elegibles (la otra es del ciclo en curso), anunciar falla con un mensaje claro|sí|' ||
      case when pg_temp.err_servicio('public.admin_announce_season(''' || v_s1 || '''::uuid, ''Anuncio'', true)') like 'No hay cartas elegibles para el premio por defecto del grupo «legendaria»%' then 'sí' else 'no' end);
    r := r || ('…y no guardó nada: sin ganadores, sin anunciar, sin cartas entregadas y el banner igual|0 · nulo · 0|' ||
      (select count(*) from public.season_winners) || ' · ' ||
      coalesce((select announced_at::text from public.seasons where id = v_s1), 'nulo') || ' · ' || (pg_temp.cartas() - v_cards_antes));
    update public.cards set is_active = true where id in (l_libre);

    j := public.admin_announce_season(v_s1, 'Gracias a todos por jugar.', true);
    r := r || ('Anunciar con cartas y sin premio personalizado: 10 ganadores, 10 con carta y ninguno con premio|10 · 10 · 0|' || pg_temp.resumen(v_s1));
    r := r || ('…el puesto 1 recibió la legendaria libre (no la del ciclo en curso)|sí|' ||
      case when (select prize_card_id from public.season_winners where season_id = v_s1 and rank = 1) = l_libre then 'sí' else 'no' end);
    r := r || ('…los puestos 2 a 5 recibieron cartas de épicas, variantes o secretas, sin repetir|4 · 4|' ||
      (select count(*) from public.season_winners where season_id = v_s1 and rank between 2 and 5 and prize_card_id in (e1, e2, e3, e4, e5)) || ' · ' ||
      (select count(distinct prize_card_id) from public.season_winners where season_id = v_s1 and rank between 2 and 5));
    r := r || ('…los puestos 6 a 10 recibieron raras, sin repetir (hay 6 y se necesitan 5)|5 · 5|' ||
      (select count(*) from public.season_winners where season_id = v_s1 and rank between 6 and 10 and prize_card_id in (r1, r2, r3, r4, r5, r6)) || ' · ' ||
      (select count(distinct prize_card_id) from public.season_winners where season_id = v_s1 and rank between 6 and 10));
    -- Cartas secretas (2.19): una carta marcada is_secret deja de ser «rara» para el premio y pasa a «alta».
    update public.cards set is_secret = true where id = r6;
    r := r || ('Una carta rara marcada is_secret no sale en el grupo «rara» del premio por defecto (150 sorteos)|0 · 5|' ||
      (select count(*) from (select public.draw_default_season_prize_card(u[1], 'rara', null) c from generate_series(1, 150)) t where c = r6) || ' · ' ||
      (select count(distinct public.draw_default_season_prize_card(u[1], 'rara', null)) from generate_series(1, 150)));
    r := r || ('…y sí puede salir en el grupo «alta» (junto a las épicas y la variante)|sí|' ||
      case when exists (select 1 from (select public.draw_default_season_prize_card(u[1], 'alta', null) c from generate_series(1, 400)) t where c = r6) then 'sí' else 'no' end);
    update public.cards set is_secret = false where id = r6;
    r := r || ('…y al desmarcarla vuelve a «rara» (6 cartas posibles)|6|' ||
      (select count(distinct public.draw_default_season_prize_card(u[1], 'rara', null)) from generate_series(1, 300)));
    r := r || ('Las cartas se entregaron a los ganadores (10 cartas nuevas) y a nadie más|10|' || (pg_temp.cartas() - v_cards_antes));
    r := r || ('Los ganadores no incluyen al excluido ni al baneado|0|' ||
      (select count(*) from public.season_winners where user_id in (u[40], u[39])));
    r := r || ('Se guardó el nombre de cada ganador en ese momento (copia)|JugadorTest_38|' ||
      (select display_name_snapshot from public.season_winners where season_id = v_s1 and rank = 1));
    r := r || ('Con «mostrar el banner del premio» el banner de la temporada pasó a la imagen especial|true|' ||
      (select show_alt::text from public.challenge_banners where slot = 'season'));
    r := r || ('Anunciar por segunda vez se rechaza y no entrega nada más|Esta temporada ya se anunció. · 10|' ||
      pg_temp.err_servicio('public.admin_announce_season(''' || v_s1 || '''::uuid, ''Otra vez'', false)') || ' · ' ||
      (pg_temp.cartas() - v_cards_antes));

    -- El anuncio se ve 7 días; la ventana de fin aparece una vez.
    j := pg_temp.progreso(u[38]);
    r := r || ('El ganador del puesto 1 ve el anuncio: es ganador, ve su carta y la lista de ganadores con nombres|true · TP' || ' · 10|' ||
      (j #>> '{previous,announcement,is_winner}') || ' · ' ||
      case when (j #>> '{previous,announcement,my_prize_card,name}') like 'TP %' then 'TP' else 'otra' end || ' · ' ||
      jsonb_array_length(j #> '{previous,announcement,winners}'));
    j := pg_temp.progreso(u[5]);
    r := r || ('Un jugador que no ganó ve el anuncio pero no es ganador ni tiene carta|false · nulo|' ||
      (j #>> '{previous,announcement,is_winner}') || ' · ' || coalesce(j #>> '{previous,announcement,my_prize_card,name}', 'nulo'));
    r := r || ('Sin premio configurado, anunciar no muestra ningún premio|false · nulo|' ||
      (select prize_visible::text from public.seasons where id = v_s1) || ' · ' || coalesce(j #>> '{previous,announcement,prize}', 'nulo'));
    r := r || ('…y lo que le tocó: ni lista, ni premio, ni carta|false · false · false|' || pg_temp.premios(u[5]));
    r := r || ('El puesto 1 de la temporada sin premio: en la lista y con carta, no con premio|true · false · true|' || pg_temp.premios(u[38]));
    r := r || ('La ventana de fin de temporada le toca a quien jugó y todavía no la vio|true|' || (j #>> '{previous,end_window}'));
    r := r || ('Quien no tuvo monedas esa temporada no ve la ventana|false|' || (pg_temp.progreso(u[41]) #>> '{previous,end_window}'));
    r := r || ('Trae el total y la franja finales del jugador (k = 5: 150 monedas, sin franja)|150 · nulo|' ||
      (j #>> '{previous,my_final,total}') || ' · ' || coalesce(j #>> '{previous,my_final,band}', 'nulo'));
    r := r || ('…y los datos de la temporada siguiente para la tercera pantalla (la 2, con su premio)|Temporada Dos (renombrada) · true|' ||
      (j #>> '{next,name}') || ' · ' || (j #>> '{next,prize_configured}'));
    update public.seasons set prize_visible = false where id = v_s2;       -- solo aquí dentro: un premio todavía oculto
    j2 := pg_temp.progreso(u[5]);
    r := r || ('…con el premio oculto, «Lo que viene» trae el cofre y las cartas, sin texto ni imagen|false · nulo · nulo · https://ejemplo.test/cofre.webp · true · 0|' ||
      (j2 #>> '{next,prize_configured}') || ' · ' || coalesce(j2 #>> '{next,prize_text}', 'nulo') || ' · ' || coalesce(j2 #>> '{next,prize_image_url}', 'nulo') || ' · ' ||
      (j2 #>> '{next,chest_image_url}') || ' · ' || (j2 #>> '{next,cards_prize}') || ' · ' || position('premio2.webp' in j2::text));
    update public.seasons set prize_visible = true where id = v_s2;
    perform pg_temp.err_sentencia(u[5], 'select public.mark_season_end_seen(''' || v_s1 || '''::uuid)');
    r := r || ('Tras mark_season_end_seen la ventana ya no aparece|false|' || (pg_temp.progreso(u[5]) #>> '{previous,end_window}'));
    r := r || ('Marcarla otra vez no falla ni duplica|sin error · 1|' ||
      pg_temp.err_sentencia(u[5], 'select public.mark_season_end_seen(''' || v_s1 || '''::uuid)') || ' · ' ||
      (select count(*) from public.season_end_seen where season_id = v_s1 and user_id = u[5]));
    j := pg_temp.como(u[38], 'public.get_my_past_seasons()');
    r := r || ('Las temporadas cerradas traen el total final y la franja final del jugador|1 · Temporada Uno · 480 · 5|' ||
      jsonb_array_length(j) || ' · ' || (j -> 0 ->> 'name') || ' · ' || (j -> 0 ->> 'total') || ' · ' || coalesce(j -> 0 ->> 'band', 'nulo'));
    perform pg_temp.fecha(date '2027-03-15');          -- 6 días después del anuncio (9 de marzo)
    r := r || ('A los 6 días del anuncio todavía se muestra|sí|' ||
      case when (pg_temp.progreso(u[38]) #> '{previous,announcement}') is not null then 'sí' else 'no' end);
    perform pg_temp.fecha(date '2027-03-18');          -- 9 días después
    r := r || ('Pasados 8 días (9 con el reloj) el anuncio ya no aparece, pero la temporada anterior sigue indicada|nulo · true|' ||
      coalesce(pg_temp.progreso(u[38]) #>> '{previous,announcement}', 'nulo') || ' · ' || (pg_temp.progreso(u[38]) #>> '{previous,announced}'));
    r := r || ('Anunciada la 1 ya no hay advertencia amarilla|0|' ||
      (select count(*) from jsonb_array_elements(public.admin_season_warnings()) x where x ->> 'level' = 'yellow'));

    -- La 2: cartas encendidas y premio personalizado para 5, con 12 jugadores (u[10] a u[21] ganan i×100).
    perform pg_temp.fecha(date '2027-03-18', 10);
    for v_i in 10..21 loop
      perform public.grant_coins(u[v_i], v_i * 100, 'daily_correct', null, null, 'tp-s2-' || v_i);
    end loop;
    perform public.admin_set_season_end(v_s2, public.game_now() + interval '2 days', 'Temporada Tres', null);
    select id into v_s3 from public.seasons where name = 'Temporada Tres';
    perform pg_temp.fecha(date '2027-03-21', 10);
    j := public.admin_close_season(v_s2);
    j := public.admin_preview_winners(v_s2);
    r := r || ('Cartas y premio para 5: la vista previa trae el mayor entre 10 y 5, con 5 premios y 10 cartas|10 · 5 · 10|' ||
      jsonb_array_length(j -> 'winners') || ' · ' ||
      (select count(*) from jsonb_array_elements(j -> 'winners') x where (x ->> 'custom_prize')::boolean) || ' · ' ||
      (select count(*) from jsonb_array_elements(j -> 'winners') x where x ->> 'group' is not null));
    v_cnt := pg_temp.cartas();
    j := public.admin_announce_season(v_s2, 'Ganaron los mejores.', false);
    r := r || ('…al anunciar se entregan cartas Y el premio sigue siendo manual (10 en la lista, 10 cartas, 5 premios)|10 · 10 · 5 · 10|' ||
      pg_temp.resumen(v_s2) || ' · ' || (pg_temp.cartas() - v_cnt));
    r := r || ('…anunciar otra vez no entrega nada más|Esta temporada ya se anunció. · 10|' ||
      pg_temp.err_servicio('public.admin_announce_season(''' || v_s2 || '''::uuid, ''Otra vez'', false)') || ' · ' || (pg_temp.cartas() - v_cnt));
    perform pg_temp.err_sentencia(u[1], 'select public.mark_season_prize_seen(''' || v_s2 || '''::uuid)');
    r := r || ('…el premio visible sale en el anuncio: quien ya lo reveló lo ve revelado y los demás en negro|Una carta firmada y un póster · true · false|' ||
      coalesce(pg_temp.progreso(u[1]) #>> '{previous,announcement,prize,text}', 'nulo') || ' · ' ||
      coalesce(pg_temp.progreso(u[1]) #>> '{previous,announcement,prize,seen}', 'nulo') || ' · ' ||
      coalesce(pg_temp.progreso(u[20]) #>> '{previous,announcement,prize,seen}', 'nulo'));
    r := r || ('…el puesto 2 ganó el premio y una carta|true · true · true|' || pg_temp.premios(u[20]));
    r := r || ('…el puesto 7 solo cartas, no el premio|true · false · true|' || pg_temp.premios(u[15]));
    r := r || ('Anunciada la temporada, el interruptor de cartas no se puede cambiar|Los ganadores ya se anunciaron: el interruptor de cartas no se puede cambiar.|' ||
      pg_temp.err_servicio('public.admin_set_season_options(''' || v_s2 || '''::uuid, false, null)'));
    r := r || ('Sin «mostrar el banner» el interruptor del banner no cambió otra vez|true|' || (select show_alt::text from public.challenge_banners where slot = 'season'));

    -- ===== 8. Permisos y privacidad =====
    r := r || ('Un jugador no lee seasons directo|permission denied for table seasons|' || pg_temp.err_sentencia(u[1], 'select * from public.seasons'));
    r := r || ('…ni season_user_totals|permission denied for table season_user_totals|' || pg_temp.err_sentencia(u[1], 'select * from public.season_user_totals'));
    r := r || ('…ni season_prize_seen|permission denied for table season_prize_seen|' || pg_temp.err_sentencia(u[1], 'select * from public.season_prize_seen'));
    r := r || ('…ni season_end_seen|permission denied for table season_end_seen|' || pg_temp.err_sentencia(u[1], 'select * from public.season_end_seen'));
    r := r || ('…ni escribe en ninguna|permission denied for table seasons|' || pg_temp.err_sentencia(u[1], 'update public.seasons set name = ''x'''));
    -- season_winners ya no se lee directo desde el navegador (ni siquiera de una temporada anunciada): ni `total` ni ninguna otra
    -- columna. Lo único que recibe el jugador es lo que entrega get_season_winners.
    r := r || ('Un jugador no lee season_winners directo, ni de las temporadas anunciadas|permission denied for table season_winners|' ||
      pg_temp.err_sentencia(u[1], 'select * from public.season_winners'));
    r := r || ('…ni la columna total (lo que no debe ver de nadie)|permission denied for table season_winners|' ||
      pg_temp.err_sentencia(u[1], 'select total from public.season_winners'));
    r := r || ('…ni ninguna otra columna (season_id, user_id, rank, display_name_snapshot, prize_card_id, won_custom_prize)|6 · 6|' ||
      (select count(*) from unnest(array['season_id', 'user_id', 'rank', 'display_name_snapshot', 'prize_card_id', 'won_custom_prize']) c
        where pg_temp.err_sentencia(u[1], 'select ' || c || ' from public.season_winners') = 'permission denied for table season_winners') || ' · ' ||
      (select count(*) from unnest(array['season_id', 'user_id', 'rank', 'display_name_snapshot', 'prize_card_id', 'won_custom_prize']) c
        where not has_column_privilege('authenticated', 'public.season_winners', c, 'select') and not has_column_privilege('anon', 'public.season_winners', c, 'select')));
    r := r || ('…ni contar filas (no hay ningún permiso de lectura en la tabla)|permission denied for table season_winners|' ||
      pg_temp.err_sentencia(u[1], 'select count(*) from public.season_winners'));
    r := r || ('authenticated y anon no tienen SELECT en season_winners ni en ninguna columna, y service_role sí lo tiene|false · false · true|' ||
      has_table_privilege('authenticated', 'public.season_winners', 'select') || ' · ' || has_table_privilege('anon', 'public.season_winners', 'select') || ' · ' ||
      has_table_privilege('service_role', 'public.season_winners', 'select'));
    -- Lo que sí recibe: la función get_season_winners.
    j := pg_temp.como(u[38], 'public.get_season_winners(''' || v_s1 || '''::uuid)');
    r := r || ('get_season_winners de una temporada anunciada: 10 ganadores y el jugador 38 es uno de ellos|true · 10 · true|' ||
      (j ->> 'announced') || ' · ' || jsonb_array_length(j -> 'winners') || ' · ' || (j ->> 'is_winner'));
    r := r || ('…cada ganador trae solo el puesto y el nombre guardado (nunca el total, el correo ni el identificador)|display_name,rank|' ||
      (select string_agg(k, ',' order by k) from jsonb_object_keys(j -> 'winners' -> 0) k));
    r := r || ('…y la respuesta no contiene ningún total, correo ni identificador de jugador|0 · 0|' ||
      (select count(*) from unnest(array['"total"', '"email"', '"user_id"']) k where j::text like '%' || k || '%') || ' · ' ||
      (select count(*) from generate_subscripts(u, 1) i where j::text like '%' || u[i]::text || '%'));
    r := r || ('…y los nombres son los guardados al anunciar, de 1 a 10|JugadorTest_38 · JugadorTest_29|' ||
      (j -> 'winners' -> 0 ->> 'display_name') || ' · ' || (j -> 'winners' -> 9 ->> 'display_name'));
    r := r || ('Un jugador que no ganó recibe la lista y «no soy ganador»|10 · false|' ||
      jsonb_array_length(pg_temp.como(u[5], 'public.get_season_winners(''' || v_s1 || '''::uuid)') -> 'winners') || ' · ' ||
      (pg_temp.como(u[5], 'public.get_season_winners(''' || v_s1 || '''::uuid)') ->> 'is_winner'));
    r := r || ('De una temporada sin anunciar no devuelve nada (ni nombres ni si es ganador)|false · 0 · false|' ||
      (pg_temp.como(u[38], 'public.get_season_winners(''' || v_s3 || '''::uuid)') ->> 'announced') || ' · ' ||
      jsonb_array_length(pg_temp.como(u[38], 'public.get_season_winners(''' || v_s3 || '''::uuid)') -> 'winners') || ' · ' ||
      (pg_temp.como(u[38], 'public.get_season_winners(''' || v_s3 || '''::uuid)') ->> 'is_winner'));
    r := r || ('De una temporada que no existe tampoco devuelve nada|false · 0|' ||
      (pg_temp.como(u[38], 'public.get_season_winners(gen_random_uuid())') ->> 'announced') || ' · ' ||
      jsonb_array_length(pg_temp.como(u[38], 'public.get_season_winners(gen_random_uuid())') -> 'winners'));
    r := r || ('get_season_winners: anon no la ejecuta, authenticated sí, PUBLIC no y es SECURITY DEFINER|false · true · 0 · true|' ||
      has_function_privilege('anon', 'public.get_season_winners(uuid)', 'execute') || ' · ' ||
      has_function_privilege('authenticated', 'public.get_season_winners(uuid)', 'execute') || ' · ' ||
      (select count(*) from pg_proc p cross join lateral aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
        where p.proname = 'get_season_winners' and a.grantee = 0 and a.privilege_type = 'EXECUTE') || ' · ' ||
      (select prosecdef from pg_proc where proname = 'get_season_winners' and pronamespace = 'public'::regnamespace));
    r := r || ('anon no lee nada de las temporadas|0|' ||
      (select count(*) from unnest(array['seasons', 'season_user_totals', 'season_winners', 'season_prize_seen', 'season_end_seen']) t
       where has_table_privilege('anon', 'public.' || t, 'select')));
    r := r || ('Un jugador no ejecuta admin_create_season|permission denied for function admin_create_season|' ||
      pg_temp.err(u[1], 'public.admin_create_season(''x'', null, null, null, null, null)'));
    r := r || ('…ni admin_announce_season|permission denied for function admin_announce_season|' ||
      pg_temp.err(u[1], 'public.admin_announce_season(''' || v_s1 || '''::uuid, ''x'', false)'));
    r := r || ('…ni admin_season_leaderboard|permission denied for function admin_season_leaderboard|' ||
      pg_temp.err(u[1], 'public.admin_season_leaderboard(''' || v_s1 || '''::uuid, 10)'));
    r := r || ('…ni draw_default_season_prize_card|permission denied for function draw_default_season_prize_card|' ||
      pg_temp.err(u[1], 'public.draw_default_season_prize_card(''' || u[1] || '''::uuid, ''rara'', null)'));
    r := r || ('…ni admin_set_season_options|permission denied for function admin_set_season_options|' ||
      pg_temp.err(u[1], 'public.admin_set_season_options(''' || v_s3 || '''::uuid, false, null)'));
    r := r || ('…ni season_ranking|permission denied for function season_ranking|' || pg_temp.err(u[1], 'public.season_ranking(''' || v_s1 || '''::uuid)'));
    r := r || ('…ni grant_coins|permission denied for function grant_coins|' ||
      pg_temp.err(u[1], 'public.grant_coins(''' || u[1] || '''::uuid, 5, ''daily_correct'', null, null, null)'));
    perform set_config('request.jwt.claim.sub', '', true);
    perform set_config('request.jwt.claims', '', true);
    r := r || ('Sin sesión, get_my_season_progress pide iniciar sesión|Necesitas iniciar sesión.|' || pg_temp.err_servicio('public.get_my_season_progress()'));
    r := r || ('Sin sesión, get_season_winners pide iniciar sesión|Necesitas iniciar sesión.|' || pg_temp.err_servicio('public.get_season_winners(''' || v_s1 || '''::uuid)'));
    r := r || ('anon no ejecuta ninguna de las 20 funciones de temporadas|0|' || (select count(*) from unnest(array[
      'public.season_is_announced(uuid)', 'public.season_band_list()', 'public.season_band(integer, integer)', 'public.season_ranking(uuid)',
      'public.draw_default_season_prize_card(uuid, text, uuid[])', 'public.get_my_season_progress()', 'public.mark_season_prize_seen(uuid)',
      'public.mark_season_end_seen(uuid)', 'public.get_my_past_seasons()',
      'public.admin_create_season(text, text, timestamptz, timestamptz, text, text)', 'public.admin_update_season(uuid, text, text, text, text, integer)',
      'public.admin_set_season_end(uuid, timestamptz, text, text)', 'public.admin_season_leaderboard(uuid, integer)',
      'public.admin_set_season_exclusion(uuid, uuid, boolean, text)', 'public.admin_close_season(uuid)', 'public.admin_preview_winners(uuid)',
      'public.admin_announce_season(uuid, text, boolean)', 'public.admin_season_warnings()', 'public.admin_rebuild_season_totals(uuid)',
      'public.admin_set_season_options(uuid, boolean, boolean)']) f
      where has_function_privilege('anon', f, 'execute')));
    r := r || ('authenticated ejecuta solo las cinco del jugador (y la auxiliar de la política)|5|' || (select count(*) from unnest(array[
      'public.season_is_announced(uuid)', 'public.season_band_list()', 'public.season_band(integer, integer)', 'public.season_ranking(uuid)',
      'public.draw_default_season_prize_card(uuid, text, uuid[])', 'public.get_my_season_progress()', 'public.mark_season_prize_seen(uuid)',
      'public.mark_season_end_seen(uuid)', 'public.get_my_past_seasons()',
      'public.admin_create_season(text, text, timestamptz, timestamptz, text, text)', 'public.admin_update_season(uuid, text, text, text, text, integer)',
      'public.admin_set_season_end(uuid, timestamptz, text, text)', 'public.admin_season_leaderboard(uuid, integer)',
      'public.admin_set_season_exclusion(uuid, uuid, boolean, text)', 'public.admin_close_season(uuid)', 'public.admin_preview_winners(uuid)',
      'public.admin_announce_season(uuid, text, boolean)', 'public.admin_season_warnings()', 'public.admin_rebuild_season_totals(uuid)',
      'public.admin_set_season_options(uuid, boolean, boolean)']) f
      where has_function_privilege('authenticated', f, 'execute')));
    r := r || ('PUBLIC no tiene EXECUTE en ninguna, y todas son SECURITY DEFINER|0 · 20|' ||
      (select count(*) from pg_proc p cross join lateral aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
       where p.pronamespace = 'public'::regnamespace
         and p.proname in ('season_is_announced', 'season_band_list', 'season_band', 'season_ranking', 'draw_default_season_prize_card',
                           'get_my_season_progress', 'mark_season_prize_seen', 'mark_season_end_seen', 'get_my_past_seasons', 'admin_create_season',
                           'admin_update_season', 'admin_set_season_end', 'admin_season_leaderboard', 'admin_set_season_exclusion', 'admin_close_season',
                           'admin_preview_winners', 'admin_announce_season', 'admin_season_warnings', 'admin_rebuild_season_totals',
                           'admin_set_season_options')
         and a.grantee = 0 and a.privilege_type = 'EXECUTE') || ' · ' ||
      (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and prosecdef
         and proname in ('season_is_announced', 'season_band_list', 'season_band', 'season_ranking', 'draw_default_season_prize_card',
                         'get_my_season_progress', 'mark_season_prize_seen', 'mark_season_end_seen', 'get_my_past_seasons', 'admin_create_season',
                         'admin_update_season', 'admin_set_season_end', 'admin_season_leaderboard', 'admin_set_season_exclusion', 'admin_close_season',
                         'admin_preview_winners', 'admin_announce_season', 'admin_season_warnings', 'admin_rebuild_season_totals',
                         'admin_set_season_options')));

    -- Privacidad de lo que recibe un jugador: nada de posiciones, nombres ni totales de otros.
    perform pg_temp.fecha(date '2027-03-22');
    perform public.grant_coins(u[20], 33, 'daily_correct', null, null, 'tp-priv-1');   -- la 3 es la actual (3 jugadores ahí)
    perform public.grant_coins(u[21], 44, 'daily_correct', null, null, 'tp-priv-2');
    j := pg_temp.progreso(u[20]);
    v_text := (j #- '{previous,announcement}')::text;
    r := r || ('La respuesta para un jugador (sin contar el anuncio de ganadores) no trae las llaves «position», «rank», «email» ni «user_id»|0|' ||
      (select count(*) from unnest(array['"position"', '"rank"', '"email"', '"user_id"']) k where v_text like '%' || k || '%'));
    v_text := j::text;
    r := r || ('…y no contiene a ningún otro jugador: ni sus identificadores ni sus nombres (salvo los ganadores anunciados)|0 · 0|' ||
      (select count(*) from generate_subscripts(u, 1) i where i <> 20 and v_text like '%' || u[i]::text || '%') || ' · ' ||
      (select count(*) from generate_subscripts(u, 1) i
       where i <> 20 and v_text like '%JugadorTest\_' || i || '"%'
         and not exists (select 1 from public.season_winners w where w.user_id = u[i] and w.display_name_snapshot = 'JugadorTest_' || i)));
    r := r || ('…y las llaves de «me» son solo las del propio jugador (en modo ritmo, sin máximo de toda la temporada)|band,below_pace,max_to_date,total|' ||
      (select string_agg(k, ',' order by k) from jsonb_object_keys(j -> 'me') k));
    r := r || ('…y la franja solo trae el corte, el motivo y lo que le falta (nunca totales ajenos)|coins_to_next_band,next_band,reason,threshold|' ||
      (select string_agg(k, ',' order by k) from jsonb_object_keys(j #> '{me,band}') k));
    j := pg_temp.progreso(u[5]);
    v_text := j::text;
    r := r || ('Con anuncio: los únicos nombres de otros que salen son los de los ganadores anunciados|0|' ||
      (select count(*) from generate_subscripts(u, 1) i
       where i <> 5 and v_text like '%JugadorTest\_' || i || '"%'
         and not exists (select 1 from public.season_winners w where w.user_id = u[i] and w.display_name_snapshot = 'JugadorTest_' || i)));

    -- ===== 9. Recalcular y limpieza =====
    update public.season_user_totals set total = 9999 where season_id = v_s3 and user_id = u[20];
    j := public.admin_rebuild_season_totals(v_s3);
    r := r || ('Recalcular corrige un total dañado desde el libro de monedas (33), incluidos los movimientos hechos justo en game_now() (el límite de una temporada abierta es inclusivo), y cuenta 2 participantes|33 · 2|' ||
      pg_temp.total(v_s3, u[20]) || ' · ' || (j ->> 'participants'));
    perform public.admin_set_season_exclusion(v_s3, u[21], true, 'x');
    perform public.admin_rebuild_season_totals(v_s3);
    r := r || ('Recalcular conserva las exclusiones|true|' || (select excluded::text from public.season_user_totals where season_id = v_s3 and user_id = u[21]));
    r := r || ('Una temporada cerrada no se recalcula|Esa temporada ya está cerrada: sus totales no se recalculan.|' ||
      pg_temp.err_servicio('public.admin_rebuild_season_totals(''' || v_s1 || '''::uuid)'));
    r := r || ('Recalcular la temporada 1 está en el pasado y cerrada: los totales finales quedaron intactos (480 del puesto 1)|480|' || pg_temp.total(v_s1, u[38]));

    -- ===== 10. Las demás combinaciones =====
    -- La 3: cartas encendidas y premio visible para 12, con 14 jugadores.
    perform public.admin_update_season(v_s3, null, null, 'Premio para doce', null, 12);
    perform public.admin_set_season_options(v_s3, null, true);
    v_s4 := pg_temp.temporada_cerrada(v_s3, u, 14, date '2027-03-24', 'Temporada Cuatro');
    v_cnt := pg_temp.cartas();
    perform public.admin_announce_season(v_s3, null, false);
    r := r || ('Cartas y premio para 12: lista de 12, cartas solo del 1.º al 10.º y premio a los 12|12 · 10 · 12 · 10|' ||
      pg_temp.resumen(v_s3) || ' · ' || (pg_temp.cartas() - v_cnt));
    r := r || ('…el puesto 11 gana el premio sin carta|true · true · false|' || pg_temp.premios(u[4]));

    -- La 4: cartas apagadas y sin premio. El interruptor todavía se puede cambiar con la temporada cerrada.
    v_s5 := pg_temp.temporada_cerrada(v_s4, u, 12, date '2027-03-26', 'Temporada Cinco');
    perform public.admin_set_season_options(v_s4, false, null);
    j := public.admin_preview_winners(v_s4);
    r := r || ('Cartas apagadas y sin premio: la vista previa trae 10 sin grupo de carta|10 · 0 · false|' ||
      jsonb_array_length(j -> 'winners') || ' · ' || (select count(*) from jsonb_array_elements(j -> 'winners') x where x ->> 'group' is not null) ||
      ' · ' || (j ->> 'grant_cards'));
    v_cnt := pg_temp.cartas();
    perform public.admin_announce_season(v_s4, null, false);
    r := r || ('…salen los 10 primeros como reconocimiento y no se entrega ninguna carta|10 · 0 · 0 · 0|' ||
      pg_temp.resumen(v_s4) || ' · ' || (pg_temp.cartas() - v_cnt));
    r := r || ('…el puesto 1 está en la lista sin premio ni carta|true · false · false|' || pg_temp.premios(u[12]));

    -- La 5: cartas apagadas y premio OCULTO para 3. Al anunciar se vuelve visible.
    perform public.admin_update_season(v_s5, null, null, 'Premio secreto', 'https://ejemplo.test/secreto.webp', 3);
    perform public.admin_set_season_options(v_s5, false, null);
    v_s6 := pg_temp.temporada_cerrada(v_s5, u, 5, date '2027-03-28', 'Temporada Seis');
    j := pg_temp.progreso(u[5]);
    r := r || ('Cerrada y sin anunciar, el premio oculto todavía no viaja|false · 0 · 0|' ||
      (select prize_visible::text from public.seasons where id = v_s5) || ' · ' || position('Premio secreto' in j::text) || ' · ' || position('secreto.webp' in j::text));
    v_cnt := pg_temp.cartas();
    j := public.admin_announce_season(v_s5, null, false);
    r := r || ('Cartas apagadas y premio para 3: lista de 3, sin cartas, con premio manual|3 · 0 · 3 · 0|' ||
      pg_temp.resumen(v_s5) || ' · ' || (pg_temp.cartas() - v_cnt));
    r := r || ('Anunciar con el premio oculto lo vuelve visible, sin subir la versión|true · true · 1|' || (j ->> 'prize_revealed') || ' · ' ||
      (select prize_visible::text || ' · ' || prize_version::text from public.seasons where id = v_s5));
    j := pg_temp.progreso(u[5]);
    r := r || ('…y sale en el anuncio en negro, con punto rojo (sin ver)|Premio secreto · https://ejemplo.test/secreto.webp · 3 · false|' ||
      coalesce(j #>> '{previous,announcement,prize,text}', 'nulo') || ' · ' || coalesce(j #>> '{previous,announcement,prize,image_url}', 'nulo') || ' · ' ||
      coalesce(j #>> '{previous,announcement,prize,winners_count}', 'nulo') || ' · ' || coalesce(j #>> '{previous,announcement,prize,seen}', 'nulo'));
    r := r || ('…el ganador ve que ganó el premio|true · true · false|' || pg_temp.premios(u[5]));
    r := r || ('…al revelarlo queda como visto|sin error · true|' ||
      pg_temp.err_sentencia(u[5], 'select public.mark_season_prize_seen(''' || v_s5 || '''::uuid)') || ' · ' ||
      (pg_temp.progreso(u[5]) #>> '{previous,announcement,prize,seen}'));
    r := r || ('…y ya visible no se puede ocultar|El premio ya se mostró a los jugadores: no se puede ocultar.|' ||
      pg_temp.err_servicio('public.admin_set_season_options(''' || v_s5 || '''::uuid, null, false)'));

    -- La 6: cartas encendidas y un premio oculto que se quita antes de anunciar.
    perform public.admin_update_season(v_s6, null, null, 'Premio que se quita', 'https://ejemplo.test/quitado.webp', 2);
    v_s7 := pg_temp.temporada_cerrada(v_s6, u, 5, date '2027-03-30', 'Temporada Siete');
    update public.cards set is_active = false where id = l_libre;
    r := r || ('Un anuncio que falla (sin legendaria elegible) no muestra el premio oculto|sí · false|' ||
      case when pg_temp.err_servicio('public.admin_announce_season(''' || v_s6 || '''::uuid, null, false)') like 'No hay cartas elegibles%' then 'sí' else 'no' end ||
      ' · ' || (select prize_visible::text from public.seasons where id = v_s6));
    update public.cards set is_active = true where id = l_libre;
    perform public.admin_update_season(v_s6, null, null, null, null, null);
    j := public.admin_announce_season(v_s6, null, false);
    r := r || ('Con el premio quitado antes, anunciar no muestra nada|false · false · nulo · 0|' || (j ->> 'prize_revealed') || ' · ' ||
      (select prize_visible::text || ' · ' || coalesce(prize_set_at::text, 'nulo') from public.seasons where id = v_s6) || ' · ' ||
      position('Premio que se quita' in pg_temp.progreso(u[5])::text));
    r := r || ('…y nadie figura como ganador de un premio|5 · 5 · 0|' || pg_temp.resumen(v_s6));

    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;
      end if;
  end;

  -- No quedó nada.
  r := r || ('Sin datos: cuentas de prueba que quedaron|0|' || (select count(*) from auth.users where email like 'juandapo+temp-%@gmail.com'));
  r := r || ('Sin datos: cartas de prueba que quedaron|0|' || (select count(*) from public.cards where slug like 'tp-' || v_tag || '%'));
  -- Las temporadas reales que ya hubiera en el proyecto (creadas desde el admin) no cuentan: se compara con las de antes.
  r := r || ('Sin datos: las temporadas son las mismas de antes y no quedan totales de prueba|0 · 0|' ||
    ((select count(*) from public.seasons) - v_temporadas_antes) || ' · ' ||
    (select count(*) from public.season_user_totals where user_id in (select id from auth.users where email like 'juandapo+temp-%@gmail.com')));
  r := r || ('El reloj de pruebas quedó como estaba|' || v_clock_antes || '|' || (select allow_test_clock::text || '/' || test_clock_offset_minutes::text from public.game_settings where id = true));
  r := r || ('Las cartas activas siguen siendo las mismas|' || v_activas_antes || '|' || (select count(*) from public.cards where is_active));
  r := r || ('Los ajustes de temporada quedaron como estaban (franjas por defecto)|[1, 5, 10, 25, 50]|' || (select season_band_thresholds::text from public.game_settings where id = true));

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

select * from pg_temp.prueba_temporadas();
