-- ============================================================================
-- PRUEBA: racha, escudo y carta de la semana (2.7, migración 20261019000000_weekly_streak).
-- Para el SQL Editor de PRUEBAS. NO DEJA DATOS: todo corre dentro de un bloque que siempre se
-- deshace (rollback interno provocado a propósito). Crea trece cuentas de mentira (A a L y N) y
-- siete cartas de mentira dentro de ese bloque, mueve el reloj de pruebas solo dentro del
-- bloque y simula a los jugadores con el rol `authenticated` y un `auth.uid()` fijo. Dentro del
-- bloque se apagan las demás cartas y expansiones y se vacían las tablas de la semana, así que da
-- igual lo que tengas cargado en Pruebas: todo vuelve a como estaba.
--
--   1. La semana empieza en jueves (un jueves, un miércoles y un domingo) y la tabla lo exige.
--   2. La carta de la semana la elige el sistema entre las comunes y raras visibles: nunca una
--      épica o legendaria, una variante, una carta oculta ni una de una expansión oculta.
--   3. Completar los 7 días entrega la carta y el bono sin pulsar nada; faltar uno lo impide;
--      completar el día 7 otra vez no entrega de nuevo (una fila en weekly_claims, una en el libro).
--   4. El escudo se usa SOLO: al abrir la semana o al completar el reto de hoy cubre los días
--      perdidos (del más viejo al más nuevo, mientras haya escudos); si con eso se completa la
--      semana, la entrega ocurre sola y una sola vez.
--   5. El escudo no se gasta en hoy, en el futuro ni sin días perdidos; se gasta aunque el jugador no
--      haya completado nunca un reto; sí cubre el último día de la semana pasada si el jugador lo tenía
--      cuando esa semana cerró. use_shield ya no existe. Los casos de semanas cerradas están en
--      prueba_escudos_cierre.sql.
--   6. Con el bono en 0 se entrega solo la carta.
--   7. El admin: cambiar la carta de una semana ya entregada falla; no se cambia una semana
--      pasada; no admite variantes, ocultas ni inexistentes; «Elegir al azar»; el resumen.
--   8. Sin ninguna carta elegible: no se entrega nada ni se registra, el resumen lo marca y se
--      reintenta solo cuando vuelve a haber carta.
--   9. Un fallo de la entrega (se rompe grant_coins a propósito) NUNCA bloquea el reto diario, no
--      deja nada a medias (ni carta sin monedas) y se reintenta solo.
--  10. La animación de revelar se marca vista una sola vez; get_my_week (días, racha, mejor racha,
--      escudos, cuenta regresiva); lo que cada jugador puede leer y escribir; permisos.
-- ============================================================================

create or replace function pg_temp.como(p_uid uuid, p_sql text)
returns jsonb
language plpgsql
as $$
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
$$;

create or replace function pg_temp.err(p_uid uuid, p_sql text)
returns text
language sql
as $$
  select coalesce(pg_temp.como(p_uid, p_sql) ->> '__error', 'sin error');
$$;

-- Ejecuta una sentencia (insert, update...) como el jugador y devuelve el mensaje de error, o «sin error».
create or replace function pg_temp.err_sentencia(p_uid uuid, p_sql text)
returns text
language plpgsql
as $$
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
$$;

create or replace function pg_temp.nv(p_uid uuid, p_sql text)
returns text
language sql
as $$
  select pg_temp.como(p_uid, p_sql) #>> '{}';
$$;

-- Pone el reloj de pruebas a las 12:00 (hora de Colombia) del día dado.
create or replace function pg_temp.reloj(p_dia date)
returns void
language plpgsql
as $$
begin
  update public.game_settings set allow_test_clock = true, test_clock_offset_minutes = 0;
  update public.game_settings
  set test_clock_offset_minutes =
    (extract(epoch from (((p_dia + time '12:00')::timestamp at time zone 'America/Bogota') - now())) / 60)::integer;
end;
$$;

-- Completa el reto diario de un día para un jugador, como lo hace answer_daily_question: el
-- intento nace sin completed_at y luego se actualiza.
create or replace function pg_temp.completar(p_uid uuid, p_dia date)
returns void
language plpgsql
as $$
begin
  insert into public.daily_rounds (day, question_count) values (p_dia, 3) on conflict (day) do nothing;
  insert into public.daily_attempts (user_id, day) values (p_uid, p_dia) on conflict (user_id, day) do nothing;
  update public.daily_attempts set completed_at = public.game_now()
  where user_id = p_uid and day = p_dia and completed_at is null;
end;
$$;

-- Completa varios días seguidos: del día p_desde al p_hasta (ambos incluidos).
create or replace function pg_temp.completar_rango(p_uid uuid, p_desde date, p_hasta date)
returns void
language plpgsql
as $$
declare
  d date;
begin
  for d in select generate_series(p_desde, p_hasta, interval '1 day')::date loop
    perform pg_temp.completar(p_uid, d);
  end loop;
end;
$$;

create or replace function pg_temp.estados(p_semana jsonb)
returns text
language sql
as $$
  select string_agg(e ->> 'status', ',' order by ord)
  from jsonb_array_elements(p_semana -> 'days') with ordinality as t(e, ord);
$$;

-- Llama a admin_set_weekly_card (como el admin: service_role, sin sesión de jugador) y devuelve el
-- mensaje de error, o «sin error».
create or replace function pg_temp.admin_err(p_semana date, p_carta uuid)
returns text
language plpgsql
as $$
begin
  perform public.admin_set_weekly_card(p_semana, p_carta);
  return 'sin error';
exception when others then
  return sqlerrm;
end;
$$;

create or replace function pg_temp.prueba_racha_semana()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $$
declare
  v_a uuid := gen_random_uuid();
  v_b uuid := gen_random_uuid();
  v_c uuid := gen_random_uuid();
  v_d uuid := gen_random_uuid();
  v_e uuid := gen_random_uuid();
  v_f uuid := gen_random_uuid();
  v_g uuid := gen_random_uuid();
  v_h uuid := gen_random_uuid();
  v_i uuid := gen_random_uuid();
  v_j uuid := gen_random_uuid();
  v_k uuid := gen_random_uuid();
  v_l uuid := gen_random_uuid();
  v_n uuid := gen_random_uuid();
  v_set uuid;
  v_set_off uuid;
  v_s text := substr(md5(random()::text), 1, 6);
  v_comun uuid := gen_random_uuid();
  v_rara uuid := gen_random_uuid();
  v_epica uuid := gen_random_uuid();
  v_leg uuid := gen_random_uuid();
  v_var uuid := gen_random_uuid();
  v_oculta uuid := gen_random_uuid();
  v_en_set_off uuid := gen_random_uuid();
  v_thu date;
  v_week_card uuid;
  v_cnt integer;
  v_cnt2 integer;
  v_j1 jsonb;
  v_j2 jsonb;
  v_txt text;
  v_def text;
  v_ov jsonb;
  v_clock_antes text;
  v_activas_antes integer;
  r text[] := '{}';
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

  begin
    -- ===== Datos conocidos (todo se deshace al final) =====
    insert into auth.users (id, email, raw_user_meta_data)
    select u, 'semana-' || k || '-' || u || '@prueba.local', json_build_object('full_name', 'Prueba ' || upper(k))::jsonb
    from (values (v_a, 'a'), (v_b, 'b'), (v_c, 'c'), (v_d, 'd'), (v_e, 'e'),
                 (v_f, 'f'), (v_g, 'g'), (v_h, 'h'), (v_i, 'i'), (v_j, 'j'),
                 (v_k, 'k'), (v_l, 'l'), (v_n, 'n')) x(u, k);

    update public.card_sets set is_active = false where id <> v_set;
    update public.card_sets set is_active = true where id = v_set;
    insert into public.card_sets (id, name, slug, is_active)
    values (gen_random_uuid(), 'Expansión oculta ' || v_s, 'semana-oculta-' || v_s, false)
    returning id into v_set_off;
    update public.cards set is_active = false;
    insert into public.cards (id, set_id, slug, name, rarity, power, sort_order, is_active) values
      (v_comun, v_set, 'sem-' || v_s || '-comun', 'SEM ' || v_s || ' Común', 'comun', 1, 99200, true),
      (v_rara, v_set, 'sem-' || v_s || '-rara', 'SEM ' || v_s || ' Rara', 'rara', 1, 99201, true),
      (v_epica, v_set, 'sem-' || v_s || '-epica', 'SEM ' || v_s || ' Épica', 'epica', 1, 99202, true),
      (v_leg, v_set, 'sem-' || v_s || '-leg', 'SEM ' || v_s || ' Legendaria', 'legendaria', 1, 99203, true),
      (v_oculta, v_set, 'sem-' || v_s || '-oculta', 'SEM ' || v_s || ' Oculta', 'comun', 1, 99205, false),
      (v_en_set_off, v_set_off, 'sem-' || v_s || '-setoff', 'SEM ' || v_s || ' En expansión oculta', 'comun', 1, 99206, true);
    insert into public.cards (id, set_id, slug, name, rarity, power, sort_order, is_active, variant_of)
    values (v_var, v_set, 'sem-' || v_s || '-variante', 'SEM ' || v_s || ' Variante', 'comun', 1, 99204, true, v_comun);

    delete from public.weekly_claims;
    delete from public.weekly_cards;
    delete from public.shield_uses;
    update public.game_settings set weekly_streak_bonus_credits = 150;

    -- Un jueves de dos semanas hacia adelante: W0 = v_thu, W1 = +7, W2 = +14, W3 = +21, W4 = +28.
    v_thu := public.game_week_start((now() at time zone 'America/Bogota')::date) + 14;

    -- ===== 1. La semana empieza en jueves =====
    r := r || ('El día de prueba es un jueves|4|' || extract(dow from v_thu)::integer);
    r := r || ('game_week_start de un jueves es ese jueves|' || v_thu || '|' || public.game_week_start(v_thu));
    r := r || ('game_week_start de un miércoles (el último día) es el jueves anterior|' || v_thu || '|' || public.game_week_start(v_thu + 6));
    r := r || ('game_week_start de un domingo es el jueves anterior|' || v_thu || '|' || public.game_week_start(v_thu + 3));
    r := r || ('game_week_start del miércoles anterior es el jueves de la semana pasada|' || (v_thu - 7) || '|' || public.game_week_start(v_thu - 1));
    begin
      insert into public.weekly_cards (week_start, card_id, chosen_by) values (v_thu + 1, v_comun, 'admin');
      v_txt := 'aceptó un viernes';
    exception when check_violation then
      v_txt := 'rechazado';
    end;
    r := r || ('La tabla rechaza una semana que no empieza en jueves|rechazado|' || v_txt);
    begin
      perform public.ensure_weekly_card(v_thu + 2);
      v_txt := 'sin error';
    exception when others then
      v_txt := sqlerrm;
    end;
    r := r || ('ensure_weekly_card con un sábado da error|La semana tiene que empezar un jueves.|' || v_txt);

    -- ===== 2. La carta al azar: solo comunes y raras visibles =====
    select count(*) into v_cnt
    from generate_series(0, 59) i,
         lateral public.ensure_weekly_card(v_thu + 700 + 7 * i) w;
    select count(*) into v_cnt2
    from public.weekly_cards w
    where w.week_start >= v_thu + 700
      and (w.card_id not in (v_comun, v_rara) or w.chosen_by <> 'auto');
    r := r || ('60 semanas al azar: se crearon 60 filas|60|' || (select count(*) from public.weekly_cards where week_start >= v_thu + 700));
    r := r || ('…y ninguna es épica, legendaria, variante, oculta ni de una expansión oculta (todas comunes o raras visibles, chosen_by auto)|0|' || v_cnt2);
    select count(distinct card_id) into v_cnt from public.weekly_cards where week_start >= v_thu + 700;
    r := r || ('…y salen las dos cartas elegibles (el azar reparte)|2|' || v_cnt);
    select card_id into v_week_card from public.weekly_cards where week_start = v_thu + 700;
    r := r || ('ensure_weekly_card repetida devuelve la misma carta|sí|' || case when (public.ensure_weekly_card(v_thu + 700)).card_id = v_week_card then 'sí' else 'no' end);
    delete from public.weekly_cards where week_start >= v_thu + 700;

    -- ===== 3. Completar los 7 días entrega la carta y el bono sin pulsar nada (semana W0) =====
    perform pg_temp.reloj(v_thu + 6);   -- miércoles, último día de W0
    r := r || ('Reloj de pruebas: hoy es el miércoles de W0|' || (v_thu + 6) || '|' || public.game_day());

    perform pg_temp.completar_rango(v_a, v_thu, v_thu + 5);
    r := r || ('A completa 6 de 7 días: no hay entrega (weekly_claims)|0|' || (select count(*) from public.weekly_claims where user_id = v_a));
    r := r || ('…ni monedas|0|' || (select count(*) from public.coin_ledger where user_id = v_a and reason = 'weekly_streak_bonus'));
    r := r || ('…ni carta|0|' || (select count(*) from public.user_cards where user_id = v_a));
    r := r || ('Se completaron 6 días y la semana aún no tiene carta guardada (nadie la ha visto)|0|' || (select count(*) from public.weekly_cards where week_start = v_thu));

    -- B se queda en 6 de 7 (hoy sin completar), con su intento de hoy empezado pero sin terminar.
    perform pg_temp.completar_rango(v_b, v_thu, v_thu + 5);
    insert into public.daily_rounds (day, question_count) values (v_thu + 6, 3) on conflict (day) do nothing;
    insert into public.daily_attempts (user_id, day) values (v_b, v_thu + 6);

    perform pg_temp.completar(v_a, v_thu + 6);   -- el día 7: la entrega ocurre sola
    select card_id into v_week_card from public.weekly_cards where week_start = v_thu;
    r := r || ('A completa el día 7: una fila en weekly_claims, sin pulsar nada|1|' || (select count(*) from public.weekly_claims where user_id = v_a and week_start = v_thu));
    r := r || ('…con el bono de 150 monedas guardado|150|' || (select credits_granted from public.weekly_claims where user_id = v_a and week_start = v_thu));
    r := r || ('…una sola fila en coin_ledger con el motivo weekly_streak_bonus|1|' || (select count(*) from public.coin_ledger where user_id = v_a and reason = 'weekly_streak_bonus'));
    r := r || ('…de 150 y con la clave de la semana|150 · week:' || v_thu || '|' || (select amount || ' · ' || idem_key from public.coin_ledger where user_id = v_a and reason = 'weekly_streak_bonus'));
    r := r || ('…y el saldo de A sube 150|150|' || coalesce((select balance from public.user_wallets where user_id = v_a), 0));
    r := r || ('La carta de la semana es una común o rara visible|sí|' || case when v_week_card in (v_comun, v_rara) then 'sí' else 'no' end);
    r := r || ('…y A la tiene en su colección (1 copia)|1|' || coalesce((select quantity from public.user_cards where user_id = v_a and card_id = v_week_card), 0));
    r := r || ('…marcada como nueva y sin revelar todavía|sí · sí|' ||
      case when (select card_is_new from public.weekly_claims where user_id = v_a) then 'sí' else 'no' end || ' · ' ||
      case when (select revealed_at from public.weekly_claims where user_id = v_a) is null then 'sí' else 'no' end);

    -- Completar otra vez, o reintentar la entrega, no entrega de nuevo.
    perform pg_temp.completar(v_a, v_thu + 6);
    update public.daily_attempts set correct_count = correct_count where user_id = v_a and day = v_thu + 6;
    perform public.settle_week_if_complete(v_a, v_thu);
    perform public.settle_week_if_complete(v_a, v_thu);
    perform pg_temp.como(v_a, 'public.get_my_week()');
    r := r || ('Completar el día 7 otra vez y reintentar 3 veces: sigue 1 fila en weekly_claims|1|' || (select count(*) from public.weekly_claims where user_id = v_a));
    r := r || ('…una sola fila en coin_ledger|1|' || (select count(*) from public.coin_ledger where user_id = v_a and reason = 'weekly_streak_bonus'));
    r := r || ('…y una sola copia de la carta|1|' || (select quantity from public.user_cards where user_id = v_a and card_id = v_week_card));
    r := r || ('settle_week_if_complete ya entregada responde «already»|already|' || public.settle_week_if_complete(v_a, v_thu));

    r := r || ('B (6 de 7, hoy sin terminar): no hay entrega|0|' || (select count(*) from public.weekly_claims where user_id = v_b));
    r := r || ('settle_week_if_complete de B responde «incomplete»|incomplete|' || public.settle_week_if_complete(v_b, v_thu));
    v_j1 := pg_temp.como(v_b, 'public.get_my_week()');
    r := r || ('get_my_week de B: no dice que su premio esté en camino|false|' || (v_j1 ->> 'delivery_pending'));
    r := r || ('get_my_week de B: sus días son 6 completados y hoy pendiente|completed,completed,completed,completed,completed,completed,today|' || pg_temp.estados(v_j1));

    -- ===== 4. Revelar la entrega =====
    v_j1 := pg_temp.como(v_a, 'public.get_my_week()');
    r := r || ('A ve 1 entrega pendiente de revelar|1|' || jsonb_array_length(v_j1 -> 'pending_reveals'));
    r := r || ('…con la carta, el bono y que era nueva|' || v_week_card || ' · 150 · true|' ||
      (v_j1 -> 'pending_reveals' -> 0 -> 'card' ->> 'card_id') || ' · ' || (v_j1 -> 'pending_reveals' -> 0 ->> 'credits_granted') || ' · ' ||
      (v_j1 -> 'pending_reveals' -> 0 -> 'card' ->> 'is_new'));
    r := r || ('A ya recibió la carta de esta semana|true|' || (v_j1 ->> 'claimed'));
    r := r || ('mark_weekly_reveal_seen de B (no tiene entrega): no marca nada|false|' || pg_temp.nv(v_b, 'public.mark_weekly_reveal_seen(date ''' || v_thu || ''')'));
    r := r || ('mark_weekly_reveal_seen de A: marca la entrega|true|' || pg_temp.nv(v_a, 'public.mark_weekly_reveal_seen(date ''' || v_thu || ''')'));
    r := r || ('…y repetirlo ya no marca nada (la animación no se repite)|false|' || pg_temp.nv(v_a, 'public.mark_weekly_reveal_seen(date ''' || v_thu || ''')'));
    r := r || ('…y A ya no tiene entregas pendientes de revelar|0|' || jsonb_array_length(pg_temp.como(v_a, 'public.get_my_week()') -> 'pending_reveals'));

    -- ===== 5. Escudo automático (hoy es el miércoles de W0) =====
    -- Los escudos se usan solos sobre los días perdidos cuando el jugador interactúa (abre la
    -- semana o completa el reto de hoy). Primero se siembra el historial SIN escudos (si no, cada
    -- reto completado a destiempo gastaría uno sobre los huecos) y después se dan los escudos.

    -- C: completa todo menos el día 3 (índice 2). Sin escudos, el día sigue perdido.
    perform pg_temp.completar(v_c, v_thu);
    perform pg_temp.completar(v_c, v_thu + 1);
    perform pg_temp.completar_rango(v_c, v_thu + 3, v_thu + 6);
    v_j1 := pg_temp.como(v_c, 'public.get_my_week()');
    r := r || ('C completó 6 días y le falta uno, sin escudos: el día sigue perdido y no hay entrega|missed · 0|' ||
      ((v_j1 -> 'days' -> 2) ->> 'status') || ' · ' || (select count(*) from public.weekly_claims where user_id = v_c));
    perform public.grant_item(v_c, 'shield', 2, 'admin_adjust');
    v_j1 := pg_temp.como(v_c, 'public.get_my_week()');
    r := r || ('C recibe 2 escudos y abre la semana: el escudo se usa SOLO sobre el día perdido|covered|' || ((v_j1 -> 'days' -> 2) ->> 'status'));
    r := r || ('…y la semana se completa y se entrega sola, sin pulsar nada|true|' || (v_j1 ->> 'claimed'));
    r := r || ('…una fila en weekly_claims (la entrega ocurrió al usarse el escudo)|1|' || (select count(*) from public.weekly_claims where user_id = v_c));
    r := r || ('…una sola fila en coin_ledger|1|' || (select count(*) from public.coin_ledger where user_id = v_c and reason = 'weekly_streak_bonus'));
    r := r || ('…le quedó 1 escudo (gastó 1 de 2)|1|' || (select quantity from public.user_items where user_id = v_c and item_key = 'shield'));
    r := r || ('…y el día quedó registrado en shield_uses|1|' || (select count(*) from public.shield_uses where user_id = v_c and day = v_thu + 2));
    perform pg_temp.como(v_c, 'public.get_my_week()');
    perform public.settle_week_if_complete(v_c, v_thu);
    r := r || ('Abrir la semana otra vez no gasta otro escudo ni repite la entrega|1 · 1 · 1|' ||
      (select quantity from public.user_items where user_id = v_c and item_key = 'shield') || ' · ' ||
      (select count(*) from public.weekly_claims where user_id = v_c) || ' · ' ||
      (select count(*) from public.shield_uses where user_id = v_c));

    -- D: dos días perdidos (4 y 5) y 2 escudos; al completar hoy se cubren solos y se entrega.
    perform pg_temp.completar_rango(v_d, v_thu, v_thu + 3);
    perform public.grant_item(v_d, 'shield', 2, 'admin_adjust');
    r := r || ('D tiene 2 escudos pero aún no ha interactuado: nada se usó|0|' || (select count(*) from public.shield_uses where user_id = v_d));
    perform pg_temp.completar(v_d, v_thu + 6);   -- al completar hoy, el trigger usa los escudos y entrega
    r := r || ('D completa hoy: se usan solos los 2 escudos sobre los 2 días perdidos (el 4 y el 5)|' || (v_thu + 4) || ',' || (v_thu + 5) || '|' ||
      (select string_agg(day::text, ',' order by day) from public.shield_uses where user_id = v_d));
    r := r || ('…y la semana se entrega sola (1 fila)|1|' || (select count(*) from public.weekly_claims where user_id = v_d));
    r := r || ('…y no le quedan escudos|0|' || (select quantity from public.user_items where user_id = v_d and item_key = 'shield'));

    -- E: un día perdido (el 5) y 1 escudo; completar hoy lo cubre y entrega UNA sola vez.
    perform pg_temp.completar_rango(v_e, v_thu, v_thu + 4);
    perform public.grant_item(v_e, 'shield', 1, 'admin_adjust');
    perform pg_temp.completar(v_e, v_thu + 6);
    perform pg_temp.como(v_e, 'public.get_my_week()');
    perform public.settle_week_if_complete(v_e, v_thu);
    perform pg_temp.completar(v_e, v_thu + 6);
    r := r || ('E: completar hoy cubre el día perdido y entrega UNA sola vez (1 fila en weekly_claims)|1|' || (select count(*) from public.weekly_claims where user_id = v_e));
    r := r || ('…y una sola fila en coin_ledger|1|' || (select count(*) from public.coin_ledger where user_id = v_e and reason = 'weekly_streak_bonus'));
    r := r || ('…y un solo día cubierto|1|' || (select count(*) from public.shield_uses where user_id = v_e));

    -- F: tres días perdidos (2, 4 y 5) y 1 escudo: cubre solo el más viejo y la semana no se completa.
    perform pg_temp.completar(v_f, v_thu);
    perform pg_temp.completar(v_f, v_thu + 1);
    perform pg_temp.completar(v_f, v_thu + 3);
    perform public.grant_item(v_f, 'shield', 1, 'admin_adjust');
    perform pg_temp.completar(v_f, v_thu + 6);
    v_j1 := pg_temp.como(v_f, 'public.get_my_week()');
    r := r || ('F con 1 escudo y 3 días perdidos: cubre solo el más viejo, del más viejo al más nuevo|completed,completed,covered,completed,missed,missed,completed|' || pg_temp.estados(v_j1));
    r := r || ('…y sin entrega (todavía le faltan dos días)|0|' || (select count(*) from public.weekly_claims where user_id = v_f));
    r := r || ('…y se gastó el único escudo|0|' || (select quantity from public.user_items where user_id = v_f and item_key = 'shield'));

    -- K: nunca completó un reto: igual gasta sus escudos en los primeros días sin jugar.
    perform public.grant_item(v_k, 'shield', 2, 'admin_adjust');
    perform pg_temp.como(v_k, 'public.get_my_week()');
    r := r || ('Un jugador que nunca completó un reto también gasta sus escudos|0 · 2|' ||
      (select quantity from public.user_items where user_id = v_k and item_key = 'shield') || ' · ' || (select count(*) from public.shield_uses where user_id = v_k));

    -- L: jugó los días 4 y 6 (índices 3 y 5) con 1 escudo: se gasta en el primer día sin jugar de la
    -- semana en curso, aunque sea anterior a su primer reto; hoy no se toca.
    perform pg_temp.completar(v_l, v_thu + 3);
    perform pg_temp.completar(v_l, v_thu + 5);
    perform public.grant_item(v_l, 'shield', 1, 'admin_adjust');
    v_j1 := pg_temp.como(v_l, 'public.get_my_week()');
    r := r || ('L con 1 escudo: cubre el primer día sin jugar, aunque sea anterior a su primer reto, y hoy no se toca|covered,missed,missed,completed,missed,completed,today|' || pg_temp.estados(v_j1));
    r := r || ('…y se gastó su único escudo, solo uno|0 · 1|' ||
      (select quantity from public.user_items where user_id = v_l and item_key = 'shield') || ' · ' || (select count(*) from public.shield_uses where user_id = v_l));

    -- ===== 6. El admin sobre la semana ya entregada (todavía es W0) =====
    r := r || ('Cambiar la carta de una semana ya entregada falla|Esa semana ya tiene entregas: no se puede cambiar su carta.|' || pg_temp.admin_err(v_thu, v_rara));
    r := r || ('…y la carta de esa semana sigue siendo la misma|sí|' || case when (select card_id from public.weekly_cards where week_start = v_thu) = v_week_card then 'sí' else 'no' end);

    -- ===== 7. Con el bono en 0 se entrega solo la carta (semana W1) =====
    perform pg_temp.reloj(v_thu + 13);   -- miércoles de W1
    update public.game_settings set weekly_streak_bonus_credits = 0;
    perform pg_temp.completar_rango(v_g, v_thu + 7, v_thu + 13);
    r := r || ('Con el bono en 0, completar la semana entrega: 1 fila en weekly_claims|1|' || (select count(*) from public.weekly_claims where user_id = v_g));
    r := r || ('…con 0 monedas registradas|0|' || (select credits_granted from public.weekly_claims where user_id = v_g));
    r := r || ('…sin ninguna fila en coin_ledger|0|' || (select count(*) from public.coin_ledger where user_id = v_g));
    r := r || ('…y la carta en su colección|1|' || (select coalesce(sum(quantity), 0) from public.user_cards where user_id = v_g));
    update public.game_settings set weekly_streak_bonus_credits = 150;

    -- N: se perdió el ÚLTIMO día de la semana pasada (W0, miércoles) y vuelve el jueves siguiente: el
    -- escudo, que ya tenía cuando la semana cerró, cubre ese día y se entrega la semana pasada.
    perform pg_temp.reloj(v_thu + 6);   -- miércoles de W0, antes del cierre
    perform pg_temp.completar_rango(v_n, v_thu, v_thu + 5);
    perform public.grant_item(v_n, 'shield', 1, 'admin_adjust');
    perform pg_temp.reloj(v_thu + 7);   -- jueves de W1
    perform pg_temp.como(v_n, 'public.get_my_week()');
    r := r || ('N perdió el último día de la semana pasada y vuelve al día siguiente: el escudo lo cubre|' || (v_thu + 6) || '|' ||
      coalesce((select string_agg(day::text, ',') from public.shield_uses where user_id = v_n), 'nada'));
    r := r || ('…y se entrega la semana pasada (la de W0)|' || v_thu || '|' ||
      coalesce((select string_agg(week_start::text, ',') from public.weekly_claims where user_id = v_n), 'nada'));
    perform pg_temp.reloj(v_thu + 13);   -- de vuelta al miércoles de W1

    -- ===== 8. El admin: semanas pasadas, que vienen, azar y resumen (hoy es el miércoles de W1) =====
    r := r || ('No se cambia la carta de una semana pasada|Solo se puede cambiar la carta de la semana en curso o de las que vienen.|' || pg_temp.admin_err(v_thu, v_rara));
    r := r || ('No se cambia la carta de la semana en curso si ya tiene entregas|Esa semana ya tiene entregas: no se puede cambiar su carta.|' || pg_temp.admin_err(v_thu + 7, v_comun));
    r := r || ('Elegir la carta de una semana que viene: sin error|sin error|' || pg_temp.admin_err(v_thu + 14, v_rara));
    r := r || ('…queda como elegida por el admin|admin · ' || v_rara || '|' || (select chosen_by || ' · ' || card_id from public.weekly_cards where week_start = v_thu + 14));
    perform public.admin_set_weekly_card(v_thu + 14, v_comun);
    r := r || ('Cambiarla antes de que haya entregas funciona|' || v_comun || '|' || (select card_id from public.weekly_cards where week_start = v_thu + 14));
    r := r || ('Una variante no puede ser la carta de la semana|Una variante no puede ser la carta de la semana.|' || pg_temp.admin_err(v_thu + 14, v_var));
    r := r || ('Una carta oculta no puede ser la carta de la semana|Esa carta está oculta.|' || pg_temp.admin_err(v_thu + 14, v_oculta));
    r := r || ('Una carta que no existe falla|Esa carta no existe.|' || pg_temp.admin_err(v_thu + 14, gen_random_uuid()));
    r := r || ('Una semana que no empieza en jueves falla|La semana tiene que empezar un jueves.|' || pg_temp.admin_err(v_thu + 15, v_comun));
    r := r || ('Una épica sí puede ser la carta de la semana si el admin la elige|sin error|' || pg_temp.admin_err(v_thu + 14, v_epica));
    r := r || ('«Elegir al azar» (carta nula): sin error|sin error|' || pg_temp.admin_err(v_thu + 14, null));
    r := r || ('…vuelve a quedar como elegida por el sistema, una común o rara|auto · sí|' ||
      (select chosen_by || ' · ' || case when card_id in (v_comun, v_rara) then 'sí' else 'no' end from public.weekly_cards where week_start = v_thu + 14));
    perform public.admin_set_weekly_card(v_thu + 14, v_rara);
    v_ov := public.admin_week_overview();
    r := r || ('admin_week_overview: 6 semanas, empezando por la semana en curso|6 · ' || (v_thu + 7) || '|' || jsonb_array_length(v_ov) || ' · ' || (v_ov -> 0 ->> 'week_start'));
    r := r || ('…la actual con 1 entrega y marcada como actual|1 · true|' || (v_ov -> 0 ->> 'claims') || ' · ' || (v_ov -> 0 ->> 'is_current'));
    r := r || ('…la siguiente con su carta elegida por el admin|admin · ' || v_rara || '|' || (v_ov -> 1 ->> 'chosen_by') || ' · ' || (v_ov -> 1 -> 'card' ->> 'card_id'));
    r := r || ('…las que no tienen carta guardada muestran carta nula y chosen_by nulo (se elegirán solas)|true|' || ((v_ov -> 3 -> 'card') = 'null'::jsonb and (v_ov -> 3 -> 'chosen_by') = 'null'::jsonb)::text);
    r := r || ('…y ninguna se marca «sin carta posible» mientras haya cartas|false|' || (select bool_or((e ->> 'no_card_possible')::boolean)::text from jsonb_array_elements(v_ov) e));
    r := r || ('admin_week_overview con 100 semanas se limita a 26|26|' || jsonb_array_length(public.admin_week_overview(100)));

    -- ===== 9. Sin carta elegible: no se entrega nada y se reintenta (semana W3) =====
    perform pg_temp.reloj(v_thu + 27);   -- miércoles de W3
    update public.cards set is_active = false where id in (v_comun, v_rara);
    v_ov := public.admin_week_overview(2);
    r := r || ('Sin cartas elegibles, el resumen marca la semana «sin carta posible»|true|' || (v_ov -> 0 ->> 'no_card_possible'));
    perform pg_temp.completar_rango(v_h, v_thu + 21, v_thu + 27);
    r := r || ('H completa los 7 días y el reto diario SÍ se guardó (7 días completados)|7|' || (select count(*) from public.daily_attempts where user_id = v_h and completed_at is not null));
    r := r || ('…pero no se registra la entrega|0|' || (select count(*) from public.weekly_claims where user_id = v_h));
    r := r || ('…ni se entrega carta|0|' || (select count(*) from public.user_cards where user_id = v_h));
    r := r || ('…ni se entregan monedas|0|' || (select count(*) from public.coin_ledger where user_id = v_h));
    r := r || ('settle_week_if_complete responde «no_card»|no_card|' || public.settle_week_if_complete(v_h, v_thu + 21));
    v_j1 := pg_temp.como(v_h, 'public.get_my_week()');
    r := r || ('get_my_week de H: sin carta posible y con la entrega en camino|true · true · false|' ||
      (v_j1 ->> 'no_card_possible') || ' · ' || (v_j1 ->> 'delivery_pending') || ' · ' || (v_j1 ->> 'claimed'));
    update public.cards set is_active = true where id in (v_comun, v_rara);
    v_j1 := pg_temp.como(v_h, 'public.get_my_week()');
    r := r || ('Cuando vuelve a haber carta, get_my_week reintenta y entrega|true · false · 1|' ||
      (v_j1 ->> 'claimed') || ' · ' || (v_j1 ->> 'delivery_pending') || ' · ' || (select count(*) from public.weekly_claims where user_id = v_h));
    r := r || ('…con su carta y sus monedas, una sola vez|1 · 1|' ||
      (select coalesce(sum(quantity), 0) from public.user_cards where user_id = v_h) || ' · ' || (select count(*) from public.coin_ledger where user_id = v_h and reason = 'weekly_streak_bonus'));
    v_ov := public.admin_week_overview(2);
    r := r || ('…y el resumen ya no la marca|false|' || (v_ov -> 0 ->> 'no_card_possible'));

    -- ===== 10. Un fallo de la entrega nunca bloquea el reto diario (semana W4) =====
    perform pg_temp.reloj(v_thu + 34);   -- miércoles de W4
    perform pg_temp.completar_rango(v_i, v_thu + 28, v_thu + 33);
    select pg_get_functiondef('public.grant_coins(uuid, integer, text, text, text, text)'::regprocedure) into v_def;
    execute $f$
      create or replace function public.grant_coins(p_user_id uuid, p_amount integer, p_reason text,
        p_ref_type text default null, p_ref_id text default null, p_idem_key text default null)
      returns integer language plpgsql security definer set search_path = public
      as $g$ begin raise exception 'fallo simulado de las monedas'; end $g$
    $f$;
    begin
      perform pg_temp.completar(v_i, v_thu + 34);
      v_txt := 'sin error';
    exception when others then
      v_txt := sqlerrm;
    end;
    r := r || ('Con la entrega rota a propósito, completar el reto diario no da error|sin error|' || v_txt);
    r := r || ('…y el reto diario SÍ quedó completado|7|' || (select count(*) from public.daily_attempts where user_id = v_i and completed_at is not null));
    r := r || ('…no queda la entrega registrada|0|' || (select count(*) from public.weekly_claims where user_id = v_i));
    r := r || ('…ni la carta sin las monedas (se deshizo todo)|0|' || (select count(*) from public.user_cards where user_id = v_i));
    r := r || ('…ni monedas|0|' || (select count(*) from public.coin_ledger where user_id = v_i));
    r := r || ('settle_week_if_complete responde «failed» sin lanzar error|failed|' || public.settle_week_if_complete(v_i, v_thu + 28));
    v_j1 := pg_temp.como(v_i, 'public.get_my_week()');
    r := r || ('get_my_week sigue funcionando y dice «tu premio está en camino»|true · false|' || (v_j1 ->> 'delivery_pending') || ' · ' || (v_j1 ->> 'claimed'));
    execute v_def;   -- se arregla lo roto
    v_j1 := pg_temp.como(v_i, 'public.get_my_week()');
    r := r || ('Arreglado el fallo, get_my_week reintenta y entrega|false · true|' || (v_j1 ->> 'delivery_pending') || ' · ' || (v_j1 ->> 'claimed'));
    r := r || ('…con la carta, las monedas y una sola entrega|1 · 1 · 1|' ||
      (select coalesce(sum(quantity), 0) from public.user_cards where user_id = v_i) || ' · ' ||
      (select count(*) from public.coin_ledger where user_id = v_i and reason = 'weekly_streak_bonus') || ' · ' ||
      (select count(*) from public.weekly_claims where user_id = v_i));
    r := r || ('…y el saldo de I es de 150|150|' || (select balance from public.user_wallets where user_id = v_i));

    -- ===== 11. get_my_week: días, racha, escudos, carta y cuenta regresiva (domingo de W0) =====
    perform pg_temp.reloj(v_thu + 3);
    perform pg_temp.completar(v_j, v_thu);
    perform pg_temp.completar(v_j, v_thu + 2);
    perform public.grant_item(v_j, 'shield', 1, 'admin_adjust');
    v_j1 := pg_temp.como(v_j, 'public.get_my_week()');   -- el escudo cubre solo el día 2 (perdido)
    r := r || ('J en el domingo: completado, escudo (solo), completado, hoy y tres futuros|completed,covered,completed,today,future,future,future|' || pg_temp.estados(v_j1));
    r := r || ('…racha de 3 (cuenta hasta ayer porque hoy aún no) y mejor racha de 3|3 · 3|' || (v_j1 ->> 'streak') || ' · ' || (v_j1 ->> 'best_streak'));
    r := r || ('…sin escudos y con máximo 2|0 · 2|' || (v_j1 ->> 'shields') || ' · ' || (v_j1 ->> 'shields_max'));
    r := r || ('…con la carta de la semana y el bono de 150|' || v_week_card || ' · 150|' || (v_j1 -> 'card' ->> 'card_id') || ' · ' || (v_j1 ->> 'bonus_credits'));
    r := r || ('…sin entrega todavía ni «en camino»|false · false · false|' || (v_j1 ->> 'claimed') || ' · ' || (v_j1 ->> 'delivery_pending') || ' · ' || (v_j1 ->> 'no_card_possible'));
    r := r || ('…y la cuenta regresiva (hasta el jueves 00:00) ronda 3 días y 12 horas|sí|' || case when abs((v_j1 ->> 'seconds_left')::integer - 302400) <= 120 then 'sí' else 'no' end);
    r := r || ('…y el fin de semana es el miércoles|' || (v_thu + 6) || '|' || (v_j1 ->> 'week_end'));
    perform pg_temp.completar(v_j, v_thu + 3);
    v_j2 := pg_temp.como(v_j, 'public.get_my_week()');
    r := r || ('Completar hoy suma a la racha (4) y el mejor sigue siendo 4|4 · 4|' || (v_j2 ->> 'streak') || ' · ' || (v_j2 ->> 'best_streak'));
    v_j2 := pg_temp.como(gen_random_uuid(), 'public.get_my_week()');
    r := r || ('Un jugador sin ningún día: racha 0 y mejor racha 0|0 · 0|' || (v_j2 ->> 'streak') || ' · ' || (v_j2 ->> 'best_streak'));

    -- ===== 12. Lo que cada jugador puede leer y escribir (hoy es el domingo de W0) =====
    r := r || ('A ve su propia entrega (1) y B no ve la de nadie (0)|1 · 0|' ||
      pg_temp.nv(v_a, '(select count(*) from public.weekly_claims)') || ' · ' || pg_temp.nv(v_b, '(select count(*) from public.weekly_claims)'));
    r := r || ('C ve su día cubierto (1) y A no ve ninguno (0)|1 · 0|' ||
      pg_temp.nv(v_c, '(select count(*) from public.shield_uses)') || ' · ' || pg_temp.nv(v_a, '(select count(*) from public.shield_uses)'));
    select count(*) into v_cnt from public.weekly_cards;
    r := r || ('El admin ve las cartas de varias semanas (W0 a W4)|5|' || v_cnt);
    r := r || ('Un jugador solo lee la carta de la semana en curso, no las que vienen|1|' || pg_temp.nv(v_a, '(select count(*) from public.weekly_cards)'));
    r := r || ('…y esa es la de esta semana|' || v_week_card || '|' || pg_temp.nv(v_a, '(select card_id from public.weekly_cards)'));
    r := r || ('Un jugador no escribe en weekly_claims|permission denied for table weekly_claims|' ||
      pg_temp.err_sentencia(v_a, 'insert into public.weekly_claims (user_id, week_start) values (''' || v_a || ''', date ''' || v_thu || ''')'));
    r := r || ('Un jugador no escribe en weekly_cards|permission denied for table weekly_cards|' ||
      pg_temp.err_sentencia(v_a, 'update public.weekly_cards set card_id = card_id'));
    r := r || ('Un jugador no escribe en shield_uses|permission denied for table shield_uses|' ||
      pg_temp.err_sentencia(v_a, 'insert into public.shield_uses (user_id, day) values (''' || v_a || ''', date ''' || v_thu || ''')'));
    r := r || ('Un jugador no puede llamar a settle_week_if_complete|permission denied for function settle_week_if_complete|' ||
      pg_temp.err(v_a, 'public.settle_week_if_complete(''' || v_a || '''::uuid, date ''' || v_thu || ''')'));
    r := r || ('Un jugador no puede llamar a las del admin|permission denied for function admin_set_weekly_card|' ||
      pg_temp.err(v_a, 'public.admin_set_weekly_card(date ''' || (v_thu + 14) || ''', null::uuid)'));

    -- ===== 13. Permisos (como la matriz aprobada) =====
    r := r || ('anon no ejecuta ninguna de las 9 funciones nuevas|0|' || (select count(*) from unnest(array[
      'public.weekly_card_json(uuid, uuid, boolean)', 'public.ensure_weekly_card(date)', 'public.settle_week_if_complete(uuid, date)',
      'public.weekly_settle_on_daily_completed()', 'public.get_my_week()', 'public.apply_auto_shields(uuid)', 'public.mark_weekly_reveal_seen(date)',
      'public.admin_set_weekly_card(date, uuid)', 'public.admin_week_overview(integer)']) f where has_function_privilege('anon', f, 'execute')));
    r := r || ('authenticated ejecuta las 2 del jugador|2|' || (select count(*) from unnest(array[
      'public.get_my_week()', 'public.mark_weekly_reveal_seen(date)']) f where has_function_privilege('authenticated', f, 'execute')));
    r := r || ('authenticated no ejecuta ninguna de las 7 internas ni del admin|0|' || (select count(*) from unnest(array[
      'public.weekly_card_json(uuid, uuid, boolean)', 'public.ensure_weekly_card(date)', 'public.settle_week_if_complete(uuid, date)',
      'public.apply_auto_shields(uuid)', 'public.weekly_settle_on_daily_completed()', 'public.admin_set_weekly_card(date, uuid)', 'public.admin_week_overview(integer)']) f
      where has_function_privilege('authenticated', f, 'execute')));
    r := r || ('service_role ejecuta las 9|9|' || (select count(*) from unnest(array[
      'public.weekly_card_json(uuid, uuid, boolean)', 'public.ensure_weekly_card(date)', 'public.settle_week_if_complete(uuid, date)',
      'public.weekly_settle_on_daily_completed()', 'public.get_my_week()', 'public.apply_auto_shields(uuid)', 'public.mark_weekly_reveal_seen(date)',
      'public.admin_set_weekly_card(date, uuid)', 'public.admin_week_overview(integer)']) f where has_function_privilege('service_role', f, 'execute')));
    r := r || ('PUBLIC no tiene EXECUTE en ninguna|0|' || (select count(*) from pg_proc p cross join lateral aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
      where p.pronamespace = 'public'::regnamespace
        and p.proname in ('weekly_card_json', 'ensure_weekly_card', 'settle_week_if_complete', 'weekly_settle_on_daily_completed',
                          'get_my_week', 'apply_auto_shields', 'mark_weekly_reveal_seen', 'admin_set_weekly_card', 'admin_week_overview')
        and a.grantee = 0 and a.privilege_type = 'EXECUTE'));
    r := r || ('Las 9 funciones son SECURITY DEFINER|9|' || (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and prosecdef
      and proname in ('weekly_card_json', 'ensure_weekly_card', 'settle_week_if_complete', 'weekly_settle_on_daily_completed',
                      'get_my_week', 'apply_auto_shields', 'mark_weekly_reveal_seen', 'admin_set_weekly_card', 'admin_week_overview')));
    r := r || ('Tablas: anon sin acceso, authenticated solo lee, service_role todo|0 · 3 · 0 · 3|' ||
      (select count(*) from unnest(array['weekly_cards', 'weekly_claims', 'shield_uses']) t where has_table_privilege('anon', 'public.' || t, 'select')) || ' · ' ||
      (select count(*) from unnest(array['weekly_cards', 'weekly_claims', 'shield_uses']) t where has_table_privilege('authenticated', 'public.' || t, 'select')) || ' · ' ||
      (select count(*) from unnest(array['weekly_cards', 'weekly_claims', 'shield_uses']) t where has_table_privilege('authenticated', 'public.' || t, 'insert, update, delete')) || ' · ' ||
      (select count(*) from unnest(array['weekly_cards', 'weekly_claims', 'shield_uses']) t where has_table_privilege('service_role', 'public.' || t, 'select, insert, update, delete')));
    r := r || ('RLS activado en las 3 tablas|3|' || (select count(*) from pg_class where relrowsecurity and oid in
      ('public.weekly_cards'::regclass, 'public.weekly_claims'::regclass, 'public.shield_uses'::regclass)));
    r := r || ('use_shield ya no existe (los escudos se usan solos)|sí|' || case when to_regprocedure('public.use_shield(date)') is null then 'sí' else 'no' end);
    r := r || ('Un jugador no puede llamar a apply_auto_shields|permission denied for function apply_auto_shields|' ||
      pg_temp.err(v_a, 'public.apply_auto_shields(''' || v_a || '''::uuid)'));
    r := r || ('El trigger de daily_attempts existe y es solo uno|1|' || (select count(*) from pg_trigger where tgrelid = 'public.daily_attempts'::regclass and tgname = 'daily_attempts_settle_week'));

    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;
      end if;
  end;

  -- No quedó nada.
  r := r || ('Sin datos: cuentas de prueba que quedaron|0|' || (select count(*) from auth.users where email like 'semana-%@prueba.local'));
  r := r || ('Sin datos: cartas de prueba que quedaron|0|' || (select count(*) from public.cards where slug like 'sem-' || v_s || '%'));
  r := r || ('Sin datos: expansión oculta de prueba que quedó|0|' || (select count(*) from public.card_sets where slug = 'semana-oculta-' || v_s));
  r := r || ('Sin datos: entregas, días cubiertos y cartas de semana de las cuentas de prueba|0|' ||
    ((select count(*) from public.weekly_claims where user_id in (v_a, v_b, v_c, v_d, v_e, v_f, v_g, v_h, v_i, v_j, v_k, v_l, v_n)) +
     (select count(*) from public.shield_uses where user_id in (v_a, v_b, v_c, v_d, v_e, v_f, v_g, v_h, v_i, v_j, v_k, v_l, v_n)) +
     (select count(*) from public.weekly_cards where card_id in (v_comun, v_rara, v_epica, v_leg))));
  r := r || ('Sin datos: intentos, monedas y cartas de las cuentas de prueba|0|' ||
    ((select count(*) from public.daily_attempts where user_id in (v_a, v_b, v_c, v_d, v_e, v_f, v_g, v_h, v_i, v_j, v_k, v_l, v_n)) +
     (select count(*) from public.coin_ledger where user_id in (v_a, v_b, v_c, v_d, v_e, v_f, v_g, v_h, v_i, v_j, v_k, v_l, v_n)) +
     (select count(*) from public.user_cards where user_id in (v_a, v_b, v_c, v_d, v_e, v_f, v_g, v_h, v_i, v_j, v_k, v_l, v_n))));
  r := r || ('El reloj de pruebas quedó como estaba|' || v_clock_antes || '|' || (select allow_test_clock::text || '/' || test_clock_offset_minutes::text from public.game_settings where id = true));
  r := r || ('Las cartas activas siguen siendo las mismas|' || v_activas_antes || '|' || (select count(*) from public.cards where is_active));
  r := r || ('grant_coins quedó como estaba (no queda la versión rota)|sí|' ||
    case when (select prosrc from pg_proc where oid = 'public.grant_coins(uuid, integer, text, text, text, text)'::regprocedure) not like '%fallo simulado%' then 'sí' else 'no' end);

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

select * from pg_temp.prueba_racha_semana();
