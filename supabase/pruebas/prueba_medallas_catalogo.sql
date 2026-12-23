-- ============================================================================
-- PRUEBA: medallas por conseguir (1.3.E, migración 20261118000000_medal_catalog).
-- Para el SQL Editor de PRUEBAS. NO DEJA DATOS: todo corre dentro de un bloque que siempre se deshace (rollback interno
-- provocado a propósito). Dentro de ese bloque apaga las medallas reales y crea cuentas, cartas y familias de mentira.
--
--   1. La visibilidad que puso la migración.
--   2. Los tres modos para una cuenta sin medallas (y que de una secreta no salga nada más que el ícono).
--   3. Al ganar: la secreta y la oculta pasan a verse.
--   4. Nunca una barra llena sin su medalla (entrega inmediata; el límite de 5 minutos sigue igual).
--   5. Las cifras de cada regla y la fecha de inicio de los conteos.
--   6. Cada quien ve lo suyo, permisos, el admin y la genérica.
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

-- Una familia de prueba. Cada nivel lleva la descripción «DESC <familia> <valor>». En las manuales el valor solo cuenta
-- niveles.
create or replace function pg_temp.familia(p_nombre text, p_tipo text, p_valores integer[], p_vis text default null,
  p_orden integer default 10, p_params jsonb default '{}', p_premio uuid default null, p_icono text default null)
returns uuid
language sql
as $$
  select public.admin_save_medal_family(null, jsonb_strip_nulls(jsonb_build_object(
    'name', p_nombre, 'rule_type', p_tipo, 'rule_params', p_params, 'visibility', p_vis, 'sort_order', p_orden, 'icon_url', p_icono,
    'levels', (select jsonb_agg(jsonb_build_object('value', v, 'description', 'DESC ' || p_nombre || ' ' || v,
                                                   'reward_card_id', p_premio) order by v) from unnest(p_valores) v))));
$$;

-- Lo que ve un jugador en «Por conseguir».
create or replace function pg_temp.cat(p_uid uuid)
returns jsonb
language sql
as $$ select pg_temp.como(p_uid, 'public.get_my_medal_catalog()'); $$;

-- De una familia visible: «cifra de meta» («— de —» si no tiene contador).
create or replace function pg_temp.ver(p_cat jsonb, p_familia text)
returns text
language sql
as $$
  select coalesce((select coalesce(e ->> 'value', '—') || ' de ' || coalesce(e ->> 'target', '—')
                   from jsonb_array_elements(p_cat -> 'families') e where e ->> 'family_name' = p_familia), 'no sale');
$$;

create or replace function pg_temp.nivel(p_cat jsonb, p_familia text)
returns text
language sql
as $$
  select coalesce((select e ->> 'name' from jsonb_array_elements(p_cat -> 'families') e where e ->> 'family_name' = p_familia), 'no sale');
$$;

-- Qué niveles de una familia tiene un jugador (su posición).
create or replace function pg_temp.tiene(p_uid uuid, p_family uuid)
returns text
language sql
as $$
  select coalesce(string_agg(m.level_order::text, ',' order by m.level_order), 'ninguno')
  from public.user_medals um join public.medals m on m.id = um.medal_id
  where um.user_id = p_uid and m.family_id = p_family;
$$;

create or replace function pg_temp.prueba_catalogo()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $$
declare
  v_s text := substr(md5(random()::text), 1, 6);
  u uuid[] := array(select gen_random_uuid() from generate_series(1, 12));
  s1 uuid := gen_random_uuid();
  c uuid[] := array(select gen_random_uuid() from generate_series(1, 8));
  v_icono text := 'https://x.supabase.co/storage/v1/object/public/card-images/medals/' || gen_random_uuid() || '.png';
  f_vis uuid; f_sec uuid; f_ocu uuid; f_man uuid; f_camp uuid; f_off uuid; f_sin uuid; f_nueva uuid; f_premio uuid; f_cartas uuid;
  f_x uuid;
  v_medal uuid;
  v_leg uuid;
  v_antes text;
  v_marca timestamptz;
  j jsonb; j2 jsonb; txt text;
  i integer;
  r text[] := '{}';
begin
  v_antes := (select count(*) from public.medals) || ' · ' || (select count(*) from public.user_medals) || ' · ' ||
             (select count(*) from public.medal_families);

  begin
    -- ======================== 1. LO QUE PUSO LA MIGRACIÓN ========================
    r := r || ('Cada familia pedida quedó con su modo|ninguna|' || coalesce((
      select string_agg(f.name || '=' || f.visibility, ', ' order by f.name)
      from public.medal_families f
      join (values ('Destructor', 'secreta'), ('Samaritano', 'secreta'), ('Dragón', 'secreta'), ('Beta', 'oculta'), ('Artista', 'oculta'),
                   ('Coleccionista', 'visible'), ('Forjador', 'visible'), ('Racha', 'visible'), ('Campeón de temporada', 'visible'),
                   ('Sobreadicto', 'visible'), ('Trueque', 'visible'), ('Mercader', 'visible'), ('Cazaleyendas', 'visible'),
                   ('Sabiondo', 'visible'), ('Patreon', 'visible')) p (nombre, modo) on lower(f.name) = lower(p.nombre)
      where f.visibility <> p.modo), 'ninguna'));

    -- ===== Datos de mentira (todo se deshace al final) =====
    update public.medals set is_active = false, level_active = false;
    update public.game_settings set medals_count_since = null, medal_generic_icon_url = null, variant_draw_weight = 1,
      challenges_tabs_enabled = '{"daily":true,"weekly":true,"cycle":true,"season":true,"shop":true,"forge":true}';
    for i in 1..12 loop
      insert into auth.users (id, email, raw_user_meta_data) values (u[i], 'catalogo-' || u[i] || '@example.invalid', '{"full_name":"Prueba"}');
    end loop;
    insert into public.card_sets (id, name, slug, is_active, released_at) values (s1, 'CAT ' || v_s, 'cat-' || v_s, true, public.game_now() - interval '1 day');
    for i in 1..8 loop
      insert into public.cards (id, set_id, slug, name, rarity, power, sort_order, is_active)
      values (c[i], s1, 'cat-' || v_s || '-' || i, 'CAT ' || v_s || ' ' || i, (case when i <= 4 then 'legendaria' else 'comun' end)::public.card_rarity, 1, 99700 + i, true);
    end loop;

    f_vis := pg_temp.familia('ZQ Visible', 'forge_successes', array[2, 5], 'visible', 1);
    f_man := pg_temp.familia('ZQ Manual', null, array[1], 'visible', 2);
    f_camp := pg_temp.familia('ZQ Campeon', 'season_rank', array[1], 'visible', 3);
    f_sec := pg_temp.familia('ZQ Secreta', 'daily_completed', array[3, 6], 'secreta', 4, '{}', null, v_icono);
    f_ocu := pg_temp.familia('ZQ Oculta', 'trade_partners', array[1, 2], 'oculta', 5);
    f_off := pg_temp.familia('ZQ Apagada', 'forge_successes', array[1], 'visible', 6);
    update public.medal_families set is_active = false where id = f_off;
    perform public.medal_family_recompute(f_off);
    f_sin := pg_temp.familia('ZQ SinNiveles', 'daily_completed', array[1], 'secreta', 7);
    update public.medals set level_active = false, is_active = false where family_id = f_sin;

    -- ======================== 2. SIN NINGUNA MEDALLA ========================
    j := pg_temp.cat(u[1]);
    r := r || ('Visible: sale el primer nivel con su cifra y su meta|0 de 2 · ZQ Visible|' || pg_temp.ver(j, 'ZQ Visible') || ' · ' || pg_temp.nivel(j, 'ZQ Visible'));
    r := r || ('…con su descripción|DESC ZQ Visible 2|' || coalesce((select e ->> 'description' from jsonb_array_elements(j -> 'families') e where e ->> 'family_name' = 'ZQ Visible'), '—'));
    r := r || ('Manual y campeón de temporada: sin contador|— de — · — de —|' || pg_temp.ver(j, 'ZQ Manual') || ' · ' || pg_temp.ver(j, 'ZQ Campeon'));
    r := r || ('Las visibles salen en el orden del admin|ZQ Visible, ZQ Manual, ZQ Campeon|' ||
      coalesce((select string_agg(e.x ->> 'family_name', ', ' order by e.o) from jsonb_array_elements(j -> 'families') with ordinality e (x, o)), 'nada'));
    r := r || ('Oculta, apagada y sin niveles activos: no salen|no sale · no sale · no sale|' ||
      pg_temp.ver(j, 'ZQ Oculta') || ' · ' || pg_temp.ver(j, 'ZQ Apagada') || ' · ' || pg_temp.ver(j, 'ZQ SinNiveles'));
    r := r || ('Secreta sin ganar: una sola entrada, solo «order» e «icon_url»|1 · icon_url, order · 1|' ||
      jsonb_array_length(j -> 'secrets') || ' · ' ||
      coalesce((select string_agg(k, ', ' order by k) from jsonb_object_keys(j -> 'secrets' -> 0) k), '—') || ' · ' ||
      coalesce(j -> 'secrets' -> 0 ->> 'order', '—'));
    r := r || ('…y su ícono|' || v_icono || '|' || coalesce(j -> 'secrets' -> 0 ->> 'icon_url', '—'));
    txt := j::text;
    r := r || ('…en TODA la respuesta no hay nombre, descripción, regla ni ids de la secreta|limpia|' ||
      case when position('ZQ Secreta' in txt) = 0 and position('DESC ZQ Secreta' in txt) = 0 and position('daily_completed' in txt) = 0
             and position(f_sec::text in txt) = 0
             and not exists (select 1 from public.medals m where m.family_id = f_sec and (position(m.id::text in txt) > 0 or position(m.slug in txt) > 0))
           then 'limpia' else 'SE FILTRA' end);
    r := r || ('Con nada pendiente no entrega nada|0 · 0|' || coalesce(j ->> 'awarded', '—') || ' · ' || (select count(*) from public.user_medals where user_id = u[1]));

    f_nueva := pg_temp.familia('ZQ Nueva con regla', 'shop_purchases', array[99]);
    f_x := pg_temp.familia('ZQ Nueva manual', null, array[1]);
    r := r || ('Familia nueva sin elegir: con regla, visible; manual, oculta|visible · oculta|' ||
      (select visibility from public.medal_families where id = f_nueva) || ' · ' || (select visibility from public.medal_families where id = f_x));
    delete from public.medals where family_id in (f_nueva, f_x);
    delete from public.medal_families where id in (f_nueva, f_x);

    -- ======================== 3. AL GANAR ========================
    perform pg_temp.retos(u[2], 3);
    j := pg_temp.cat(u[2]);
    r := r || ('Secreta: al cumplir el primer nivel se entrega y pasa a verse|1 · 3 de 6 · ZQ Secreta II · 0|' ||
      (j ->> 'awarded') || ' · ' || pg_temp.ver(j, 'ZQ Secreta') || ' · ' || pg_temp.nivel(j, 'ZQ Secreta') || ' · ' || jsonb_array_length(j -> 'secrets'));
    r := r || ('…a quien no la ganó le sigue saliendo solo el ícono|1 · no sale|' ||
      jsonb_array_length(pg_temp.cat(u[1]) -> 'secrets') || ' · ' || pg_temp.ver(pg_temp.cat(u[1]), 'ZQ Secreta'));
    perform pg_temp.trueque(u[3], u[4], c[5], 1);
    j := pg_temp.cat(u[3]);
    r := r || ('Oculta: al ganarla se ve el siguiente nivel|1 de 2|' || pg_temp.ver(j, 'ZQ Oculta'));
    perform pg_temp.trueque(u[3], u[5], c[5], 1);
    j := pg_temp.cat(u[3]);
    r := r || ('Con todos los niveles ganados ya no sale en «Por conseguir»|1,2 · no sale|' || pg_temp.tiene(u[3], f_ocu) || ' · ' || pg_temp.ver(j, 'ZQ Oculta'));
    f_x := pg_temp.familia('ZQ Arte', null, array[1, 2], 'oculta', 8);
    select id into v_medal from public.medals where family_id = f_x and level_order = 1;
    perform public.admin_give_medal(u[6], v_medal, null);
    j := pg_temp.cat(u[6]);
    r := r || ('Manual oculta con un nivel entregado: sale el siguiente como pendiente|ZQ Arte II · — de —|' || pg_temp.nivel(j, 'ZQ Arte') || ' · ' || pg_temp.ver(j, 'ZQ Arte'));
    update public.medal_families set is_active = false where id = f_x;
    perform public.medal_family_recompute(f_x);
    r := r || ('Familia apagada después de ganarla: no sale|no sale|' || pg_temp.ver(pg_temp.cat(u[6]), 'ZQ Arte'));

    -- ======================== 4. NUNCA UNA BARRA LLENA SIN MEDALLA ========================
    j := pg_temp.como(u[7], 'public.evaluate_my_medals()');
    select evaluated_at into v_marca from public.medal_player_state where user_id = u[7];
    insert into public.forge_runs (user_id, game_day, input_cards, outcome) values (u[7], public.game_day(), '[]', 'common'), (u[7], public.game_day(), '[]', 'common');
    r := r || ('El límite de 5 minutos sigue: recién revisado, evaluate_my_medals no hace nada|0 · ninguno|' ||
      pg_temp.como(u[7], 'public.evaluate_my_medals()')::text || ' · ' || pg_temp.tiene(u[7], f_vis));
    j := public.medal_evaluate_player(u[7], false);
    r := r || ('La revisión sin entregar solo cuenta lo pendiente|1 · 0|' || (j ->> 'pending') || ' · ' || (select count(*) from public.user_medals where user_id = u[7]));
    j := pg_temp.cat(u[7]);
    r := r || ('La pantalla sí la entrega de una vez y muestra el siguiente|1 · 1 · 2 de 5|' || (j ->> 'awarded') || ' · ' || pg_temp.tiene(u[7], f_vis) || ' · ' || pg_temp.ver(j, 'ZQ Visible'));
    r := r || ('…sin mover la marca de los 5 minutos|true|' || (select (evaluated_at = v_marca)::text from public.medal_player_state where user_id = u[7]));
    r := r || ('…y al volver a abrirla no entrega otra vez|0|' || (pg_temp.cat(u[7]) ->> 'awarded'));

    -- Una carta de recompensa cuenta para las cartas en la misma llamada (la de cartas va ANTES en el orden).
    f_cartas := pg_temp.familia('ZQ Cartas', 'card_count', array[1, 9], 'visible', 0);
    f_premio := pg_temp.familia('ZQ Premio', 'forge_failures', array[1], 'visible', 9, '{}', c[8]);
    insert into public.forge_runs (user_id, game_day, input_cards, outcome) values (u[8], public.game_day(), '[]', 'fail');
    j := pg_temp.cat(u[8]);
    r := r || ('Encadenado: la carta de recompensa completa Cartas en la misma llamada|1 · 1 · 1 de 9|' ||
      pg_temp.tiene(u[8], f_premio) || ' · ' || pg_temp.tiene(u[8], f_cartas) || ' · ' || pg_temp.ver(j, 'ZQ Cartas'));
    delete from public.user_medals where medal_id in (select id from public.medals where family_id in (f_cartas, f_premio));
    update public.medals set is_active = false, level_active = false where family_id in (f_cartas, f_premio);

    -- ======================== 5. LAS CIFRAS ========================
    update public.medals set is_active = false, level_active = false;
    perform pg_temp.familia('C forjas', 'forge_successes', array[999], 'visible', 1);
    perform pg_temp.familia('C fallos', 'forge_failures', array[999], 'visible', 2);
    perform pg_temp.familia('C racha', 'streak_best', array[999], 'visible', 3);
    perform pg_temp.familia('C sobres', 'packs_opened', array[999], 'visible', 4);
    perform pg_temp.familia('C trueques', 'trade_partners', array[999], 'visible', 5);
    perform pg_temp.familia('C regalos', 'gift_recipients', array[999], 'visible', 6);
    perform pg_temp.familia('C monedas', 'coins_earned', array[99999], 'visible', 7);
    perform pg_temp.familia('C compras', 'shop_purchases', array[999], 'visible', 8);
    perform pg_temp.familia('C retos', 'daily_completed', array[999], 'visible', 9);
    perform pg_temp.familia('C cartas', 'card_count', array[999], 'visible', 10);
    perform pg_temp.familia('C leyendas', 'card_count', array[999], 'visible', 11, '{"rarity":"legendaria"}');

    insert into public.forge_runs (user_id, game_day, input_cards, outcome) values
      (u[9], public.game_day(), '[]', 'common'), (u[9], public.game_day(), '[]', 'common'), (u[9], public.game_day(), '[]', 'fail');
    insert into public.medal_player_state (user_id, packs_opened) values (u[9], 7);
    perform pg_temp.retos(u[9], 4);
    perform pg_temp.trueque(u[9], u[10], c[5], 1);
    perform pg_temp.trueque(u[9], u[11], c[5], 0);
    perform public.grant_coins(u[9], 120, 'daily_correct', 'daily', 'prueba', null);
    perform public.grant_coins(u[9], 900, 'admin_adjust', 'admin', 'prueba', null);
    insert into public.shop_items (kind, title, ref_id, price, active) values ('legendary', 'CAT legendaria', c[1], 1, true) returning id into v_leg;
    j := pg_temp.como(u[9], format('public.buy_shop_item(%L)', v_leg));
    insert into public.user_cards (user_id, card_id, quantity) values (u[9], c[2], 3), (u[9], c[5], 1)
      on conflict (user_id, card_id) do update set quantity = excluded.quantity;

    j := pg_temp.cat(u[9]);
    txt := pg_temp.ver(j, 'C forjas') || ' · ' || pg_temp.ver(j, 'C fallos') || ' · ' || pg_temp.ver(j, 'C racha') || ' · ' ||
           pg_temp.ver(j, 'C sobres') || ' · ' || pg_temp.ver(j, 'C trueques') || ' · ' || pg_temp.ver(j, 'C regalos') || ' · ' ||
           pg_temp.ver(j, 'C monedas') || ' · ' || pg_temp.ver(j, 'C compras') || ' · ' || pg_temp.ver(j, 'C retos') || ' · ' ||
           pg_temp.ver(j, 'C cartas') || ' · ' || pg_temp.ver(j, 'C leyendas');
    r := r || ('Cada cifra es la de su regla|2 de 999 · 1 de 999 · 4 de 999 · 7 de 999 · 2 de 999 · 1 de 999 · 120 de 99999 · 1 de 999 · 4 de 999 · 3 de 999 · 2 de 999|' || txt);
    r := r || ('…y es la misma con la que se evalúa (medal_value = medal_metric)|2 · 1 · 4 · 7 · 2 · 1 · 120 · 1 · 4|' ||
      (select string_agg(public.medal_metric(u[9], t.x)::text, ' · ' order by t.o) from unnest(array['forge_successes','forge_failures',
        'streak_best','packs_opened','trade_partners','gift_recipients','coins_earned','shop_purchases','daily_completed']) with ordinality t (x, o)));

    r := r || ('Otro jugador ve SUS cifras, no las ajenas|0 de 999 · 0 de 999 · 0 de 99999|' ||
      pg_temp.ver(pg_temp.cat(u[12]), 'C forjas') || ' · ' || pg_temp.ver(pg_temp.cat(u[12]), 'C retos') || ' · ' || pg_temp.ver(pg_temp.cat(u[12]), 'C monedas'));

    update public.game_settings set medals_count_since = public.game_now() + interval '30 days';
    j := pg_temp.cat(u[9]);
    r := r || ('Fecha en el futuro: forjas, fallos, intercambios, regalos, monedas, compras y retos en 0|0 de 999 · 0 de 999 · 0 de 999 · 0 de 999 · 0 de 99999 · 0 de 999 · 0 de 999|' ||
      pg_temp.ver(j, 'C forjas') || ' · ' || pg_temp.ver(j, 'C fallos') || ' · ' || pg_temp.ver(j, 'C trueques') || ' · ' || pg_temp.ver(j, 'C regalos') || ' · ' ||
      pg_temp.ver(j, 'C monedas') || ' · ' || pg_temp.ver(j, 'C compras') || ' · ' || pg_temp.ver(j, 'C retos'));
    r := r || ('…racha, sobres y cartas conservan su valor (no usan la fecha)|4 de 999 · 7 de 999 · 3 de 999 · 2 de 999|' ||
      pg_temp.ver(j, 'C racha') || ' · ' || pg_temp.ver(j, 'C sobres') || ' · ' || pg_temp.ver(j, 'C cartas') || ' · ' || pg_temp.ver(j, 'C leyendas'));
    update public.game_settings set medals_count_since = null;

    r := r || ('En ninguna cuenta de prueba hay una barra llena sin medalla|0|' ||
      (select count(*) from unnest(u) x (id), lateral jsonb_array_elements(pg_temp.cat(x.id) -> 'families') e
       where (e ->> 'value')::integer >= (e ->> 'target')::integer));

    -- ======================== 6. PERMISOS, ADMIN Y GENÉRICA ========================
    r := r || ('La función no recibe parámetros|0|' || (select pronargs from pg_proc where pronamespace = 'public'::regnamespace and proname = 'get_my_medal_catalog'));
    r := r || ('Sin sesión no se puede llamar|permission denied for function get_my_medal_catalog|' ||
      pg_temp.con_rol('anon', 'select public.get_my_medal_catalog()'));
    r := r || ('Un jugador no puede pedir la cifra ni la evaluación de otro|permission denied for function medal_value · permission denied for function medal_evaluate_player · permission denied for function medal_metric|' ||
      pg_temp.con_rol('authenticated', format('select public.medal_value(%L, ''{"type":"card_count"}''::jsonb)', u[9])) || ' · ' ||
      pg_temp.con_rol('authenticated', format('select public.medal_evaluate_player(%L)', u[9])) || ' · ' ||
      pg_temp.con_rol('authenticated', format('select public.medal_metric(%L, ''forge_successes'')', u[9])));
    r := r || ('Las familias siguen sin leerse desde el navegador|permission denied for table medal_families|' ||
      pg_temp.con_rol('authenticated', 'select visibility from public.medal_families'));

    select id into f_x from public.medal_families where name = 'C forjas';
    select id into v_medal from public.medals where family_id = f_x;
    perform public.admin_save_medal_family(f_x, jsonb_build_object('name', 'C forjas', 'rule_type', 'forge_successes', 'visibility', 'secreta',
      'levels', jsonb_build_array(jsonb_build_object('id', v_medal, 'value', 999))));
    txt := (select visibility from public.medal_families where id = f_x);
    perform public.admin_save_medal_family(f_x, jsonb_build_object('name', 'C forjas', 'rule_type', 'forge_successes',
      'levels', jsonb_build_array(jsonb_build_object('id', v_medal, 'value', 999))));
    r := r || ('El admin cambia el modo, y guardar sin decirlo no lo cambia|secreta · secreta|' || txt || ' · ' || (select visibility from public.medal_families where id = f_x));
    r := r || ('Un modo que no existe se rechaza|La visibilidad tiene que ser visible, secreta u oculta.|' ||
      pg_temp.err(format('public.admin_save_medal_family(%L, %L::jsonb)', f_x,
        jsonb_build_object('name', 'C forjas', 'visibility', 'otra', 'levels', jsonb_build_array(jsonb_build_object('id', v_medal, 'value', 999))))));

    begin
      update public.game_settings set medal_generic_icon_url = 'https://otro.sitio/icono.svg';
      txt := 'se aceptó';
    exception when check_violation then
      txt := 'rechazada';
    end;
    update public.game_settings set medal_generic_icon_url = v_icono;
    r := r || ('La genérica solo admite un archivo de la carpeta de medallas, y la función la devuelve|rechazada · ' || v_icono || '|' ||
      txt || ' · ' || coalesce(pg_temp.cat(u[1]) ->> 'generic_icon_url', '—'));

    -- Deshace TODO lo de arriba (rollback interno a propósito).
    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;
      end if;
  end;

  r := r || ('Sin datos: cuentas de prueba que quedaron|0|' || (select count(*) from auth.users where email like 'catalogo-%@example.invalid'));
  r := r || ('Sin datos: medallas, entregas y familias son las de antes|' || v_antes || '|' ||
             (select count(*) from public.medals) || ' · ' || (select count(*) from public.user_medals) || ' · ' ||
             (select count(*) from public.medal_families));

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

select * from pg_temp.prueba_catalogo();
