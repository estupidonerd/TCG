-- ============================================================================
-- PRUEBA: reinicio y premio de cierre de la beta (migración 20261128000000_beta_reward). Para el SQL Editor de PRUEBAS.
-- NO DEJA DATOS. Ejecuta el premio DE VERDAD sobre todas las cuentas del proyecto, pero dentro de un bloque que
-- SIEMPRE se deshace: al terminar, todo queda como estaba. No lo corras en producción.
-- Usa cuentas y cartas inventadas (@example.invalid) para las cifras. Puede tardar.
--
--   1. Estructura y permisos.   2. Cuándo se niega.          3. La vista previa coincide con lo que pasa.
--   4. Cartas, monedas, sobres. 5. El reinicio del progreso. 6. Medallas.
--   7. Los sobres BetaRewards.  8. El escudo de bienvenida y el popup.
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

create or replace function pg_temp.err_sentencia(p_uid uuid, p_sql text)
returns text
language plpgsql
as $fn$
begin
  perform set_config('request.jwt.claim.sub', p_uid::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  begin
    execute 'set local role authenticated';
    execute p_sql;
    execute 'reset role';
    return 'sin error';
  exception when others then
    execute 'reset role';
    return sqlerrm;
  end;
end;
$fn$;

-- El error de una llamada del admin (sin sesión de jugador), o «sin error».
create or replace function pg_temp.err(p_sql text)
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

create or replace function pg_temp.saldo(p_uid uuid)
returns integer
language sql
as $fn$
  select coalesce((select balance from public.user_wallets where user_id = p_uid), 0);
$fn$;

create or replace function pg_temp.cartas(p_uid uuid)
returns integer
language sql
as $fn$
  select coalesce(sum(quantity), 0)::integer from public.user_cards where user_id = p_uid;
$fn$;

create or replace function pg_temp.sobres_regalados(p_uid uuid)
returns text
language sql
as $fn$
  select coalesce(string_agg(gp.quantity::text, '+' order by gp.quantity desc), 'ninguno')
  from public.gifts g join public.gift_batches b on b.id = g.batch_id join public.gift_batch_packs gp on gp.batch_id = b.id
  where g.user_id = p_uid and g.status = 'pending';
$fn$;

create or replace function pg_temp.prueba_premio_beta()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $$
declare
  v_tag text := substr(md5(random()::text), 1, 8);
  adm uuid := gen_random_uuid();
  a uuid := gen_random_uuid();
  b uuid := gen_random_uuid();
  c uuid := gen_random_uuid();
  ban uuid := gen_random_uuid();
  nueva uuid := gen_random_uuid();
  s_beta uuid := gen_random_uuid();
  s_otra uuid := gen_random_uuid();
  c_comun uuid := gen_random_uuid();
  c_legend uuid := gen_random_uuid();
  c_premio uuid := gen_random_uuid();
  c_manual uuid := gen_random_uuid();
  p_beta uuid;
  p_mala uuid;
  m_auto uuid;
  m_manual uuid;
  m_patreon uuid;
  v_beta uuid;
  v_mazo uuid;
  v_trade uuid;
  v_shop uuid;
  v_cosmetico uuid;
  v_temporada uuid;
  v_regla uuid := gen_random_uuid();
  v_fila uuid;
  v_previa jsonb;
  v_resumen jsonb;
  v_antes_cuentas integer;
  v_antes_logs integer;
  v_antes_cartas bigint;
  v_antes_modo text;
  v_antes_armado boolean;
  v_real record;
  v_abiertas integer;
  v_malas integer;
  v_carta jsonb;
  v_primera text;
  v_segunda text;
  v_i integer;
  r text[] := '{}';
begin
  select count(*) into v_antes_cuentas from public.profiles;
  select count(*) into v_antes_logs from public.beta_reward_log;
  select coalesce(sum(quantity), 0) into v_antes_cartas from public.user_cards;
  select access_mode, beta_reward_armed into v_antes_modo, v_antes_armado from public.game_settings where id = true;

  -- ======================== 1. ESTRUCTURA Y PERMISOS ========================
  r := r || ('Las cuatro tablas, sin permisos para anon ni authenticated|0|' || (select count(*) from unnest(array['beta_reward_log', 'beta_reward_removed', 'beta_reward_released', 'beta_reward_backup']) t
    where has_any_column_privilege('anon', 'public.' || t, 'select,insert,update') or has_any_column_privilege('authenticated', 'public.' || t, 'select,insert,update')));
  r := r || ('anon no ejecuta ninguna función nueva|0|' || (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace
    and (p.proname like 'beta\_reward%' or p.proname in ('player_beta_reward', 'claim_welcome_shield')) and has_function_privilege('anon', p.oid, 'execute')));
  r := r || ('El jugador solo ejecuta las dos suyas|claim_welcome_shield,player_beta_reward|' || (select string_agg(p.proname, ',' order by p.proname) from pg_proc p
    where p.pronamespace = 'public'::regnamespace and (p.proname like 'beta\_reward%' or p.proname in ('player_beta_reward', 'claim_welcome_shield'))
      and has_function_privilege('authenticated', p.oid, 'execute')));

  begin
    delete from public.beta_reward_log;
    delete from public.beta_reward_backup;
    delete from public.beta_reward_removed;
    delete from public.beta_reward_released;

    insert into auth.users (id, email, raw_user_meta_data)
    select x.id, 'temp-' || x.nombre || '-' || v_tag || '@example.invalid', jsonb_build_object('full_name', 'PB ' || x.nombre)
    from (values (adm, 'adm'), (a, 'a'), (b, 'b'), (c, 'c'), (ban, 'ban'), (nueva, 'nueva')) x(id, nombre);
    update public.profiles set created_at = timestamptz '2026-11-01 12:00:00+00' where id in (adm, a, b, c, ban);
    update public.profiles set created_at = timestamptz '2026-12-10 12:00:00+00' where id = nueva;
    update public.profiles set is_admin = true where id = adm;
    update public.profiles set banned_until = current_date + 30 where id = ban;

    insert into public.card_sets (id, name, slug, is_active) values (s_beta, 'PB beta ' || v_tag, 'pbb-' || v_tag, true), (s_otra, 'PB otra ' || v_tag, 'pbo-' || v_tag, true);
    insert into public.cards (id, set_id, slug, name, rarity, power, sort_order, is_active) values
      (c_comun, s_beta, 'pb-c-' || v_tag, 'PB común', 'comun', 1, 99701, true),
      (c_legend, s_otra, 'pb-l-' || v_tag, 'PB legendaria', 'legendaria', 1, 99702, true),
      (c_premio, s_otra, 'pb-p-' || v_tag, 'PB premio beta', 'rara', 1, 99703, true),
      (c_manual, s_otra, 'pb-m-' || v_tag, 'PB premio manual', 'rara', 1, 99704, true);
    insert into public.pack_types (name, cards_count, rarity_weights, allowed_set_ids)
      values ('PB BetaRewards ' || v_tag, 2, '{"comun":100}', array[s_beta]) returning id into p_beta;
    insert into public.pack_types (name, cards_count, rarity_weights, allowed_set_ids)
      values ('PB Malo ' || v_tag, 1, '{"comun":90,"legendaria":10}', array[s_beta, s_otra]) returning id into p_mala;

    -- La medalla Beta con su carta, y una automática, una manual y una de Patreon previas.
    select id into v_beta from public.medals where slug = 'beta';
    update public.medals set reward_card_id = c_premio, is_active = true where id = v_beta;
    update public.cards set is_medal_reward = true where id = c_premio;
    insert into public.medals (slug, name, is_automatic, auto_rule) values ('pb-auto-' || v_tag, 'PB automática ' || v_tag, true, '{"type":"card_count","threshold":100000}') returning id into m_auto;
    insert into public.medals (slug, name, is_automatic, reward_card_id) values ('pb-manual-' || v_tag, 'PB manual ' || v_tag, false, c_manual) returning id into m_manual;
    update public.cards set is_medal_reward = true where id = c_manual;
    insert into public.medals (slug, name, is_automatic, auto_rule) values ('pb-patreon-' || v_tag, 'PB Patreon ' || v_tag, true, '{"type":"card_count","threshold":100000}') returning id into m_patreon;
    update public.patron_tier_medals set medal_id = m_patreon where game_tier = 'gratis';
    -- Las medallas automáticas de colección del proyecto se apagan SOLO durante la prueba: al entregar la carta Beta se
    -- otorgan las que ya se cumplan (el camino normal de 1.3) y cambiarían las cifras.
    update public.medals set is_active = false
    where is_automatic and id not in (m_auto, m_patreon) and auto_rule ->> 'type' in ('card_count', 'specific_cards');
    insert into public.user_medals (user_id, medal_id) values (a, m_auto), (a, m_manual), (a, m_patreon), (ban, m_auto);
    update public.profiles set featured_medal_id = m_auto where id = a;

    -- Cartas: A 31 con una legendaria x3 · B 36 sin legendaria · C 5 · la baneada 20.
    insert into public.user_cards (user_id, card_id, quantity, public_quantity) values
      (a, c_comun, 28, 5), (a, c_legend, 3, 0), (b, c_comun, 36, 0), (c, c_comun, 5, 0), (ban, c_comun, 20, 0);

    -- Mazo de A e intercambio pendiente de A a B.
    insert into public.decks (user_id, name, is_complete) values (a, 'PB mazo', true) returning id into v_mazo;
    insert into public.deck_cards (deck_id, card_id, quantity) values (v_mazo, c_comun, 2);
    insert into public.trades (sender_id, receiver_id, status, expires_at) values (a, b, 'pendiente', now() + interval '3 days') returning id into v_trade;
    insert into public.trade_items (trade_id, user_id, card_id, quantity) values (v_trade, a, c_comun, 1);

    -- Progreso de A.
    perform public.grant_coins(a, 500, 'admin_gift', 'prueba', null, null);
    perform public.grant_coins(ban, 70, 'admin_gift', 'prueba', null, null);
    insert into public.user_items (user_id, item_key, quantity) values (a, 'shield', 2), (a, 'forge_token', 1), (ban, 'shield', 2);
    insert into public.daily_rounds (day, question_count) values (date '2026-11-20', 5) on conflict (day) do nothing;
    insert into public.daily_attempts (user_id, day, completed_at) values (a, date '2026-11-20', now());
    insert into public.shield_uses (user_id, day) values (a, date '2026-11-21');
    insert into public.weekly_cards (week_start, card_id, chosen_by) values (date '2026-11-19', c_comun, 'admin') on conflict (week_start) do nothing;
    insert into public.weekly_claims (user_id, week_start) values (a, date '2026-11-19');
    insert into public.forge_runs (user_id, game_day, input_cards, outcome) values (a, date '2026-11-20', '[]', 'fail');
    insert into public.shop_items (kind, title, price, global_sold) values ('shield', 'PB escudo ' || v_tag, 10, 1) returning id into v_shop;
    insert into public.shop_purchases (user_id, item_id, price_paid, game_day) values (a, v_shop, 10, date '2026-11-20');
    insert into public.cosmetics (kind, name, back_url) values ('back', 'PB dorso ' || v_tag, 'https://ejemplo.invalid/d.png') returning id into v_cosmetico;
    insert into public.user_cosmetics (user_id, cosmetic_id, source) values (a, v_cosmetico, 'shop');
    insert into public.user_equipped_cosmetics (user_id, back_id) values (a, v_cosmetico);
    -- Cerrada y en el año 2000: no se cruza con la temporada que haya abierta.
    insert into public.seasons (name, starts_at, ends_at) values ('PB ' || v_tag, timestamptz '2000-01-01 12:00:00+00', timestamptz '2000-01-02 12:00:00+00') returning id into v_temporada;
    insert into public.season_user_totals (season_id, user_id, total) values (v_temporada, a, 40);
    insert into public.medal_player_state (user_id, packs_opened) values (a, 7) on conflict (user_id) do update set packs_opened = 7;
    perform public.admin_save_pack_rule(adm, v_regla, jsonb_build_object('name', 'PB ' || v_tag, 'pack_type_id', p_beta, 'audience', 'list',
      'cadence', 'every_days', 'every_days', 1, 'quantity', 1), array['temp-a-' || v_tag || '@example.invalid']);
    select id into v_fila from public.pack_rule_players where rule_id = v_regla and user_id = a;
    update public.pack_rule_players set stored_count = 3, next_due_at = public.game_now() - interval '10 days' where id = v_fila;
    insert into public.pack_offers (user_id, player_row_id, good_position) values (a, v_fila, 1);
    perform public.create_gift_batch(adm, 'PB viejo', null, null, jsonb_build_array(jsonb_build_object('card_id', c_legend, 'quantity', 1)),
      'emails', '{}'::text[], false, '[]'::jsonb, array[a]);

    -- ======================== 2. CUÁNDO SE NIEGA ========================
    update public.game_settings set access_mode = 'closed', beta_reward_armed = false where id = true;
    r := r || ('Con el interruptor apagado se niega|El interruptor del premio está apagado.|' || pg_temp.err(format('select public.beta_reward_run(%L, %L)', adm, p_beta)));
    r := r || ('Y la vista previa sigue funcionando|true|' || (public.beta_reward_preview(p_beta) -> 'totals' ->> 'accounts' is not null)::text);
    update public.game_settings set access_mode = 'open', beta_reward_armed = true where id = true;
    r := r || ('En modo Abierto se niega|El juego tiene que estar en modo «Cerrado».|' || pg_temp.err(format('select public.beta_reward_run(%L, %L)', adm, p_beta)));
    update public.game_settings set access_mode = 'closed' where id = true;
    r := r || ('Con un sobre que puede dar legendarias se niega|Ese tipo de sobre puede dar legendarias: pon el peso de legendaria en 0.|' || pg_temp.err(format('select public.beta_reward_run(%L, %L)', adm, p_mala)));
    update public.pack_types set rarity_weights = '{"comun":90,"epica":10}', allowed_set_ids = array[s_beta, s_otra] where id = p_mala;
    r := r || ('También si le falta una rareza con peso|Ese tipo de sobre puede dar legendarias: tiene peso en «epica» y no hay cartas de esa rareza.|' || pg_temp.err(format('select public.beta_reward_run(%L, %L)', adm, p_mala)));
    r := r || ('Con un tipo que no existe se niega|Ese tipo de sobre no existe.|' || pg_temp.err(format('select public.beta_reward_run(%L, %L)', adm, gen_random_uuid())));
    update public.medals set reward_card_id = null where id = v_beta;
    r := r || ('Sin carta en la medalla Beta se niega|La medalla Beta tiene que estar activa y tener una carta de recompensa activa.|' || pg_temp.err(format('select public.beta_reward_run(%L, %L)', adm, p_beta)));
    update public.medals set reward_card_id = c_premio where id = v_beta;
    r := r || ('Alguien que no es admin no puede|No autorizado: se requiere acceso de administrador.|' || pg_temp.err(format('select public.beta_reward_run(%L, %L)', a, p_beta)));
    r := r || ('Un jugador no llama la ejecución|permission denied for function beta_reward_run|' || pg_temp.err_sentencia(a, format('select public.beta_reward_run(%L, %L)', a, p_beta)));

    -- ======================== 3. LA VISTA PREVIA ========================
    v_previa := public.beta_reward_preview(p_beta);
    r := r || ('Vista previa de A|31 · 5 · 1 · 310 · true|' || (select concat_ws(' · ', x ->> 'cards_before', x ->> 'packs', x ->> 'leftover', x ->> 'coins', x ->> 'had_legendary')
      from jsonb_array_elements(v_previa -> 'accounts') x where (x ->> 'user_id')::uuid = a));
    r := r || ('La baneada y la cuenta nueva no están|0|' || (select count(*) from jsonb_array_elements(v_previa -> 'accounts') x where (x ->> 'user_id')::uuid in (ban, nueva)));
    r := r || ('Sin impedimentos|[]|' || (v_previa -> 'blockers')::text);

    v_resumen := public.beta_reward_run(adm, p_beta);
    r := r || ('El resumen coincide con la vista previa|' ||
      concat_ws(' · ', v_previa -> 'totals' ->> 'accounts', v_previa -> 'totals' ->> 'packs', v_previa -> 'totals' ->> 'coins', v_previa -> 'totals' ->> 'legendary',
        v_previa -> 'totals' ->> 'cards', v_previa -> 'totals' ->> 'gifts', v_previa -> 'reset' ->> 'decks', v_previa -> 'reset' ->> 'pending_trades') || '|' ||
      concat_ws(' · ', v_resumen ->> 'accounts', v_resumen ->> 'packs', v_resumen ->> 'coins', v_resumen ->> 'legendary',
        v_resumen ->> 'cards_removed', v_resumen ->> 'gifts', v_resumen ->> 'decks', v_resumen ->> 'trades'));

    -- ======================== 4. CARTAS, MONEDAS Y SOBRES ========================
    r := r || ('A: 310 monedas (10 + 300), 5 sobres|310 · 5|' || pg_temp.saldo(a) || ' · ' || pg_temp.sobres_regalados(a));
    r := r || ('B: 100 monedas, 6 sobres en dos regalos|100 · 5+1|' || pg_temp.saldo(b) || ' · ' || pg_temp.sobres_regalados(b));
    r := r || ('C: 150 monedas (50 + 100), sin regalo|150 · ninguno|' || pg_temp.saldo(c) || ' · ' || pg_temp.sobres_regalados(c));
    r := r || ('A se queda solo con la carta Beta y la de su medalla manual|PB premio beta x1, PB premio manual x1|' ||
      (select string_agg(k.name || ' x' || uc.quantity, ', ' order by k.name) from public.user_cards uc join public.cards k on k.id = uc.card_id where uc.user_id = a));
    r := r || ('B y C: solo la carta Beta|1 · 1|' || pg_temp.cartas(b) || ' · ' || pg_temp.cartas(c));
    r := r || ('Lo quitado a A quedó anotado|31 · 31|' || (select sum(quantity_removed) from public.beta_reward_removed where user_id = a) || ' · ' ||
      (select cards_before from public.beta_reward_log where user_id = a));
    r := r || ('El libro dice beta_reward y beta_reset, con el saldo anterior|310 · -500|' ||
      (select amount from public.coin_ledger where user_id = a and reason = 'beta_reward') || ' · ' || (select amount from public.coin_ledger where user_id = a and reason = 'beta_reset'));
    r := r || ('Los motivos no cuentan para temporada ni medallas|false false|' || (select bool_or(counts_for_season)::text || ' ' || bool_or(counts_for_medals)::text from public.coin_reasons where reason in ('beta_reward', 'beta_reset')));
    r := r || ('La baneada no cambió nada|20 · 70 · 2 · 1 · ninguno|' || concat_ws(' · ', pg_temp.cartas(ban), pg_temp.saldo(ban),
      (select quantity from public.user_items where user_id = ban and item_key = 'shield'), (select count(*) from public.user_medals where user_id = ban), pg_temp.sobres_regalados(ban)));

    -- ======================== 5. EL REINICIO ========================
    r := r || ('Mazo de A vacío, y su contenido guardado|0 · false · 1|' || (select count(*) from public.deck_cards where deck_id = v_mazo) || ' · ' ||
      (select is_complete::text from public.decks where id = v_mazo) || ' · ' || (select count(*) from public.beta_reward_released where ref_id = v_mazo and tipo = 'mazo'));
    r := r || ('El intercambio quedó rechazado, oculto para los dos y guardado|rechazado · true · true · 1|' ||
      (select status || ' · ' || hidden_by_sender::text || ' · ' || hidden_by_receiver::text from public.trades where id = v_trade) || ' · ' ||
      (select count(*) from public.beta_reward_released where ref_id = v_trade and tipo = 'intercambio'));
    r := r || ('A: un solo escudo, sin forjas extra|1 · 0|' || coalesce((select quantity from public.user_items where user_id = a and item_key = 'shield'), 0) || ' · ' ||
      (select count(*) from public.user_items where user_id = a and item_key = 'forge_token'));
    r := r || ('A: sin retos, escudos usados, semanas, forjas, skins, equipo, compras ni temporada|0 0 0 0 0 0 0 0|' || concat_ws(' ',
      (select count(*) from public.daily_attempts where user_id = a), (select count(*) from public.shield_uses where user_id = a),
      (select count(*) from public.weekly_claims where user_id = a), (select count(*) from public.forge_runs where user_id = a),
      (select count(*) from public.user_cosmetics where user_id = a), (select count(*) from public.user_equipped_cosmetics where user_id = a),
      (select count(*) from public.shop_purchases where user_id = a), (select count(*) from public.season_user_totals where user_id = a)));
    r := r || ('Stock vendido en 0 y contador de sobres en 0|0 · 0|' || (select global_sold from public.shop_items where id = v_shop) || ' · ' ||
      (select packs_opened from public.medal_player_state where user_id = a));
    r := r || ('El regalo viejo quedó anulado|cancelled|' || (select g.status from public.gifts g join public.gift_batches gb on gb.id = g.batch_id where g.user_id = a and gb.title = 'PB viejo'));
    r := r || ('Sobres acumulados en 0, sin elección pendiente y la regla igual|0 · 0 · true|' || (select stored_count from public.pack_rule_players where id = v_fila) || ' · ' ||
      (select count(*) from public.pack_offers where user_id = a and status = 'pending') || ' · ' || (select is_active::text from public.pack_rules where id = v_regla));
    -- Primero entra (eso suma lo vencido) y después se mira.
    perform pg_temp.como(a, 'public.get_my_pack_schedules()');
    r := r || ('Y lo vencido no vuelve a sumarse al entrar|0 · true|' || (select stored_count || ' · ' || (next_due_at > public.game_now())::text from public.pack_rule_players where id = v_fila));
    r := r || ('Lo borrado de A quedó guardado|daily_attempts,forge_runs,gifts,medal_player_state,pack_offers,pack_rule_players,profiles,season_user_totals,shield_uses,shop_purchases,trades,user_cards,user_cosmetics,user_equipped_cosmetics,user_items,user_medals,user_wallets,weekly_claims|' ||
      (select string_agg(distinct tabla, ',' order by tabla) from public.beta_reward_backup where user_id = a));

    -- ======================== 6. MEDALLAS ========================
    r := r || ('A: se va la automática; quedan la manual, la de Patreon y la Beta|Beta,PB Patreon,PB manual|' ||
      -- La medalla Beta se reconoce por su id: en cada proyecto puede tener otro nombre.
      (select string_agg(x.nombre, ',' order by x.nombre collate "C") from (
        select case when m.id = v_beta then 'Beta' else replace(m.name, ' ' || v_tag, '') end as nombre
        from public.user_medals um join public.medals m on m.id = um.medal_id where um.user_id = a) x));
    r := r || ('La destacada que se borró quedó en blanco|sin destacada|' || coalesce((select featured_medal_id::text from public.profiles where id = a), 'sin destacada'));
    r := r || ('El contador de medallas empieza de nuevo|true|' || (select (medals_count_since is not null and medals_count_since >= now() - interval '1 day')::text from public.game_settings where id = true)
      );
    r := r || ('El interruptor se apagó solo|false|' || (select beta_reward_armed::text from public.game_settings where id = true));
    update public.game_settings set beta_reward_armed = true where id = true;
    r := r || ('Correrlo dos veces se niega y no cambia nada|El premio ya se ejecutó. Es de una sola vez. · 310|' || pg_temp.err(format('select public.beta_reward_run(%L, %L)', adm, p_beta)) || ' · ' || pg_temp.saldo(a));

    -- ======================== 7. LOS SOBRES ========================
    v_abiertas := 0;
    v_malas := 0;
    for v_i in 1..200 loop
      v_carta := public.open_pack_for_user(c, p_beta);
      v_abiertas := v_abiertas + 1;
      v_malas := v_malas + (select count(*) from jsonb_array_elements(v_carta -> 'cards') x
        where x ->> 'rarity' = 'legendaria' or (x ->> 'card_id')::uuid <> c_comun);
    end loop;
    r := r || ('200 sobres de prueba: solo su expansión y nunca legendaria ni la carta Beta|200 · 0|' || v_abiertas || ' · ' || v_malas);

    -- El tipo BetaRewards que ya exista en este proyecto (si hay).
    select pt.id, pt.name, pt.allowed_set_ids,
      (select string_agg(s.name, ' + ') from public.card_sets s where s.id = any (pt.allowed_set_ids)) as expansiones
    into v_real
    from public.pack_types pt where pt.name ilike '%beta%' and pt.id not in (p_beta, p_mala) and pt.archived_at is null order by pt.name limit 1;
    if v_real.id is null then
      r := r || ('Tu tipo BetaRewards|no hay ninguno con «beta» en el nombre: no se comprobó|no hay ninguno con «beta» en el nombre: no se comprobó'::text);
    elsif public.beta_reward_pack_problem(v_real.id) is not null then
      r := r || ('Tu tipo «' || v_real.name || '» sirve para el premio|sirve|' || public.beta_reward_pack_problem(v_real.id));
    else
      v_malas := 0;
      for v_i in 1..200 loop
        v_carta := public.open_pack_for_user(c, v_real.id);
        v_malas := v_malas + (select count(*) from jsonb_array_elements(v_carta -> 'cards') x join public.cards k on k.id = (x ->> 'card_id')::uuid
          where k.rarity = 'legendaria' or k.set_id <> all (v_real.allowed_set_ids) or k.is_medal_reward);
      end loop;
      r := r || ('Tu tipo «' || v_real.name || '» (' || v_real.expansiones || '): 200 aperturas sin legendarias ni otras expansiones|0|' || v_malas);
    end if;

    -- ======================== 8. POPUP Y ESCUDO DE BIENVENIDA ========================
    r := r || ('El popup de A recibe sus cifras|31 · 5 · 1 · 6 · 310 · true|' || (select concat_ws(' · ', v ->> 'cards_before', v ->> 'packs_granted', v ->> 'leftover_cards', v ->> 'cards_per_pack', v ->> 'coins_granted', v ->> 'had_legendary')
      from pg_temp.como(a, 'public.player_beta_reward()') v));
    r := r || ('La baneada y la cuenta nueva no reciben nada|true true|' || (pg_temp.como(ban, 'public.player_beta_reward()') is null)::text || ' ' || (pg_temp.como(nueva, 'public.player_beta_reward()') is null)::text);
    r := r || ('Con el juego Cerrado no hay escudo de bienvenida|false|' || (pg_temp.como(nueva, 'public.claim_welcome_shield()') #>> '{}'));
    update public.game_settings set access_mode = 'open' where id = true;
    v_primera := pg_temp.como(nueva, 'public.claim_welcome_shield()') #>> '{}';
    v_segunda := pg_temp.como(nueva, 'public.claim_welcome_shield()') #>> '{}';
    r := r || ('Cuenta nueva: la primera vez sí, la segunda no, y queda con 1|true · false · 1|' || coalesce(v_primera, 'nada') || ' · ' || coalesce(v_segunda, 'nada') || ' · ' ||
      coalesce((select quantity::text from public.user_items where user_id = nueva and item_key = 'shield'), 'sin escudo'));
    r := r || ('Una cuenta de la beta no recibe el de bienvenida|false · 1|' || (pg_temp.como(a, 'public.claim_welcome_shield()') #>> '{}') || ' · ' ||
      (select quantity from public.user_items where user_id = a and item_key = 'shield'));
    -- En dos pasos: dentro de una sola consulta, la cuenta todavía vería las filas de antes del borrado.
    perform public.delete_user_account(a, 'system');
    r := r || ('Borrar una cuenta se lleva lo guardado de ella|0|' || (select count(*) from public.beta_reward_backup where user_id = a));

    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;
      end if;
  end;

  r := r || ('Sin datos: las mismas cuentas, cartas y registro|' || v_antes_cuentas || ' · ' || v_antes_cartas || ' · ' || v_antes_logs || '|' ||
    (select count(*) from public.profiles) || ' · ' || (select coalesce(sum(quantity), 0) from public.user_cards) || ' · ' || (select count(*) from public.beta_reward_log));
  r := r || ('Sin datos: el modo y el interruptor como estaban|' || v_antes_modo || ' ' || v_antes_armado::text || '|' ||
    (select access_mode || ' ' || beta_reward_armed::text from public.game_settings where id = true));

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

select * from pg_temp.prueba_premio_beta();
