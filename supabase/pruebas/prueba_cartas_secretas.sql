-- ============================================================================
-- PRUEBA: cartas secretas (2.19, migración 20261029000000_secret_cards) y anillos de progreso.
-- Para el SQL Editor de PRUEBAS. NO DEJA DATOS: todo corre dentro de un bloque que siempre se deshace
-- (rollback interno provocado a propósito). Crea tres cuentas de mentira (A, B y C) y cartas y expansiones de mentira
-- dentro de ese bloque; apaga las cartas reales SOLO dentro del bloque para que los sorteos solo vean las de mentira.
--
--   1. LO MÁS IMPORTANTE, sin regresiones: con CERO cartas marcadas is_secret, las ocho funciones reemplazadas
--      (create_trade, la carta de la semana, la forja, la carta misteriosa de la tienda y el premio por defecto de la
--      temporada) se comportan exactamente igual que antes: mismos errores, mismas cartas excluidas. La versión
--      «anterior» se arma en el momento a partir de la nueva, devolviéndole la comprobación vieja de variant_of.
--   2. La regla central is_card_secret y los anillos (player_collection_progress): 2/5, 3/6, 2/4, el grupo especial,
--      el grupo principal en 0, el grupo de solo secretas y lo que NO viaja al navegador.
--   3. Intercambios: una secreta no se puede pedir (mismo error que una variante, la tenga o no la otra persona), sí se
--      puede ofrecer; un intercambio pendiente que pide una carta que luego se marca secreta se acepta o se cancela
--      como siempre; quien tiene la carta la sigue viendo y ofreciendo.
--   4. Carta de la semana, forja y carta misteriosa excluyen las secretas; una semana ya sorteada no cambia.
--   5. Permisos: las funciones nuevas para authenticated y service_role, nada abierto a anon ni a PUBLIC.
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

-- Igual, pero sin cambiar de rol (para llamar también a las copias «anteriores», que viven en pg_temp).
create or replace function pg_temp.como_sr(p_uid uuid, p_sql text)
returns jsonb
language plpgsql
as $$
declare
  v jsonb;
begin
  perform set_config('request.jwt.claim.sub', p_uid::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  begin
    execute 'select to_jsonb(' || p_sql || ')' into v;
    return v;
  exception when others then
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

create or replace function pg_temp.err_sr(p_uid uuid, p_sql text)
returns text
language sql
as $$
  select coalesce(pg_temp.como_sr(p_uid, p_sql) ->> '__error', 'sin error');
$$;

-- Llama como un navegador SIN sesión (auth.uid() nulo), con el rol authenticated.
create or replace function pg_temp.err_sin_sesion(p_sql text)
returns text
language plpgsql
as $$
declare
  v jsonb;
begin
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claims', '', true);
  begin
    execute 'set local role authenticated';
    execute 'select to_jsonb(' || p_sql || ')' into v;
    execute 'reset role';
    return 'sin error';
  exception when others then
    execute 'reset role';
    return sqlerrm;
  end;
end;
$$;

-- Ejecuta una llamada, devuelve su error (o «sin error») y SIEMPRE deshace lo que hizo.
create or replace function pg_temp.probar(p_uid uuid, p_sql text)
returns text
language plpgsql
as $$
declare
  v text := 'sin error';
begin
  begin
    perform set_config('request.jwt.claim.sub', p_uid::text, true);
    perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
    execute 'select ' || p_sql;
    raise exception 'REVERTIR_PROBAR';
  exception when others then
    if sqlerrm <> 'REVERTIR_PROBAR' then
      v := sqlerrm;
    end if;
  end;
  return v;
end;
$$;

-- «tengo/total» de una expansión en los anillos de un jugador, o «sin anillo».
create or replace function pg_temp.anillo(p_uid uuid, p_slug text)
returns text
language sql
as $$
  select coalesce(
    (select (e ->> 'have') || '/' || (e ->> 'total')
     from jsonb_array_elements(case when jsonb_typeof(pg_temp.como(p_uid, 'public.player_collection_progress()')) = 'array'
                                    then pg_temp.como(p_uid, 'public.player_collection_progress()') else '[]'::jsonb end) e
     where e ->> 'slug' = p_slug),
    'sin anillo');
$$;

create or replace function pg_temp.crear_viejas()
returns void
language plpgsql
as $f$
declare
  d text;
  v_oid oid;
begin
  -- create_trade: la versión nueva con la comprobación anterior de variant_of
  select oid into v_oid from pg_proc where proname = 'create_trade' and pronamespace = 'public'::regnamespace;
  d := pg_get_functiondef(v_oid);
  d := replace(d, 'FUNCTION public.create_trade(', 'FUNCTION pg_temp.old_create_trade(');
  if position($s$if public.is_card_secret(v_card_id) then$s$ in d) = 0 then raise exception 'No se encontró la comprobación nueva en create_trade'; end if;
  d := replace(d, $s$if public.is_card_secret(v_card_id) then$s$, $s$if exists (select 1 from public.cards where id = v_card_id and variant_of is not null) then$s$);
  execute d;
  -- ensure_weekly_card: la versión nueva con la comprobación anterior de variant_of
  select oid into v_oid from pg_proc where proname = 'ensure_weekly_card' and pronamespace = 'public'::regnamespace;
  d := pg_get_functiondef(v_oid);
  d := replace(d, 'FUNCTION public.ensure_weekly_card(', 'FUNCTION pg_temp.old_ensure_weekly_card(');
  if position($s$and not public.is_card_secret(c.id)$s$ in d) = 0 then raise exception 'No se encontró la comprobación nueva en ensure_weekly_card'; end if;
  d := replace(d, $s$and not public.is_card_secret(c.id)$s$, $s$and c.variant_of is null$s$);
  execute d;
  -- admin_set_weekly_card: la versión nueva con la comprobación anterior de variant_of
  select oid into v_oid from pg_proc where proname = 'admin_set_weekly_card' and pronamespace = 'public'::regnamespace;
  d := pg_get_functiondef(v_oid);
  d := replace(d, 'FUNCTION public.admin_set_weekly_card(', 'FUNCTION pg_temp.old_admin_set_weekly_card(');
  if position($s$if public.is_card_secret(p_card_id) then
      raise exception '%', case when v_card.variant_of is not null then 'Una variante no puede ser la carta de la semana.' else 'Una carta secreta no puede ser la carta de la semana.' end;$s$ in d) = 0 then raise exception 'No se encontró la comprobación nueva en admin_set_weekly_card'; end if;
  d := replace(d, $s$if public.is_card_secret(p_card_id) then
      raise exception '%', case when v_card.variant_of is not null then 'Una variante no puede ser la carta de la semana.' else 'Una carta secreta no puede ser la carta de la semana.' end;$s$, $s$if v_card.variant_of is not null then
      raise exception 'Una variante no puede ser la carta de la semana.';$s$);
  execute d;
  -- admin_week_overview: la versión nueva con la comprobación anterior de variant_of
  select oid into v_oid from pg_proc where proname = 'admin_week_overview' and pronamespace = 'public'::regnamespace;
  d := pg_get_functiondef(v_oid);
  d := replace(d, 'FUNCTION public.admin_week_overview(', 'FUNCTION pg_temp.old_admin_week_overview(');
  if position($s$not public.is_card_secret(c.id) and c.rarity in$s$ in d) = 0 then raise exception 'No se encontró la comprobación nueva en admin_week_overview'; end if;
  d := replace(d, $s$not public.is_card_secret(c.id) and c.rarity in$s$, $s$c.variant_of is null and c.rarity in$s$);
  execute d;
  -- forge_compute_weights: la versión nueva con la comprobación anterior de variant_of
  select oid into v_oid from pg_proc where proname = 'forge_compute_weights' and pronamespace = 'public'::regnamespace;
  d := pg_get_functiondef(v_oid);
  d := replace(d, 'FUNCTION public.forge_compute_weights(', 'FUNCTION pg_temp.old_forge_compute_weights(');
  if position($s$not public.is_card_secret(c.id) and c.rarity = $s$ in d) = 0 then raise exception 'No se encontró la comprobación nueva en forge_compute_weights'; end if;
  d := replace(d, $s$not public.is_card_secret(c.id) and c.rarity = $s$, $s$c.variant_of is null and c.rarity = $s$);
  execute d;
  -- forge_cards: la versión nueva con la comprobación anterior de variant_of
  select oid into v_oid from pg_proc where proname = 'forge_cards' and pronamespace = 'public'::regnamespace;
  d := pg_get_functiondef(v_oid);
  d := replace(d, 'FUNCTION public.forge_cards(', 'FUNCTION pg_temp.old_forge_cards(');
  if position($s$not public.is_card_secret(c.id)$s$ in d) = 0 then raise exception 'No se encontró la comprobación nueva en forge_cards'; end if;
  d := replace(d, $s$not public.is_card_secret(c.id)$s$, $s$c.variant_of is null$s$);
  execute d;
  -- draw_shop_random_card: la versión nueva con la comprobación anterior de variant_of
  select oid into v_oid from pg_proc where proname = 'draw_shop_random_card' and pronamespace = 'public'::regnamespace;
  d := pg_get_functiondef(v_oid);
  d := replace(d, 'FUNCTION public.draw_shop_random_card(', 'FUNCTION pg_temp.old_draw_shop_random_card(');
  if position($s$not public.is_card_secret(c.id)$s$ in d) = 0 then raise exception 'No se encontró la comprobación nueva en draw_shop_random_card'; end if;
  d := replace(d, $s$not public.is_card_secret(c.id)$s$, $s$c.variant_of is null$s$);
  execute d;
  -- draw_default_season_prize_card: la versión nueva con la comprobación anterior de variant_of
  select oid into v_oid from pg_proc where proname = 'draw_default_season_prize_card' and pronamespace = 'public'::regnamespace;
  d := pg_get_functiondef(v_oid);
  d := replace(d, 'FUNCTION public.draw_default_season_prize_card(', 'FUNCTION pg_temp.old_draw_default_season_prize_card(');
  if position($s$(c.rarity = 'epica' or public.is_card_secret(c.id))$s$ in d) = 0 then raise exception 'No se encontró la comprobación nueva en draw_default_season_prize_card'; end if;
  d := replace(d, $s$(c.rarity = 'epica' or public.is_card_secret(c.id))$s$, $s$(c.rarity = 'epica' or c.variant_of is not null)$s$);
  if position($s$c.rarity = 'rara' and not public.is_card_secret(c.id)$s$ in d) = 0 then raise exception 'No se encontró la comprobación nueva en draw_default_season_prize_card'; end if;
  d := replace(d, $s$c.rarity = 'rara' and not public.is_card_secret(c.id)$s$, $s$c.rarity = 'rara' and c.variant_of is null$s$);
  execute d;
end;
$f$;

create or replace function pg_temp.prueba_cartas_secretas()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $$
declare
  v_s text := substr(md5(random()::text), 1, 6);
  v_a uuid := gen_random_uuid();
  v_b uuid := gen_random_uuid();
  v_c uuid := gen_random_uuid();
  v_p1 uuid := gen_random_uuid();   -- expansión principal
  v_p2 uuid := gen_random_uuid();   -- expansión especial (se oculta hasta tener una carta)
  v_p3 uuid := gen_random_uuid();   -- expansión con una sola carta, secreta
  v_p4 uuid := gen_random_uuid();   -- expansión de los sorteos
  n1 uuid := gen_random_uuid(); n2 uuid := gen_random_uuid(); n3 uuid := gen_random_uuid();
  n4 uuid := gen_random_uuid(); n5 uuid := gen_random_uuid(); vv uuid := gen_random_uuid();
  sp1 uuid := gen_random_uuid(); sp2 uuid := gen_random_uuid(); x1 uuid := gen_random_uuid();
  pc1 uuid := gen_random_uuid(); pc2 uuid := gen_random_uuid();
  pr1 uuid := gen_random_uuid(); pr2 uuid := gen_random_uuid();
  pe1 uuid := gen_random_uuid(); pl1 uuid := gen_random_uuid();
  pv uuid := gen_random_uuid(); pi uuid := gen_random_uuid();
  v_slug1 text; v_j jsonb; v_txt text; v_txt2 text; v_i integer;
  v_trade_p uuid; v_trade_q uuid; v_trade_a uuid;
  v_antes text; v_despues text;
  v_w1 date; v_w2 date; v_w3 date; v_w0 date;
  v_n integer; v_cfg jsonb; v_set_n text[]; v_set_o text[];
  v_activas_antes integer;
  v_oid oid;
  r text[] := '{}';
begin
  select count(*) into v_activas_antes from public.cards where is_active;

  begin
    -- ===== Datos de mentira (todo se deshace al final) =====
    insert into auth.users (id, email, raw_user_meta_data) values
      (v_a, 'secreta-a-' || v_a || '@prueba.local', '{"full_name":"Prueba A"}'),
      (v_b, 'secreta-b-' || v_b || '@prueba.local', '{"full_name":"Prueba B"}'),
      (v_c, 'secreta-c-' || v_c || '@prueba.local', '{"full_name":"Prueba C"}');
    update public.cards set is_active = false;
    update public.card_sets set is_active = false;
    insert into public.card_sets (id, name, slug, is_active, released_at, hide_progress_until_owned) values
      (v_p1, 'CS Principal ' || v_s, 'cs-p-' || v_s, true, timestamptz '2020-01-01', false),
      (v_p2, 'CS Especial ' || v_s, 'cs-e-' || v_s, true, timestamptz '2020-02-01', true),
      (v_p3, 'CS Solo secretas ' || v_s, 'cs-s-' || v_s, true, timestamptz '2020-03-01', false),
      (v_p4, 'CS Sorteos ' || v_s, 'cs-q-' || v_s, true, timestamptz '2020-04-01', false);
    insert into public.cards (id, set_id, slug, name, rarity, power, sort_order, is_active) values
      (n1, v_p1, 'cs-' || v_s || '-n1', 'CS ' || v_s || ' N1', 'comun', 1, 99800, true),
      (n2, v_p1, 'cs-' || v_s || '-n2', 'CS ' || v_s || ' N2', 'comun', 1, 99801, true),
      (n3, v_p1, 'cs-' || v_s || '-n3', 'CS ' || v_s || ' N3', 'comun', 1, 99802, true),
      (n4, v_p1, 'cs-' || v_s || '-n4', 'CS ' || v_s || ' N4', 'comun', 1, 99803, true),
      (n5, v_p1, 'cs-' || v_s || '-n5', 'CS ' || v_s || ' N5', 'comun', 1, 99804, true),
      (sp1, v_p2, 'cs-' || v_s || '-sp1', 'CS ' || v_s || ' SP1', 'comun', 1, 99810, true),
      (sp2, v_p2, 'cs-' || v_s || '-sp2', 'CS ' || v_s || ' SP2', 'comun', 1, 99811, true),
      (pc1, v_p4, 'cs-' || v_s || '-pc1', 'CS ' || v_s || ' PC1', 'comun', 1, 99820, true),
      (pc2, v_p4, 'cs-' || v_s || '-pc2', 'CS ' || v_s || ' PC2', 'comun', 1, 99821, true),
      (pr1, v_p4, 'cs-' || v_s || '-pr1', 'CS ' || v_s || ' PR1', 'rara', 1, 99822, true),
      (pr2, v_p4, 'cs-' || v_s || '-pr2', 'CS ' || v_s || ' PR2', 'rara', 1, 99823, true),
      (pe1, v_p4, 'cs-' || v_s || '-pe1', 'CS ' || v_s || ' PE1', 'epica', 1, 99824, true),
      (pl1, v_p4, 'cs-' || v_s || '-pl1', 'CS ' || v_s || ' PL1', 'legendaria', 1, 99825, true),
      (pi, v_p4, 'cs-' || v_s || '-pi', 'CS ' || v_s || ' PI inactiva', 'comun', 1, 99826, false);
    insert into public.cards (id, set_id, slug, name, rarity, power, sort_order, is_active, variant_of) values
      (vv, v_p1, 'cs-' || v_s || '-vv', 'CS ' || v_s || ' Variante', 'rara', 1, 99805, true, n1),
      (pv, v_p4, 'cs-' || v_s || '-pv', 'CS ' || v_s || ' PV variante', 'rara', 1, 99827, true, pc1);
    insert into public.cards (id, set_id, slug, name, rarity, power, sort_order, is_active, is_secret) values
      (x1, v_p3, 'cs-' || v_s || '-x1', 'CS ' || v_s || ' X1 secreta', 'rara', 1, 99830, true, true);

    -- A tiene n1 y n2; B tiene n1 a n5; C no tiene nada. (3 copias, 2 públicas.)
    perform public.increase_user_card(v_a, n1, 3);
    perform public.increase_user_card(v_a, n2, 3);
    perform public.increase_user_card(v_b, n1, 3);
    perform public.increase_user_card(v_b, n2, 3);
    perform public.increase_user_card(v_b, n3, 3);
    perform public.increase_user_card(v_b, n4, 3);
    perform public.increase_user_card(v_b, n5, 3);
    update public.user_cards set public_quantity = 2 where user_id in (v_a, v_b);

    -- ===== 1. La regla central =====
    r := r || ('is_card_secret: una carta normal no es secreta|false|' || public.is_card_secret(n1));
    r := r || ('…una variante sí lo es (aunque no esté marcada)|true|' || public.is_card_secret(vv));
    r := r || ('…una carta marcada is_secret sí lo es|true|' || public.is_card_secret(x1));
    r := r || ('…una carta que no existe da false (no falla)|false|' || public.is_card_secret(gen_random_uuid()));
    r := r || ('Las columnas nuevas arrancan en false (ninguna carta ni expansión marcada por sí sola)|false · false|' ||
      (exists (select 1 from public.cards where is_secret and id <> x1 and slug like 'cs-' || v_s || '%')) || ' · ' ||
      (exists (select 1 from public.card_sets where hide_progress_until_owned and id not in (v_p2))));

    -- ===== 2. Los anillos =====
    r := r || ('A con 2 de las 5 cartas normales (y una variante que no tiene): ve 2/5|2/5|' || pg_temp.anillo(v_a, 'cs-p-' || v_s));
    r := r || ('B con las 5 normales: ve 5/5|5/5|' || pg_temp.anillo(v_b, 'cs-p-' || v_s));
    r := r || ('C sin ninguna carta: el grupo principal se muestra aunque esté en 0 (0/5)|0/5|' || pg_temp.anillo(v_c, 'cs-p-' || v_s));
    r := r || ('C: el grupo especial no muestra anillo con 0 cartas|sin anillo|' || pg_temp.anillo(v_c, 'cs-e-' || v_s));
    r := r || ('C: un grupo cuya única carta es secreta (y C no la tiene) no muestra anillo|sin anillo|' || pg_temp.anillo(v_c, 'cs-s-' || v_s));
    r := r || ('A: el grupo especial no muestra anillo mientras tenga 0 cartas de él|sin anillo|' || pg_temp.anillo(v_a, 'cs-e-' || v_s));
    perform public.increase_user_card(v_a, sp1, 1);
    r := r || ('…y con la primera carta aparece (1/2)|1/2|' || pg_temp.anillo(v_a, 'cs-e-' || v_s));
    perform public.increase_user_card(v_b, x1, 1);
    r := r || ('B tiene la única carta (secreta marcada a mano) de su grupo: lo ve como 1/1|1/1|' || pg_temp.anillo(v_b, 'cs-s-' || v_s));
    r := r || ('…y ese grupo no aparece para A ni para C (solo tendrían secretas que no tienen)|sin anillo · sin anillo|' ||
      pg_temp.anillo(v_a, 'cs-s-' || v_s) || ' · ' || pg_temp.anillo(v_c, 'cs-s-' || v_s));

    -- Marcar una normal como secreta que A no tiene: A pasa a ver 2/4; B, que la tiene, no pierde nada.
    select string_agg(user_id::text || card_id::text || quantity::text || public_quantity::text, ',' order by user_id, card_id) into v_antes
    from public.user_cards where user_id in (v_a, v_b);
    update public.cards set is_secret = true where id = n5;
    select string_agg(user_id::text || card_id::text || quantity::text || public_quantity::text, ',' order by user_id, card_id) into v_despues
    from public.user_cards where user_id in (v_a, v_b);
    r := r || ('Marcar una carta como secreta no modifica las colecciones de nadie|sí|' || case when v_antes = v_despues then 'sí' else 'no' end);
    r := r || ('…A (que no la tiene) pasa a ver 2/4|2/4|' || pg_temp.anillo(v_a, 'cs-p-' || v_s));
    r := r || ('…B (que la tiene) sigue viendo 5/5, no pierde nada|5/5|' || pg_temp.anillo(v_b, 'cs-p-' || v_s));
    r := r || ('…C (sin cartas) ve 0/4|0/4|' || pg_temp.anillo(v_c, 'cs-p-' || v_s));
    v_j := pg_temp.como(v_a, 'public.player_collection_progress()');
    r := r || ('La respuesta de A no incluye la carta secreta que no tiene (ni su id, ni su nombre ni su dirección)|0|' ||
      (select count(*) from unnest(array[n5::text, 'cs-' || v_s || '-n5', 'N5', x1::text, '-x1']) k where v_j::text like '%' || k || '%'));
    r := r || ('…y cada anillo trae solo nombre, dirección, set_id, tengo y total|have,name,set_id,slug,total|' ||
      (select string_agg(k, ',' order by k) from jsonb_object_keys(v_j -> 0) k));
    update public.cards set is_secret = false where id = n5;
    r := r || ('Desmarcarla devuelve a A a 2/5|2/5|' || pg_temp.anillo(v_a, 'cs-p-' || v_s));
    perform public.increase_user_card(v_a, vv, 3);
    update public.user_cards set public_quantity = 2 where user_id = v_a and card_id = vv;
    r := r || ('Darle a A la variante: ve 3/6 (suma 1 a lo que tiene y 1 al total)|3/6|' || pg_temp.anillo(v_a, 'cs-p-' || v_s));
    r := r || ('…B, que no la tiene, sigue en 5/5 y C en 0/5 (la variante no tenida no cuenta)|5/5 · 0/5|' ||
      pg_temp.anillo(v_b, 'cs-p-' || v_s) || ' · ' || pg_temp.anillo(v_c, 'cs-p-' || v_s));
    r := r || ('Sin sesión, player_collection_progress pide iniciar sesión|Necesitas iniciar sesión.|' ||
      pg_temp.err_sin_sesion('public.player_collection_progress()'));

    -- ===== 3. Intercambios =====
    -- Dos intercambios pendientes que piden cartas que después se marcan como secretas.
    v_trade_p := (pg_temp.como(v_a, 'public.create_trade(''' || v_b || ''', null, ''[{"card_id":"' || n1 || '","quantity":1}]''::jsonb, ''[{"card_id":"' || n4 || '","quantity":1}]''::jsonb)') #>> '{}')::uuid;
    v_trade_q := (pg_temp.como(v_a, 'public.create_trade(''' || v_b || ''', null, ''[{"card_id":"' || n2 || '","quantity":1}]''::jsonb, ''[{"card_id":"' || n3 || '","quantity":1}]''::jsonb)') #>> '{}')::uuid;
    r := r || ('Se crean dos intercambios normales (piden n4 y n3) antes de marcar nada|sí · sí|' ||
      case when v_trade_p is not null then 'sí' else 'no' end || ' · ' || case when v_trade_q is not null then 'sí' else 'no' end);
    update public.cards set is_secret = true where id in (n3, n4, n5);
    v_txt := pg_temp.err(v_a, 'public.create_trade(''' || v_b || ''', null, ''[{"card_id":"' || n1 || '","quantity":1}]''::jsonb, ''[{"card_id":"' || n5 || '","quantity":1}]''::jsonb)');
    r := r || ('Pedir una carta secreta (n5, que B tiene) falla con el mensaje de siempre|Esa carta no se puede pedir.|' || v_txt);
    r := r || ('…el mismo error si es una secreta que B NO tiene (x1): no se averigua qué secretas tiene nadie|Esa carta no se puede pedir.|' ||
      pg_temp.err(v_a, 'public.create_trade(''' || v_b || ''', null, ''[{"card_id":"' || n1 || '","quantity":1}]''::jsonb, ''[{"card_id":"' || x1 || '","quantity":1}]''::jsonb)'));
    r := r || ('…y el mismo error si es una variante (el mismo mensaje que ya existía)|Esa carta no se puede pedir.|' ||
      pg_temp.err(v_a, 'public.create_trade(''' || v_b || ''', null, ''[{"card_id":"' || n1 || '","quantity":1}]''::jsonb, ''[{"card_id":"' || vv || '","quantity":1}]''::jsonb)'));
    r := r || ('…aunque se pida junto con una carta normal (n2): no se crea nada|Esa carta no se puede pedir. · 0|' ||
      pg_temp.err(v_a, 'public.create_trade(''' || v_b || ''', null, ''[{"card_id":"' || n1 || '","quantity":1}]''::jsonb, ''[{"card_id":"' || n2 || '","quantity":1},{"card_id":"' || n5 || '","quantity":1}]''::jsonb)') || ' · ' ||
      (select count(*) from public.trades where sender_id = v_a and status = 'pendiente' and id not in (v_trade_p, v_trade_q)));
    r := r || ('Se puede ofrecer una secreta (A ofrece la variante y la n2 ya marcada como secreta si fuera el caso)|sin error|' ||
      pg_temp.err(v_a, 'public.create_trade(''' || v_b || ''', null, ''[{"card_id":"' || vv || '","quantity":1}]''::jsonb, ''[{"card_id":"' || n1 || '","quantity":1}]''::jsonb)'));
    update public.cards set is_secret = true where id = n2;
    r := r || ('…y una carta marcada is_secret que A ya tenía (n2) también se puede ofrecer|sin error|' ||
      pg_temp.err(v_a, 'public.create_trade(''' || v_b || ''', null, ''[{"card_id":"' || n2 || '","quantity":1}]''::jsonb, ''[{"card_id":"' || n1 || '","quantity":1}]''::jsonb)'));
    r := r || ('A, que ya tenía n2 (ahora secreta), la sigue contando como suya: ve 3/3 (n1, n2 y la variante; las secretas n3 a n5 que no tiene no cuentan)|3/3|' || pg_temp.anillo(v_a, 'cs-p-' || v_s));
    r := r || ('B, que tiene n5 (secreta), la sigue viendo y puede ofrecerla|5/5 · sin error|' ||
      pg_temp.anillo(v_b, 'cs-p-' || v_s) || ' · ' ||
      pg_temp.err(v_b, 'public.create_trade(''' || v_a || ''', null, ''[{"card_id":"' || n5 || '","quantity":1}]''::jsonb, ''[{"card_id":"' || n1 || '","quantity":1}]''::jsonb)'));
    -- Los pendientes que pedían n4 y n3 (ya secretas): B acepta uno y A cancela el otro, sin error.
    v_txt := pg_temp.err(v_b, 'public.accept_trade(''' || v_trade_p || ''')');
    r := r || ('Un intercambio pendiente que pide una carta marcada secreta después se puede ACEPTAR como siempre|sin error · aceptado|' ||
      v_txt || ' · ' || (select status::text from public.trades where id = v_trade_p));
    r := r || ('…y A recibió esa carta (n4)|1|' || coalesce((select quantity from public.user_cards where user_id = v_a and card_id = n4), 0));
    v_txt := pg_temp.err(v_a, 'public.cancel_trade(''' || v_trade_q || ''')');
    r := r || ('Otro pendiente que pide una carta marcada secreta se puede CANCELAR como siempre|sin error · cancelado|' ||
      v_txt || ' · ' || (select status::text from public.trades where id = v_trade_q));
    update public.cards set is_secret = false;
    update public.cards set is_secret = true where id = x1;

    -- ===== 4. Carta de la semana, forja, carta misteriosa =====
    -- Desde aquí solo se ven las cartas de los sorteos (expansión «Sorteos»): las otras se apagan.
    update public.cards set is_active = false where set_id in (v_p1, v_p2, v_p3);
    delete from public.weekly_cards where week_start >= public.game_week_start(public.game_day()) + 7;
    v_w0 := public.game_week_start(public.game_day()) + 7 * 100;
    v_w1 := v_w0 + 7; v_w2 := v_w0 + 14; v_w3 := v_w0 + 21;

    -- 4.1 La carta de la semana
    r := r || ('La carta de la semana sale del grupo común y raro sin variantes ni secretas (pc1, pc2, pr1, pr2)|4|' ||
      (select count(distinct (public.ensure_weekly_card(v_w0 + 7 * (100 + i))).card_id) from generate_series(1, 120) i));
    delete from public.weekly_cards where week_start > v_w0;
    update public.cards set is_secret = true where id in (pc1, pc2, pr1);
    r := r || ('Con tres de las cuatro candidatas marcadas secretas, la semana solo puede ser la que queda (pr2)|sí|' ||
      case when (public.ensure_weekly_card(v_w1)).card_id = pr2 then 'sí' else 'no' end);
    update public.cards set is_secret = true where id = pr2;
    r := r || ('Una semana ya sorteada no cambia aunque su carta se marque secreta después (sigue siendo pr2)|sí · 1|' ||
      case when (public.ensure_weekly_card(v_w1)).card_id = pr2 then 'sí' else 'no' end || ' · ' ||
      (select count(*) from public.weekly_cards where week_start = v_w1));
    r := r || ('Con todas las candidatas secretas, una semana nueva queda sin carta (sin error)|nulo|' ||
      coalesce((public.ensure_weekly_card(v_w2)).card_id::text, 'nulo'));
    v_j := public.admin_week_overview() -> (jsonb_array_length(public.admin_week_overview()) - 1);
    r := r || ('El resumen del admin avisa que no hay carta posible para esa semana|true|' || (v_j ->> 'no_card_possible'));
    r := r || ('El admin no puede elegir una secreta marcada como carta de la semana|Una carta secreta no puede ser la carta de la semana.|' ||
      pg_temp.err_sr(v_a, 'public.admin_set_weekly_card(date ''' || v_w3 || ''', ''' || pc1 || '''::uuid)'));
    r := r || ('…ni una variante (el mismo mensaje de siempre)|Una variante no puede ser la carta de la semana.|' ||
      pg_temp.err_sr(v_a, 'public.admin_set_weekly_card(date ''' || v_w3 || ''', ''' || pv || '''::uuid)'));
    update public.cards set is_secret = false where id = pc2;
    r := r || ('…pero una normal sí (pc2 desmarcada)|sin error|' ||
      pg_temp.err_sr(v_a, 'public.admin_set_weekly_card(date ''' || v_w3 || ''', ''' || pc2 || '''::uuid)'));
    update public.cards set is_secret = false;
    update public.cards set is_secret = true where id = x1;

    -- 4.2 La forja: las cartas que se pueden ganar
    update public.game_settings set forge_min_cards = 3, forge_max_cards = 6, forge_keep_copies = 1;
    r := r || ('Forja: con cartas raras y épicas normales, los pesos de «rara» y «épica» son mayores que 0|sí|' ||
      case when (public.forge_compute_weights(jsonb_build_array(jsonb_build_object('card_id', pc1, 'quantity', 3))) #>> '{weights,rare}')::numeric > 0
           and (public.forge_compute_weights(jsonb_build_array(jsonb_build_object('card_id', pc1, 'quantity', 3))) #>> '{weights,epic}')::numeric > 0 then 'sí' else 'no' end);
    update public.cards set is_secret = true where id = pe1;
    r := r || ('…si la única épica se marca secreta, el peso de «épica» pasa a 0 y el de «rara» no cambia|0 · sí|' ||
      (public.forge_compute_weights(jsonb_build_array(jsonb_build_object('card_id', pc1, 'quantity', 3))) #>> '{weights,epic}') || ' · ' ||
      case when (public.forge_compute_weights(jsonb_build_array(jsonb_build_object('card_id', pc1, 'quantity', 3))) #>> '{weights,rare}')::numeric > 0 then 'sí' else 'no' end);
    update public.cards set is_secret = true where id in (pr1, pr2);
    r := r || ('…y si las raras también, el peso de «rara» pasa a 0|0|' ||
      (public.forge_compute_weights(jsonb_build_array(jsonb_build_object('card_id', pc1, 'quantity', 3))) #>> '{weights,rare}'));
    -- Forjar de verdad: solo salen cartas no secretas (pr2 y pe1; pr1 secreta).
    update public.cards set is_secret = false where id in (pr2, pe1);
    update public.game_settings
    set forge_odds = jsonb_set(jsonb_set(forge_odds, '{weights}', jsonb_build_object('fail', 0, 'variant', 0, 'rare', 1, 'epic', 1)),
                               '{caps}', jsonb_build_object('rare', 40, 'epic', 15));
    perform public.increase_user_card(v_a, pc1, 120);
    v_set_n := '{}';
    for v_i in 1..40 loop
      delete from public.forge_runs;
      v_j := pg_temp.como_sr(v_a, 'public.forge_cards(jsonb_build_array(jsonb_build_object(''card_id'', ''' || pc1 || ''', ''quantity'', 3)))');
      v_set_n := v_set_n || coalesce(v_j #>> '{card,card_id}', v_j ->> '__error', 'nada');
    end loop;
    r := r || ('Forjando 40 veces con pr1 secreta, solo salen pr2 o pe1 (nunca pr1)|0 · sí|' ||
      (select count(*) from unnest(v_set_n) e where e = pr1::text) || ' · ' ||
      case when (select count(*) from unnest(v_set_n) e where e in (pr2::text, pe1::text)) > 0 then 'sí' else 'no' end);
    delete from public.forge_runs;
    update public.cards set is_secret = false;
    update public.cards set is_secret = true where id = x1;

    -- 4.3 La carta misteriosa de la tienda
    v_cfg := '{"weights":{"comun":1,"rara":1,"epica":1,"legendaria":1},"set_ids":[]}'::jsonb;
    r := r || ('Carta misteriosa: sin secretas puede salir cualquiera de las 6 normales (variantes fuera)|6|' ||
      (select count(distinct public.draw_shop_random_card(v_a, v_cfg)) from generate_series(1, 200)));
    update public.cards set is_secret = true where id in (pr1, pe1, pl1);
    r := r || ('…con pr1, pe1 y pl1 marcadas secretas solo salen pc1, pc2 y pr2|3 · 0|' ||
      (select count(distinct public.draw_shop_random_card(v_a, v_cfg)) from generate_series(1, 200)) || ' · ' ||
      (select count(*) from (select public.draw_shop_random_card(v_a, v_cfg) c from generate_series(1, 200)) t where c in (pr1, pe1, pl1)));
    update public.cards set is_secret = true where id in (pc1, pc2, pr2);
    r := r || ('…y con todas secretas no hay carta misteriosa posible (mismo error que sin cartas)|No hay cartas disponibles para esta carta misteriosa.|' ||
      pg_temp.err_sr(v_a, 'public.draw_shop_random_card(''' || v_a || '''::uuid, ''' || v_cfg::text || '''::jsonb)'));
    update public.cards set is_secret = false;
    update public.cards set is_secret = true where id = x1;

    -- 4.4 Lo que NO cambia: sobres y la legendaria del ciclo de la tienda
    r := r || ('Los sobres siguen sin mirar la regla (las secretas salen con su peso normal)|0|' ||
      (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace
         and p.proname in ('open_pack_for_user', 'grant_cards_to_user', 'redeem_code')
         and pg_get_functiondef(p.oid) like '%is_card_secret%'));
    r := r || ('Las funciones de la legendaria del ciclo de la tienda no usan la regla: nunca se oculta por is_secret|0|' ||
      (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace
         and p.proname in ('legendary_state', 'buy_shop_item', 'admin_list_legendary_cycles', 'admin_set_legendary_cycle', 'get_my_legendary')
         and pg_get_functiondef(p.oid) like '%is_card_secret%'));

    -- ===== 5. LO MÁS IMPORTANTE: con CERO cartas secretas todo se comporta como antes =====
    update public.cards set is_secret = false;
    update public.cards set is_active = true where id in (pc1, pc2, pr1, pr2, pe1, pl1, pv);
    perform pg_temp.crear_viejas();
    r := r || ('Ninguna carta ni expansión está marcada: lo que sigue compara la versión nueva con la anterior|0|' ||
      (select count(*) from public.cards where is_secret and slug like 'cs-' || v_s || '%'));
    perform public.increase_user_card(v_a, pc1, 5);
    perform public.increase_user_card(v_a, pv, 3);
    perform public.increase_user_card(v_b, pr1, 3);
    perform public.increase_user_card(v_b, pv, 3);
    perform public.increase_user_card(v_b, pi, 3);
    update public.user_cards set public_quantity = 2 where user_id in (v_a, v_b) and card_id in (pc1, pv, pr1, pi);

    -- 5.1 create_trade: mismos errores y mismos aciertos (cada llamada se deshace)
    v_i := 0;
    foreach v_txt in array array[
      '[{"card_id":"' || pr1 || '","quantity":1}]',                                                           -- pide una normal
      '[{"card_id":"' || pv || '","quantity":1}]',                                                            -- pide una variante
      '[{"card_id":"' || gen_random_uuid() || '","quantity":1}]',                                             -- pide una que no existe
      '[{"card_id":"' || pr1 || '","quantity":1},{"card_id":"' || pv || '","quantity":1}]',                   -- normal y variante
      '[{"card_id":"' || pi || '","quantity":1}]',                                                            -- pide una inactiva
      '[{"card_id":"' || pr1 || '","quantity":9}]'                                                             -- pide de más
    ] loop
      v_txt2 := 'public.create_trade(''' || v_b || '''::uuid, null, ''[{"card_id":"' || pc1 || '","quantity":1}]''::jsonb, ''' || v_txt || '''::jsonb)';
      if pg_temp.probar(v_a, v_txt2) = pg_temp.probar(v_a, replace(v_txt2, 'public.create_trade(', 'pg_temp.old_create_trade(')) then
        v_i := v_i + 1;
      end if;
    end loop;
    r := r || ('create_trade: pedir una normal, una variante, una que no existe, normal + variante, una inactiva y de más: mismo resultado que antes en los 6 casos|6|' || v_i);
    r := r || ('…y se ofrece una variante igual que antes (mismo resultado)|sí|' ||
      case when pg_temp.probar(v_a, 'public.create_trade(''' || v_b || '''::uuid, null, ''[{"card_id":"' || pv || '","quantity":1}]''::jsonb, ''[{"card_id":"' || pr1 || '","quantity":1}]''::jsonb)')
        = pg_temp.probar(v_a, 'pg_temp.old_create_trade(''' || v_b || '''::uuid, null, ''[{"card_id":"' || pv || '","quantity":1}]''::jsonb, ''[{"card_id":"' || pr1 || '","quantity":1}]''::jsonb)') then 'sí' else 'no' end);
    r := r || ('…y pedir una variante da hoy el mismo error de 2.7.C|Esa carta no se puede pedir.|' ||
      pg_temp.probar(v_a, 'public.create_trade(''' || v_b || '''::uuid, null, ''[{"card_id":"' || pc1 || '","quantity":1}]''::jsonb, ''[{"card_id":"' || pv || '","quantity":1}]''::jsonb)'));

    -- 5.2 Carta de la semana: las mismas candidatas, el mismo resumen y los mismos errores
    delete from public.weekly_cards where week_start > v_w0;
    v_set_n := array(select distinct (public.ensure_weekly_card(v_w0 + 7 * (200 + i))).card_id::text from generate_series(1, 120) i order by 1);
    delete from public.weekly_cards where week_start > v_w0;
    v_set_o := array(select distinct (pg_temp.old_ensure_weekly_card(v_w0 + 7 * (200 + i))).card_id::text from generate_series(1, 120) i order by 1);
    r := r || ('Carta de la semana: las mismas cartas posibles que antes (4) y ninguna variante|4 · sí|' ||
      cardinality(v_set_n) || ' · ' || case when v_set_n = v_set_o then 'sí' else 'no' end);
    delete from public.weekly_cards where week_start > v_w0;
    r := r || ('admin_week_overview: el mismo resumen que antes|sí|' ||
      case when public.admin_week_overview() = pg_temp.old_admin_week_overview() then 'sí' else 'no' end);
    v_i := 0;
    foreach v_txt in array array[pv::text, pi::text, gen_random_uuid()::text, pc1::text] loop
      v_txt2 := 'public.admin_set_weekly_card(date ''' || v_w3 || ''', ''' || v_txt || '''::uuid)';
      if pg_temp.probar(v_a, v_txt2) = pg_temp.probar(v_a, replace(v_txt2, 'public.admin_set_weekly_card(', 'pg_temp.old_admin_set_weekly_card(')) then
        v_i := v_i + 1;
      end if;
    end loop;
    r := r || ('admin_set_weekly_card: una variante, una inactiva, una que no existe y una normal: mismo resultado que antes en los 4 casos|4|' || v_i);

    -- 5.3 Forja: los mismos pesos y las mismas cartas posibles
    v_i := 0;
    foreach v_txt in array array[
      '[{"card_id":"' || pc1 || '","quantity":3}]',
      '[{"card_id":"' || pc1 || '","quantity":2},{"card_id":"' || pr1 || '","quantity":1}]',
      '[{"card_id":"' || pv || '","quantity":2},{"card_id":"' || pc2 || '","quantity":1}]'
    ] loop
      if public.forge_compute_weights(v_txt::jsonb) = pg_temp.old_forge_compute_weights(v_txt::jsonb) then v_i := v_i + 1; end if;
    end loop;
    r := r || ('forge_compute_weights: los mismos pesos y probabilidades que antes en los 3 casos (con una variante puesta incluida)|3|' || v_i);
    update public.game_settings
    set forge_odds = jsonb_set(jsonb_set(forge_odds, '{weights}', jsonb_build_object('fail', 0, 'variant', 0, 'rare', 1, 'epic', 1)),
                               '{caps}', jsonb_build_object('rare', 40, 'epic', 15));
    perform public.increase_user_card(v_a, pc2, 200);
    v_set_n := '{}'; v_set_o := '{}';
    for v_i in 1..40 loop
      delete from public.forge_runs;
      v_j := pg_temp.como_sr(v_a, 'public.forge_cards(jsonb_build_array(jsonb_build_object(''card_id'', ''' || pc2 || ''', ''quantity'', 3)))');
      v_set_n := v_set_n || coalesce(v_j #>> '{card,card_id}', v_j ->> '__error', 'nada');
      delete from public.forge_runs;
      v_j := pg_temp.como_sr(v_a, 'pg_temp.old_forge_cards(jsonb_build_array(jsonb_build_object(''card_id'', ''' || pc2 || ''', ''quantity'', 3)))');
      v_set_o := v_set_o || coalesce(v_j #>> '{card,card_id}', v_j ->> '__error', 'nada');
    end loop;
    r := r || ('forge_cards: forjando 40 veces con la versión nueva y 40 con la anterior salen las mismas cartas posibles (pr1, pr2 y pe1)|sí · 3|' ||
      case when (select array_agg(distinct e order by e) from unnest(v_set_n) e) = (select array_agg(distinct e order by e) from unnest(v_set_o) e) then 'sí' else 'no' end || ' · ' ||
      (select count(distinct e) from unnest(v_set_n) e where e in (pr1::text, pr2::text, pe1::text)));
    delete from public.forge_runs;

    -- 5.4 Carta misteriosa: las mismas cartas posibles y el mismo error sin cartas
    r := r || ('Carta misteriosa: las mismas cartas posibles que antes (6)|sí · 6|' ||
      case when (select array_agg(distinct c order by c) from (select public.draw_shop_random_card(v_a, v_cfg)::text c from generate_series(1, 200)) t)
              = (select array_agg(distinct c order by c) from (select pg_temp.old_draw_shop_random_card(v_a, v_cfg)::text c from generate_series(1, 200)) t) then 'sí' else 'no' end || ' · ' ||
      (select count(distinct public.draw_shop_random_card(v_a, v_cfg)) from generate_series(1, 200)));
    r := r || ('…y el mismo error cuando no hay cartas (una rareza que no existe)|sí|' ||
      case when pg_temp.err_sr(v_a, 'public.draw_shop_random_card(''' || v_a || '''::uuid, ''{"weights":{"rara":0},"set_ids":[]}''::jsonb)')
              = pg_temp.err_sr(v_a, 'pg_temp.old_draw_shop_random_card(''' || v_a || '''::uuid, ''{"weights":{"rara":0},"set_ids":[]}''::jsonb)') then 'sí' else 'no' end);

    -- 5.5 Premio por defecto de la temporada: las mismas cartas posibles en los tres grupos
    v_i := 0;
    foreach v_txt in array array['alta', 'rara', 'legendaria'] loop
      if (select array_agg(distinct c order by c) from (select public.draw_default_season_prize_card(v_a, v_txt, null)::text c from generate_series(1, 120)) t)
         is not distinct from
         (select array_agg(distinct c order by c) from (select pg_temp.old_draw_default_season_prize_card(v_a, v_txt, null)::text c from generate_series(1, 120)) t) then
        v_i := v_i + 1;
      end if;
    end loop;
    r := r || ('Premio por defecto: los grupos alta, rara y legendaria dan las mismas cartas posibles que antes|3|' || v_i);
    r := r || ('…alta = pe1 y la variante pv; rara = pr1 y pr2; legendaria = pl1|2 · 2 · 1|' ||
      (select count(distinct public.draw_default_season_prize_card(v_a, 'alta', null)) from generate_series(1, 120)) || ' · ' ||
      (select count(distinct public.draw_default_season_prize_card(v_a, 'rara', null)) from generate_series(1, 120)) || ' · ' ||
      (select count(distinct public.draw_default_season_prize_card(v_a, 'legendaria', null)) from generate_series(1, 120)));
    -- La carta marcada is_secret entra en «alta» y no en «rara».
    update public.cards set is_secret = true where id = pr1;
    r := r || ('Una carta rara marcada is_secret deja de salir en «rara» (solo pr2) y entra en «alta» (pe1, pv y pr1)|1 · 3|' ||
      (select count(distinct public.draw_default_season_prize_card(v_a, 'rara', null)) from generate_series(1, 120)) || ' · ' ||
      (select count(distinct public.draw_default_season_prize_card(v_a, 'alta', null)) from generate_series(1, 200)));
    update public.cards set is_secret = false;

    -- ===== 6. Permisos =====
    r := r || ('Las 10 funciones (2 nuevas y 8 reemplazadas): anon no ejecuta ninguna|0|' ||
      (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace
         and p.proname in ('is_card_secret', 'player_collection_progress', 'create_trade', 'ensure_weekly_card', 'admin_set_weekly_card',
                           'admin_week_overview', 'forge_compute_weights', 'forge_cards', 'draw_shop_random_card', 'draw_default_season_prize_card')
         and has_function_privilege('anon', p.oid, 'execute')));
    r := r || ('…PUBLIC no tiene EXECUTE en ninguna, y todas son SECURITY DEFINER con search_path fijo|0 · 10 · 10|' ||
      (select count(*) from pg_proc p cross join lateral aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
        where p.pronamespace = 'public'::regnamespace and a.grantee = 0 and a.privilege_type = 'EXECUTE'
          and p.proname in ('is_card_secret', 'player_collection_progress', 'create_trade', 'ensure_weekly_card', 'admin_set_weekly_card',
                            'admin_week_overview', 'forge_compute_weights', 'forge_cards', 'draw_shop_random_card', 'draw_default_season_prize_card')) || ' · ' ||
      (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prosecdef
         and p.proname in ('is_card_secret', 'player_collection_progress', 'create_trade', 'ensure_weekly_card', 'admin_set_weekly_card',
                           'admin_week_overview', 'forge_compute_weights', 'forge_cards', 'draw_shop_random_card', 'draw_default_season_prize_card')) || ' · ' ||
      (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proconfig::text like '%search_path=public%'
         and p.proname in ('is_card_secret', 'player_collection_progress', 'create_trade', 'ensure_weekly_card', 'admin_set_weekly_card',
                           'admin_week_overview', 'forge_compute_weights', 'forge_cards', 'draw_shop_random_card', 'draw_default_season_prize_card')));
    r := r || ('authenticated ejecuta solo las dos nuevas, create_trade y forge_cards (como antes de la migración)|player_collection_progress, is_card_secret, forge_cards, create_trade|' ||
      (select string_agg(p.proname, ', ' order by p.proname desc) from pg_proc p where p.pronamespace = 'public'::regnamespace
         and p.proname in ('is_card_secret', 'player_collection_progress', 'create_trade', 'ensure_weekly_card', 'admin_set_weekly_card',
                           'admin_week_overview', 'forge_compute_weights', 'forge_cards', 'draw_shop_random_card', 'draw_default_season_prize_card')
         and has_function_privilege('authenticated', p.oid, 'execute')));
    r := r || ('service_role ejecuta las 10|10|' ||
      (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace
         and p.proname in ('is_card_secret', 'player_collection_progress', 'create_trade', 'ensure_weekly_card', 'admin_set_weekly_card',
                           'admin_week_overview', 'forge_compute_weights', 'forge_cards', 'draw_shop_random_card', 'draw_default_season_prize_card')
         and has_function_privilege('service_role', p.oid, 'execute')));
    r := r || ('Un jugador no ejecuta admin_set_weekly_card ni ensure_weekly_card ni draw_shop_random_card|permission denied for function admin_set_weekly_card · permission denied for function ensure_weekly_card · permission denied for function draw_shop_random_card|' ||
      pg_temp.err(v_a, 'public.admin_set_weekly_card(date ''' || v_w3 || ''', null)') || ' · ' ||
      pg_temp.err(v_a, 'public.ensure_weekly_card(date ''' || v_w3 || ''')') || ' · ' ||
      pg_temp.err(v_a, 'public.draw_shop_random_card(''' || v_a || '''::uuid, ''{}''::jsonb)'));

    -- Deshace TODO lo de arriba (rollback interno a propósito).
    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;  -- un error de verdad: se muestra tal cual
      end if;
  end;

  -- No quedó nada.
  r := r || ('Sin datos: cuentas de prueba que quedaron|0|' || (select count(*) from auth.users where email like 'secreta-%@prueba.local'));
  r := r || ('Sin datos: cartas y expansiones de prueba que quedaron|0 · 0|' ||
    (select count(*) from public.cards where slug like 'cs-' || v_s || '%') || ' · ' || (select count(*) from public.card_sets where slug like 'cs-_-' || v_s));
  r := r || ('Sin datos: intercambios y cartas de jugadores de prueba que quedaron|0 · 0|' ||
    (select count(*) from public.trades where sender_id in (v_a, v_b, v_c) or receiver_id in (v_a, v_b, v_c)) || ' · ' ||
    (select count(*) from public.user_cards where user_id in (v_a, v_b, v_c)));
  r := r || ('Las cartas activas siguen siendo las mismas|' || v_activas_antes || '|' || (select count(*) from public.cards where is_active));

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

select * from pg_temp.prueba_cartas_secretas();
