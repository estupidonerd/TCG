-- ============================================================================
-- MEDICIÓN: cuánto tarda «Por conseguir» (get_my_medal_catalog) con un jugador de mucho historial.
-- Para el SQL Editor de PRUEBAS. NO DEJA DATOS: todo se deshace al final. Usa las medallas reales del proyecto.
-- El jugador de mentira: 5.000 forjas, 1.000 días de retos, 3.000 intercambios con 200 personas, 20.000 movimientos de
-- monedas, 2.000 compras y 300 cartas distintas.
-- ============================================================================

create or replace function pg_temp.medir_catalogo()
returns table (que text, milisegundos numeric, detalle text)
language plpgsql
as $$
declare
  v_s text := substr(md5(random()::text), 1, 6);
  u uuid := gen_random_uuid();
  otros uuid[] := array(select gen_random_uuid() from generate_series(1, 200));
  s1 uuid := gen_random_uuid();
  c uuid[] := array(select gen_random_uuid() from generate_series(1, 300));
  v_item uuid;
  j jsonb;
  t0 timestamptz;
  t numeric;
  v_suma numeric;
  i integer;
  q text[] := '{}';
  ms numeric[] := '{}';
  d text[] := '{}';
begin
  begin
    insert into auth.users (id, email, raw_user_meta_data) values (u, 'costo-' || u || '@example.invalid', '{"full_name":"Costo"}');
    for i in 1..200 loop
      insert into auth.users (id, email, raw_user_meta_data) values (otros[i], 'costo-' || otros[i] || '@example.invalid', '{"full_name":"Costo"}');
    end loop;
    insert into public.card_sets (id, name, slug, is_active, released_at) values (s1, 'COSTO ' || v_s, 'costo-' || v_s, true, public.game_now() - interval '1 day');
    insert into public.cards (id, set_id, slug, name, rarity, power, sort_order, is_active)
    select c[g], s1, 'costo-' || v_s || '-' || g, 'COSTO ' || v_s || ' ' || g,
           (case when g % 20 = 0 then 'legendaria' else 'comun' end)::public.card_rarity, 1, 100000 + g, true
    from generate_series(1, 300) g;
    insert into public.user_cards (user_id, card_id, quantity) select u, c[g], 1 from generate_series(1, 300) g;

    insert into public.forge_runs (user_id, game_day, input_cards, outcome)
    select u, public.game_day() - (g % 700), '[]', case when g % 3 = 0 then 'fail' else 'rare' end from generate_series(1, 5000) g;
    insert into public.daily_rounds (day, question_count) select public.game_day() - g, 3 from generate_series(1, 1000) g on conflict (day) do nothing;
    insert into public.daily_attempts (user_id, day, started_at, completed_at, current_position)
    select u, public.game_day() - g, public.game_now() - make_interval(days => g), public.game_now() - make_interval(days => g), 3
    from generate_series(1, 1000) g;
    with t as (
      insert into public.trades (sender_id, receiver_id, status, resolved_at)
      select u, otros[1 + g % 200], 'aceptado', public.game_now() - make_interval(hours => g) from generate_series(1, 3000) g
      returning id
    )
    insert into public.trade_items (trade_id, user_id, card_id, quantity) select t.id, u, c[1], 1 from t;
    insert into public.coin_ledger (user_id, amount, reason, created_at)
    select u, 5, 'daily_correct', public.game_now() - make_interval(hours => g) from generate_series(1, 20000) g;
    insert into public.shop_items (kind, title, ref_id, price, active) values ('legendary', 'COSTO ' || v_s, c[20], 1, false) returning id into v_item;
    insert into public.shop_purchases (user_id, item_id, price_paid, game_day)
    select u, v_item, 1, public.game_day() - (g % 700) from generate_series(1, 2000) g;
    -- Historial de los demás, para que las tablas no sean solo de este jugador.
    insert into public.coin_ledger (user_id, amount, reason)
    select otros[1 + g % 200], 5, 'daily_correct' from generate_series(1, 40000) g;
    insert into public.forge_runs (user_id, game_day, input_cards, outcome)
    select otros[1 + g % 200], public.game_day(), '[]', 'rare' from generate_series(1, 20000) g;

    perform set_config('request.jwt.claim.sub', u::text, true);
    perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);

    t0 := clock_timestamp();
    j := public.get_my_medal_catalog();
    t := extract(epoch from clock_timestamp() - t0) * 1000;
    q := q || 'Primera vez: entrega todo lo atrasado'::text; ms := ms || round(t, 1);
    d := d || ('entregó ' || (j ->> 'awarded') || ' medallas');

    v_suma := 0;
    for i in 1..10 loop
      t0 := clock_timestamp();
      j := public.get_my_medal_catalog();
      v_suma := v_suma + extract(epoch from clock_timestamp() - t0) * 1000;
    end loop;
    q := q || 'Normal: abrir /medallas sin nada pendiente (promedio de 10)'::text; ms := ms || round(v_suma / 10, 1);
    d := d || (jsonb_array_length(j -> 'families') || ' familias por conseguir, ' || jsonb_array_length(j -> 'secrets') || ' secretas');

    -- Peor caso: queda algo pendiente en TODAS las reglas, así que en cada llamada se calculan todas las cifras.
    for i in 1..12 loop
      perform public.admin_save_medal_family(null, jsonb_build_object('name', 'COSTO ' || v_s || ' ' || i, 'visibility', 'visible',
        'rule_type', (array['forge_successes','forge_failures','streak_best','packs_opened','trade_partners','gift_recipients',
                            'coins_earned','shop_purchases','daily_completed','card_count','card_count','season_rank'])[i],
        'rule_params', case when i = 11 then '{"rarity":"legendaria"}'::jsonb else '{}'::jsonb end,
        'levels', jsonb_build_array(jsonb_build_object('value', case when i = 12 then 1 else 999999 end))));
    end loop;
    v_suma := 0;
    for i in 1..10 loop
      t0 := clock_timestamp();
      j := public.get_my_medal_catalog();
      v_suma := v_suma + extract(epoch from clock_timestamp() - t0) * 1000;
    end loop;
    q := q || 'Peor caso normal: las 12 cifras pendientes (promedio de 10)'::text; ms := ms || round(v_suma / 10, 1);
    d := d || (jsonb_array_length(j -> 'families') || ' familias por conseguir');

    v_suma := 0;
    for i in 1..10 loop
      t0 := clock_timestamp();
      perform public.get_my_medals();
      v_suma := v_suma + extract(epoch from clock_timestamp() - t0) * 1000;
    end loop;
    q := q || 'Para comparar: get_my_medals (lo que ya carga la pantalla)'::text; ms := ms || round(v_suma / 10, 1); d := d || ''::text;

    raise exception 'DESHACER_PRUEBA';
  exception when others then
    if sqlerrm <> 'DESHACER_PRUEBA' then raise; end if;
  end;

  return query select q[k], ms[k], d[k] from generate_subscripts(q, 1) k order by k;
end;
$$;

select * from pg_temp.medir_catalogo();
