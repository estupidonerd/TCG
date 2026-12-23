-- ============================================================================
-- PRUEBA: reglas de historial de las medallas (1.3.B, migración 20261117000000_medal_history_rules).
-- Para el SQL Editor de PRUEBAS. NO DEJA DATOS: todo corre dentro de un bloque que siempre se deshace (rollback interno
-- provocado a propósito). Dentro de ese bloque apaga las medallas reales y crea cuentas, cartas y familias de mentira.
--
--   1. Las familias nuevas quedaron como se pidieron.
--   2. Forjas (Forjador y Destructor).
--   3. Racha y temporada.
--   4. Sobres abiertos: canje, regalo, tienda y sobre automático; la legendaria no cuenta.
--   5. Intercambios: jugadores distintos.
--   6. Monedas, compras, retos y cartas legendarias.
--   7. La fecha de inicio de los conteos.
--   8. La evaluación: cada 5 minutos, sin repetir, sin romper nada.
--   9. Permisos.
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

-- Ejecuta algo con el rol pedido (anon o authenticated) y devuelve el error o «sin error».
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

create or replace function pg_temp.err(p_sql text)
returns text
language plpgsql
as $$
declare
  v text;
begin
  execute 'select (' || p_sql || ')::text' into v;
  return 'sin error';
exception when others then
  return sqlerrm;
end;
$$;

-- Una familia de prueba con esos valores por nivel.
create or replace function pg_temp.familia(p_nombre text, p_tipo text, p_valores integer[], p_params jsonb default '{}')
returns uuid
language sql
as $$
  select public.admin_save_medal_family(null, jsonb_build_object('name', p_nombre, 'rule_type', p_tipo, 'rule_params', p_params,
    'levels', (select jsonb_agg(jsonb_build_object('value', v) order by v) from unnest(p_valores) v)));
$$;

-- Qué niveles de una familia tiene un jugador (sus valores).
create or replace function pg_temp.tiene(p_uid uuid, p_family uuid)
returns text
language sql
as $$
  select coalesce(string_agg(m.level_value::text, ',' order by m.level_value), 'ninguno')
  from public.user_medals um join public.medals m on m.id = um.medal_id
  where um.user_id = p_uid and m.family_id = p_family;
$$;

-- El jugador pide su revisión, como lo hace la app (se le borra antes la marca de los 5 minutos).
create or replace function pg_temp.revisar(p_uid uuid)
returns text
language plpgsql
as $$
begin
  update public.medal_player_state set evaluated_at = null where user_id = p_uid;
  return coalesce(pg_temp.como(p_uid, 'public.evaluate_my_medals()')::text, 'nada');
end;
$$;

create or replace function pg_temp.sobres(p_uid uuid)
returns integer
language sql
as $$ select coalesce((select packs_opened from public.medal_player_state where user_id = p_uid), 0); $$;

-- Un intercambio ya resuelto: A propone y da «da» copias; B da «recibe» copias (0 = regalo).
create or replace function pg_temp.trueque(p_a uuid, p_b uuid, p_carta uuid, p_recibe integer, p_estado text default 'aceptado', p_cuando timestamptz default null)
returns void
language plpgsql
as $$
declare
  v_id uuid;
begin
  insert into public.trades (sender_id, receiver_id, status, resolved_at)
  values (p_a, p_b, p_estado::public.trade_status, coalesce(p_cuando, public.game_now())) returning id into v_id;
  insert into public.trade_items (trade_id, user_id, card_id, quantity) values (v_id, p_a, p_carta, 1);
  if p_recibe > 0 then
    insert into public.trade_items (trade_id, user_id, card_id, quantity) values (v_id, p_b, p_carta, p_recibe);
  end if;
end;
$$;

-- Retos completados en los últimos p_n días, terminando hace p_hace días.
create or replace function pg_temp.retos(p_uid uuid, p_n integer, p_hace integer default 0)
returns void
language plpgsql
as $$
declare
  v_dia date;
  i integer;
begin
  for i in 0..p_n - 1 loop
    v_dia := public.game_day() - p_hace - i;
    insert into public.daily_rounds (day, question_count) values (v_dia, 3) on conflict (day) do nothing;
    insert into public.daily_attempts (user_id, day, started_at, completed_at, current_position)
    values (p_uid, v_dia, (v_dia + time '12:00') at time zone 'America/Bogota', (v_dia + time '12:05') at time zone 'America/Bogota', 3);
  end loop;
end;
$$;

create or replace function pg_temp.prueba_reglas()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $$
declare
  v_s text := substr(md5(random()::text), 1, 6);
  u uuid[] := array(select gen_random_uuid() from generate_series(1, 30));
  s1 uuid := gen_random_uuid();
  c uuid[] := array(select gen_random_uuid() from generate_series(1, 16));
  f_forja uuid; f_falla uuid; f_racha uuid; f_camp uuid; f_sobres uuid; f_tru uuid; f_reg uuid; f_coin uuid; f_compra uuid;
  f_ley uuid; f_reto uuid; f_x uuid;
  p1 uuid; v_item uuid; v_item_b uuid; v_leg uuid; v_pack_item uuid; v_batch uuid; v_gift uuid; v_fila uuid; v_temp uuid; v_medal uuid;
  v_cod text;
  v_antes text;
  j jsonb; txt text;
  i integer;
  r text[] := '{}';
begin
  v_antes := (select count(*) from public.medals) || ' · ' || (select count(*) from public.user_medals) || ' · ' ||
             (select count(*) from public.medal_player_state);

  begin
    -- ======================== 1. LA SEMILLA ========================
    r := r || ('Las 11 familias nuevas con sus valores|Cazaleyendas:10,20,50 · Campeón de temporada:1 · Destructor:1,10,25,50,100 · Dragón:1000,5000,10000,25000,50000 · Forjador:1,10,20,50,100,200,500,1000 · Mercader:1,10,50 · Racha:100,200,500,1000 · Sabiondo:25,50,100,200,500,1000 · Samaritano:10,25,50,100 · Sobreadicto:10,50,100,250,500,1000 · Trueque:10,25,50,100|' ||
      (select string_agg(x.t, ' · ' order by x.o) from (
         select array_position(array['Cazaleyendas','Campeón de temporada','Destructor','Dragón','Forjador','Mercader','Racha','Sabiondo','Samaritano','Sobreadicto','Trueque'], f.name) o,
                f.name || ':' || string_agg(m.level_value::text, ',' order by m.level_value) t
         from public.medal_families f join public.medals m on m.family_id = f.id
         where f.name = any (array['Cazaleyendas','Campeón de temporada','Destructor','Dragón','Forjador','Mercader','Racha','Sabiondo','Samaritano','Sobreadicto','Trueque'])
         group by f.name) x));
    r := r || ('…sin títulos ni ícono|0 · 0|' ||
      (select count(*) filter (where m.starts_title_id is not null) || ' · ' || count(*) filter (where m.icon_url is not null)
       from public.medals m where public.medal_rule_trigger(m.auto_rule ->> 'type') = 'history'));
    r := r || ('Los motivos que cuentan para las monedas|daily_correct, daily_perfect, forge_consolation, medal, weekly_streak_bonus|' ||
      (select string_agg(reason, ', ' order by reason) from public.coin_reasons where counts_for_medals));
    r := r || ('Los tipos nuevos no los revisan los ganchos de 1.3|0|' ||
      (select count(*) from public.medals where is_automatic and public.medal_rule_trigger(auto_rule ->> 'type') = 'collection'
         and auto_rule ->> 'type' <> all (array['card_count','specific_cards'])));

    -- ===== Datos de mentira (todo se deshace al final) =====
    update public.medals set is_active = false, level_active = false;
    update public.game_settings set medals_count_since = null, variant_draw_weight = 1,
      challenges_tabs_enabled = '{"daily":true,"weekly":true,"cycle":true,"season":true,"shop":true,"forge":true}';
    for i in 1..30 loop
      insert into auth.users (id, email, raw_user_meta_data) values (u[i], 'regla-' || u[i] || '@example.invalid', '{"full_name":"Prueba"}');
    end loop;
    insert into public.card_sets (id, name, slug, is_active, released_at) values (s1, 'REG ' || v_s, 'reg-' || v_s, true, public.game_now() - interval '1 day');
    for i in 1..16 loop
      insert into public.cards (id, set_id, slug, name, rarity, power, sort_order, is_active)
      values (c[i], s1, 'reg-' || v_s || '-' || i, 'REG ' || v_s || ' ' || i, (case when i <= 10 then 'legendaria' else 'comun' end)::public.card_rarity, 1, 99600 + i, true);
    end loop;
    update public.cards set variant_of = c[1] where id = c[10];

    -- ======================== 2. FORJAS ========================
    f_forja := pg_temp.familia('P Forjador', 'forge_successes', array[1, 3]);
    f_falla := pg_temp.familia('P Destructor', 'forge_failures', array[1, 3]);
    insert into public.item_catalog (item_key, label) values ('p_segura_' || v_s, 'Segura'), ('p_boost_' || v_s, 'Boost');
    insert into public.forge_items (item_key, mode) values ('p_segura_' || v_s, 'safe') returning id into v_item;
    insert into public.forge_items (item_key, mode, target, multiplier) values ('p_boost_' || v_s, 'boost', 'rare', 2) returning id into v_item_b;
    insert into public.forge_runs (user_id, game_day, input_cards, outcome) values (u[1], public.game_day(), '[]', 'fail');
    perform pg_temp.revisar(u[1]);
    r := r || ('Una forja fallida no cuenta para Forjador y sí para Destructor|ninguno · 1|' || pg_temp.tiene(u[1], f_forja) || ' · ' || pg_temp.tiene(u[1], f_falla));
    insert into public.forge_runs (user_id, game_day, input_cards, outcome) values (u[2], public.game_day(), '[]', 'common');
    perform pg_temp.revisar(u[2]);
    r := r || ('Con 1 forja exitosa recibe el primer nivel de Forjador y ninguno de Destructor|1 · ninguno|' || pg_temp.tiene(u[2], f_forja) || ' · ' || pg_temp.tiene(u[2], f_falla));
    insert into public.forge_runs (user_id, game_day, input_cards, outcome, item_id, item_label)
      values (u[2], public.game_day(), '[]', 'fail', v_item, 'Segura'), (u[2], public.game_day(), '[]', 'fail', v_item, 'Segura');
    perform pg_temp.revisar(u[2]);
    r := r || ('Las forjas seguras no cuentan como falladas, ni terminando en «fail»|ninguno|' || pg_temp.tiene(u[2], f_falla));
    insert into public.forge_runs (user_id, game_day, input_cards, outcome, item_id, item_label) values (u[2], public.game_day(), '[]', 'fail', v_item_b, 'Boost');
    perform pg_temp.revisar(u[2]);
    r := r || ('Una fallada con otro objeto sí cuenta|1|' || pg_temp.tiene(u[2], f_falla));

    -- ======================== 3. RACHA Y TEMPORADA ========================
    f_racha := pg_temp.familia('P Racha', 'streak_best', array[100, 200]);
    perform pg_temp.retos(u[3], 60, 50);
    for i in 0..39 loop
      insert into public.shield_uses (user_id, day) values (u[3], public.game_day() - 10 - i);
    end loop;
    perform pg_temp.revisar(u[3]);
    r := r || ('Mejor racha de 100 (60 retos y 40 escudos seguidos), aunque ya la perdió|100|' || pg_temp.tiene(u[3], f_racha));
    perform pg_temp.retos(u[4], 99, 1);
    perform pg_temp.revisar(u[4]);
    r := r || ('Con 99 días no|ninguno|' || pg_temp.tiene(u[4], f_racha));
    r := r || ('…y cuenta igual que la racha de la pantalla de la semana|99|' ||
      (pg_temp.como(u[4], 'public.get_my_week()') ->> 'best_streak'));
    delete from public.daily_attempts where user_id = u[3];
    delete from public.shield_uses where user_id = u[3];
    perform pg_temp.revisar(u[3]);
    r := r || ('Perder la racha (o borrar su historial) no quita la medalla|100|' || pg_temp.tiene(u[3], f_racha));

    f_camp := pg_temp.familia('P Campeón', 'season_rank', array[1], '{}');
    r := r || ('El nivel de temporada guarda su puesto|{"rank": 1, "type": "season_rank"}|' || (select auto_rule::text from public.medals where family_id = f_camp));
    insert into public.seasons (name, starts_at, ends_at, closed_at) values ('P temporada ' || v_s, '2001-01-01', '2001-02-01', public.game_now()) returning id into v_temp;
    insert into public.season_user_totals (season_id, user_id, total, final_rank) values (v_temp, u[5], 100, 1), (v_temp, u[6], 50, 2);
    perform pg_temp.revisar(u[5]);
    r := r || ('Cerrada pero sin anunciar: todavía nadie es campeón|ninguno|' || pg_temp.tiene(u[5], f_camp));
    update public.seasons set announced_at = public.game_now() where id = v_temp;
    perform pg_temp.revisar(u[5]); perform pg_temp.revisar(u[6]);
    r := r || ('Anunciada: el primero recibe Campeón y el segundo no|1 · ninguno|' || pg_temp.tiene(u[5], f_camp) || ' · ' || pg_temp.tiene(u[6], f_camp));

    -- ======================== 4. SOBRES ABIERTOS ========================
    f_sobres := pg_temp.familia('P Sobreadicto', 'packs_opened', array[10, 50]);
    insert into public.pack_types (name, cards_count, rarity_weights, allowed_set_ids) values ('P sobre ' || v_s, 1, '{"comun":100}', array[s1]) returning id into p1;
    v_cod := upper(substr(md5(random()::text), 1, 4) || '-' || substr(md5(random()::text), 1, 4) || '-' || substr(md5(random()::text), 1, 4));
    insert into public.codes (code, pack_type_id, max_uses) values (v_cod, p1, 50);
    j := pg_temp.como(u[7], format('public.redeem_code(%L)', v_cod));
    r := r || ('Canjear un código cuenta un sobre|1|' || coalesce(j ->> '__error', pg_temp.sobres(u[7])::text));
    insert into public.gift_batches (title, audience) values ('P regalo ' || v_s, 'emails') returning id into v_batch;
    insert into public.gift_batch_packs (batch_id, pack_type_id, quantity) values (v_batch, p1, 3);
    insert into public.gifts (batch_id, user_id) values (v_batch, u[7]) returning id into v_gift;
    j := pg_temp.como(u[7], format('public.open_gift(%L)', v_gift));
    r := r || ('Un regalo con 3 sobres cuenta 3|4|' || coalesce(j ->> '__error', pg_temp.sobres(u[7])::text));
    insert into public.pack_rule_players (user_id, pack_type_id, cadence, every_days, next_due_at, stored_count, max_stored, quantity)
      values (u[7], p1, 'every_days', 30, public.game_now() + interval '100 days', 2, 5, 1) returning id into v_fila;
    j := pg_temp.como(u[7], format('public.claim_scheduled_pack(%L)', v_fila));
    r := r || ('Un sobre automático cuenta 1|5|' || coalesce(j ->> '__error', pg_temp.sobres(u[7])::text));
    perform public.grant_coins(u[7], 5000, 'admin_adjust', 'admin', 'prueba', null);
    insert into public.shop_items (kind, title, ref_id, price, quantity, active) values ('pack', 'P sobre en tienda', p1, 1, 1, true) returning id into v_pack_item;
    for i in 1..4 loop
      j := pg_temp.como(u[7], format('public.buy_shop_item(%L)', v_pack_item));
    end loop;
    r := r || ('Cuatro sobres de la tienda cuentan 4|9|' || coalesce(j ->> '__error', pg_temp.sobres(u[7])::text));
    perform pg_temp.revisar(u[7]);
    r := r || ('Con 9 sobres todavía no hay medalla|ninguno|' || pg_temp.tiene(u[7], f_sobres));
    insert into public.shop_items (kind, title, ref_id, price, active) values ('legendary', 'P legendaria', c[2], 1, true) returning id into v_leg;
    j := pg_temp.como(u[7], format('public.buy_shop_item(%L)', v_leg));
    r := r || ('Comprar la legendaria no suma sobre (y queda como compra de tienda)|9 · 1|' || coalesce(j ->> '__error', pg_temp.sobres(u[7])::text) || ' · ' ||
      (select count(*) from public.shop_purchases where user_id = u[7] and item_id = v_leg));
    j := pg_temp.como(u[7], format('public.redeem_code(%L)', 'ZZZZ-ZZZZ-ZZZZ'));
    r := r || ('Un canje que falla no cuenta|9|' || pg_temp.sobres(u[7]));
    j := pg_temp.como(u[7], format('public.buy_shop_item(%L)', v_pack_item));
    perform pg_temp.revisar(u[7]);
    r := r || ('Con 10 sobres recibe el primer nivel de Sobreadicto|10 · 10|' || pg_temp.sobres(u[7]) || ' · ' || pg_temp.tiene(u[7], f_sobres));
    i := public.admin_reset_packs_opened();
    r := r || ('Poner en 0 los sobres abiertos deja todas las cuentas en 0 y no quita medallas|true · 0 · 10|' ||
      (i >= 1)::text || ' · ' || (select coalesce(sum(packs_opened), 0) from public.medal_player_state) || ' · ' || pg_temp.tiene(u[7], f_sobres));

    -- ======================== 5. INTERCAMBIOS ========================
    f_tru := pg_temp.familia('P Trueque', 'trade_partners', array[1, 2, 10]);
    f_reg := pg_temp.familia('P Samaritano', 'gift_recipients', array[1, 2, 10]);
    perform pg_temp.trueque(u[8], u[9], c[11], 1);
    perform pg_temp.trueque(u[8], u[9], c[11], 1);
    perform pg_temp.trueque(u[9], u[8], c[11], 1);
    perform pg_temp.revisar(u[8]);
    r := r || ('Tres intercambios con la misma persona cuentan como un solo jugador|1 · ninguno|' || pg_temp.tiene(u[8], f_tru) || ' · ' || pg_temp.tiene(u[8], f_reg));
    perform pg_temp.trueque(u[10], u[8], c[11], 1);
    perform pg_temp.revisar(u[8]);
    r := r || ('Con otra persona (aunque la haya propuesto ella) sube a dos|1,2|' || pg_temp.tiene(u[8], f_tru));
    perform pg_temp.trueque(u[11], u[12], c[11], 0);
    perform pg_temp.trueque(u[11], u[12], c[11], 0);
    perform pg_temp.revisar(u[11]); perform pg_temp.revisar(u[12]);
    r := r || ('Dos regalos a la misma persona cuentan una sola vez; también es un intercambio|1 · 1|' || pg_temp.tiene(u[11], f_reg) || ' · ' || pg_temp.tiene(u[11], f_tru));
    r := r || ('Quien recibe un regalo no suma en Samaritano|ninguno · 1|' || pg_temp.tiene(u[12], f_reg) || ' · ' || pg_temp.tiene(u[12], f_tru));
    perform pg_temp.trueque(u[11], u[13], c[11], 0);
    perform pg_temp.revisar(u[11]);
    r := r || ('Un regalo a otra persona sube a dos|1,2|' || pg_temp.tiene(u[11], f_reg));
    perform pg_temp.trueque(u[14], u[15], c[11], 0, 'pendiente');
    perform pg_temp.trueque(u[14], u[16], c[11], 0, 'rechazado');
    perform pg_temp.revisar(u[14]);
    r := r || ('Pendientes y rechazados no cuentan|ninguno · ninguno|' || pg_temp.tiene(u[14], f_tru) || ' · ' || pg_temp.tiene(u[14], f_reg));
    for i in 18..27 loop
      perform pg_temp.trueque(u[17], u[i], c[11], 0);
    end loop;
    perform pg_temp.revisar(u[17]);
    r := r || ('Con 10 personas distintas llega al nivel de 10 en las dos|1,2,10 · 1,2,10|' || pg_temp.tiene(u[17], f_tru) || ' · ' || pg_temp.tiene(u[17], f_reg));
    insert into public.user_cards (user_id, card_id, quantity, public_quantity) values (u[28], c[11], 3, 2);
    j := pg_temp.como(u[28], format('public.create_trade(%L, null, %L::jsonb, %L::jsonb)', u[29], jsonb_build_array(jsonb_build_object('card_id', c[11], 'quantity', 1))::text, '[]'));
    txt := coalesce(j ->> '__error', '');
    perform pg_temp.como(u[29], format('(select public.accept_trade(%L))', j #>> '{}'));
    perform pg_temp.revisar(u[28]);
    r := r || ('Un regalo hecho de verdad (crear y aceptar, sin pedir nada) cuenta|1 · 1|' || pg_temp.tiene(u[28], f_reg) || ' · ' || pg_temp.tiene(u[28], f_tru) || txt);

    -- ======================== 6. MONEDAS, COMPRAS, RETOS Y CARTAS ========================
    f_coin := pg_temp.familia('P Dragón', 'coins_earned', array[1000, 5000]);
    insert into public.coin_ledger (user_id, amount, reason) values
      (u[15], 90000, 'admin_adjust'), (u[15], 90000, 'admin_gift'), (u[15], 90000, 'refund'), (u[15], -500, 'shop_purchase'), (u[15], 999, 'daily_correct');
    perform pg_temp.revisar(u[15]);
    r := r || ('No cuentan los ajustes, regalos del equipo (premio de la beta incluido), reembolsos ni gastos: con 999 ganadas no|ninguno|' || pg_temp.tiene(u[15], f_coin));
    insert into public.coin_ledger (user_id, amount, reason) values (u[15], 1, 'daily_perfect');
    perform pg_temp.revisar(u[15]);
    r := r || ('Con 1000 ganadas sí, y gastar no la quita|1000|' || pg_temp.tiene(u[15], f_coin));
    insert into public.coin_ledger (user_id, amount, reason) values (u[16], 2000, 'weekly_streak_bonus'), (u[16], 2000, 'forge_consolation'), (u[16], 1000, 'medal');
    perform pg_temp.revisar(u[16]);
    r := r || ('Bono semanal, consuelo de la forja y medallas suman|1000,5000|' || pg_temp.tiene(u[16], f_coin));

    f_compra := pg_temp.familia('P Mercader', 'shop_purchases', array[1, 3]);
    perform pg_temp.revisar(u[7]);
    r := r || ('Mercader cuenta todas las compras, también la de la legendaria|1,3|' || pg_temp.tiene(u[7], f_compra));
    insert into public.shop_purchases (user_id, item_id, price_paid, game_day) values (u[15], v_pack_item, 1, public.game_day()), (u[15], v_pack_item, 1, public.game_day());
    perform pg_temp.revisar(u[15]);
    r := r || ('Con 2 compras recibe el nivel de 1 y no el de 3|1|' || pg_temp.tiene(u[15], f_compra));

    f_reto := pg_temp.familia('P Sabiondo', 'daily_completed', array[25, 50]);
    perform pg_temp.retos(u[16], 24, 3);
    insert into public.daily_rounds (day, question_count) values (public.game_day(), 3) on conflict (day) do nothing;
    insert into public.daily_attempts (user_id, day, started_at) values (u[16], public.game_day(), public.game_now());
    insert into public.shield_uses (user_id, day) values (u[16], public.game_day() - 1);
    perform pg_temp.revisar(u[16]);
    r := r || ('24 retos completados, uno a medias y un escudo no llegan a 25|ninguno|' || pg_temp.tiene(u[16], f_reto));
    update public.daily_attempts set completed_at = public.game_now() where user_id = u[16] and day = public.game_day();
    perform pg_temp.revisar(u[16]);
    r := r || ('Con 25 completados sí|25|' || pg_temp.tiene(u[16], f_reto));

    f_ley := pg_temp.familia('P Cazaleyendas', 'card_count', array[10], '{"rarity":"legendaria"}');
    for i in 1..9 loop
      insert into public.user_cards (user_id, card_id, quantity) values (u[14], c[i], 20);
    end loop;
    for i in 11..16 loop
      insert into public.user_cards (user_id, card_id, quantity) values (u[14], c[i], 1);
    end loop;
    perform pg_temp.revisar(u[14]);
    r := r || ('9 legendarias distintas (con muchas copias) y 6 comunes no llegan a 10|ninguno|' || pg_temp.tiene(u[14], f_ley));
    perform public.grant_cards_to_user(u[14], jsonb_build_array(jsonb_build_object('card_id', c[10], 'quantity', 1)));
    r := r || ('La décima (una variante legendaria) la otorga al entregarla, con el gancho de 1.3|10|' || pg_temp.tiene(u[14], f_ley));
    r := r || ('Una rareza que no existe se rechaza|La regla de la medalla no es válida.|' ||
      pg_temp.err(format('pg_temp.familia(''X'', ''card_count'', array[1], %L::jsonb)', '{"rarity":"mitica"}')));
    r := r || ('card_count sin rareza sigue contando todas|true|' ||
      public.medal_rule_met(u[14], '{"type":"card_count","threshold":16}')::text);

    -- ======================== 7. LA FECHA DE INICIO ========================
    update public.game_settings set medals_count_since = public.game_now() - interval '1 day' where id = true;
    insert into public.forge_runs (user_id, game_day, input_cards, outcome, created_at) values
      (u[30], public.game_day(), '[]', 'rare', public.game_now() - interval '10 days'),
      (u[30], public.game_day(), '[]', 'fail', public.game_now() - interval '10 days');
    perform pg_temp.trueque(u[30], u[29], c[11], 0, 'aceptado', public.game_now() - interval '10 days');
    insert into public.coin_ledger (user_id, amount, reason, created_at) values (u[30], 3000, 'daily_correct', public.game_now() - interval '10 days');
    insert into public.shop_purchases (user_id, item_id, price_paid, game_day, created_at) values (u[30], v_pack_item, 1, public.game_day() - 10, public.game_now() - interval '10 days');
    perform pg_temp.retos(u[30], 25, 10);
    insert into public.seasons (name, starts_at, ends_at, closed_at, announced_at)
      values ('P vieja ' || v_s, '2002-01-01', '2002-02-01', public.game_now() - interval '10 days', public.game_now()) returning id into v_temp;
    insert into public.season_user_totals (season_id, user_id, total, final_rank) values (v_temp, u[30], 100, 1);
    perform pg_temp.revisar(u[30]);
    r := r || ('Lo anterior a la fecha de inicio no cuenta en ninguna regla de historial|0|' ||
      (select count(*) from public.user_medals um join public.medals m on m.id = um.medal_id
       where um.user_id = u[30] and public.medal_rule_trigger(m.auto_rule ->> 'type') = 'history'));
    -- Con otra cuenta: completar 100 retos paga además bonos semanales (monedas de hoy).
    insert into public.medal_player_state (user_id, packs_opened) values (u[23], 10)
      on conflict (user_id) do update set packs_opened = 10;
    perform pg_temp.retos(u[23], 100, 40);
    perform pg_temp.revisar(u[23]);
    r := r || ('…pero la racha y los sobres abiertos no dependen de la fecha|100 · 10|' || pg_temp.tiene(u[23], f_racha) || ' · ' || pg_temp.tiene(u[23], f_sobres));
    update public.game_settings set medals_count_since = null where id = true;
    perform pg_temp.revisar(u[30]);
    r := r || ('Con la fecha vacía cuenta todo|1 · 1 · 1 · 1000 · 1 · 25 · 1|' ||
      pg_temp.tiene(u[30], f_forja) || ' · ' || pg_temp.tiene(u[30], f_falla) || ' · ' || pg_temp.tiene(u[30], f_reg) || ' · ' ||
      pg_temp.tiene(u[30], f_coin) || ' · ' || pg_temp.tiene(u[30], f_compra) || ' · ' || pg_temp.tiene(u[30], f_reto) || ' · ' || pg_temp.tiene(u[30], f_camp));

    -- ======================== 8. LA EVALUACIÓN ========================
    -- La primera pasada del admin alcanza a quienes cumplían y nunca habían pedido su revisión; la segunda ya no otorga nada.
    for f_x in select unnest(array[f_forja, f_reg, f_coin, f_camp]) loop
      perform public.admin_reevaluate_medal_family(f_x);
    end loop;
    i := (select count(*) from public.user_medals);
    perform pg_temp.revisar(u[30]); perform pg_temp.revisar(u[8]);
    for f_x in select unnest(array[f_forja, f_reg, f_coin, f_camp]) loop
      perform public.admin_reevaluate_medal_family(f_x);
    end loop;
    r := r || ('Volver a revisar (jugador y admin) no duplica nada|0|' || ((select count(*) from public.user_medals) - i));
    delete from public.user_medals um using public.medals m where um.medal_id = m.id and m.family_id = f_coin;
    perform public.admin_reevaluate_medal_family(f_coin);
    r := r || ('«Volver a evaluar ahora» cubre las reglas nuevas para todos|1000 · 1000,5000|' || pg_temp.tiene(u[15], f_coin) || ' · ' || pg_temp.tiene(u[16], f_coin));

    f_x := pg_temp.familia('P Cinco minutos', 'forge_successes', array[2]);
    perform pg_temp.revisar(u[2]);
    insert into public.forge_runs (user_id, game_day, input_cards, outcome) values (u[2], public.game_day(), '[]', 'rare');
    r := r || ('Antes de 5 minutos no se vuelve a revisar|0 · ninguno|' || (pg_temp.como(u[2], 'public.evaluate_my_medals()')::text) || ' · ' || pg_temp.tiene(u[2], f_x));
    update public.medal_player_state set evaluated_at = public.game_now() - interval '6 minutes' where user_id = u[2];
    txt := pg_temp.como(u[2], 'public.evaluate_my_medals()')::text;
    r := r || ('Pasados 5 minutos sí, y dice cuántas otorgó|1 · 2|' || txt || ' · ' || pg_temp.tiene(u[2], f_x));

    f_x := pg_temp.familia('P Apagada', 'forge_successes', array[1]);
    update public.medals set is_active = false, level_active = false where family_id = f_x;
    perform pg_temp.revisar(u[2]);
    r := r || ('Una medalla desactivada no se entrega|ninguno|' || pg_temp.tiene(u[2], f_x));

    f_x := pg_temp.familia('P Rota', 'forge_successes', array[1]);
    select id into v_medal from public.medals where family_id = f_x;
    execute format($f$create function public.zz_prueba_falla() returns trigger language plpgsql as $t$
      begin if new.medal_id = %L then raise exception 'falla a propósito'; end if; return new; end $t$ $f$, v_medal);
    execute 'create trigger zz_prueba_falla before insert on public.user_medals for each row execute function public.zz_prueba_falla()';
    f_forja := pg_temp.familia('P Sana', 'forge_successes', array[1]);
    txt := pg_temp.revisar(u[2]);
    r := r || ('Si una medalla falla, no hay error, las demás se otorgan y nada se deshace|1 · ninguno · 1 · 1|' || txt || ' · ' ||
      pg_temp.tiene(u[2], f_x) || ' · ' || pg_temp.tiene(u[2], f_forja) || ' · ' ||
      (select coalesce(string_agg(m.level_value::text, ',' order by m.level_value), 'ninguno') from public.user_medals um
         join public.medals m on m.id = um.medal_id join public.medal_families f on f.id = m.family_id
         where um.user_id = u[2] and f.name = 'P Forjador'));
    execute 'drop trigger zz_prueba_falla on public.user_medals';
    execute 'drop function public.zz_prueba_falla()';

    -- ======================== 9. PERMISOS ========================
    perform set_config('request.jwt.claim.sub', '', true);
    perform set_config('request.jwt.claims', '', true);
    r := r || ('anon no puede pedir la revisión|permission denied for function evaluate_my_medals|' ||
      pg_temp.con_rol('anon', 'select public.evaluate_my_medals()'));
    r := r || ('Sin sesión pide iniciar sesión|Necesitas iniciar sesión.|' ||
      pg_temp.con_rol('authenticated', 'select public.evaluate_my_medals()'));
    perform set_config('request.jwt.claim.sub', u[2]::text, true);
    r := r || ('Un jugador no usa las funciones internas ni pone los sobres en 0|permission denied for function medal_metric · permission denied for function admin_reset_packs_opened · permission denied for function medal_rule_met|' ||
      pg_temp.con_rol('authenticated', format('select public.medal_metric(%L, ''packs_opened'')', u[2])) || ' · ' ||
      pg_temp.con_rol('authenticated', 'select public.admin_reset_packs_opened()') || ' · ' ||
      pg_temp.con_rol('authenticated', format('select public.medal_rule_met(%L, ''{}''::jsonb)', u[2])));
    r := r || ('Nadie del navegador lee ni cambia la tabla nueva|permission denied for table medal_player_state · permission denied for table medal_player_state · permission denied for table medal_player_state|' ||
      pg_temp.con_rol('anon', 'select * from public.medal_player_state') || ' · ' ||
      pg_temp.con_rol('authenticated', 'select * from public.medal_player_state') || ' · ' ||
      pg_temp.con_rol('authenticated', 'update public.medal_player_state set packs_opened = 999'));

    -- Deshace TODO lo de arriba (rollback interno a propósito).
    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;
      end if;
  end;

  r := r || ('Sin datos: cuentas de prueba que quedaron|0|' || (select count(*) from auth.users where email like 'regla-%@example.invalid'));
  r := r || ('Sin datos: medallas, entregas y contadores son los de antes|' || v_antes || '|' ||
             (select count(*) from public.medals) || ' · ' || (select count(*) from public.user_medals) || ' · ' ||
             (select count(*) from public.medal_player_state));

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

select * from pg_temp.prueba_reglas();
