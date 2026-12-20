-- ============================================================================
-- PRUEBA: pesos dentro de la rareza en el sorteo de sobres (2.7.B, migración
-- 20261107000000_pack_draw_weights). Para el SQL Editor de PRUEBAS.
-- NO DEJA DATOS: todo corre dentro de un bloque que siempre se deshace
-- (rollback interno provocado a propósito), incluidos los ajustes que cambia
-- (variant_draw_weight, weekly_featured_multiplier) y la carta de la semana.
-- Al final muestra una tabla con cada comprobación.
--
-- Usa sus propias cartas (expansiones "zz-pesos-*") y un jugador cualquiera;
-- llama a open_pack_for_user directo (corre como el dueño del editor).
-- Las comprobaciones de reparto son estadísticas (unos miles de sorteos en total) con
-- rangos amplios: una falla por azar es prácticamente imposible (5 sigmas o
-- más); si alguna sale en FALLA, córrela otra vez antes de preocuparte.
--
-- Qué revisa:
--   * Con los dos pesos en 1 el sorteo es idéntico al de siempre (misma
--     semilla, mismas cartas) y parejo.
--   * Con variant_draw_weight 0.2 las variantes salen ~5 veces menos; con 0 no
--     salen; con 1 salen igual.
--   * Con weekly_featured_multiplier 3 la carta de la semana sale ~3 veces más;
--     no actúa si la carta de la semana es de otra expansión, si es de otra
--     semana o si está inactiva; nada se crea en weekly_cards.
--   * Las proporciones ENTRE rarezas no cambian.
--   * Las exclusiones de hoy siguen (inactivas, otra expansión).
--   * La red de seguridad: una rareza que solo tiene variantes con peso 0, un
--     sobre cuyas expansiones solo tienen variantes con peso 0, y el error de
--     siempre solo cuando no hay ninguna carta activa.
--   * Los rangos (CHECK) de los dos ajustes, sus valores por defecto y los
--     permisos de la función.
-- ============================================================================

-- Cuenta cuántas veces salió cada carta en un sobre: {card_id: veces}.
create or replace function pg_temp.contar(p_user uuid, p_pack uuid)
returns jsonb
language sql
as $$
  select coalesce(jsonb_object_agg(card_id, n), '{}'::jsonb)
  from (
    select e ->> 'card_id' as card_id, count(*) as n
    from jsonb_array_elements(public.open_pack_for_user(p_user, p_pack) -> 'cards') e
    group by 1
  ) t;
$$;

create or replace function pg_temp.veces(p_res jsonb, p_card uuid)
returns numeric
language sql
as $$ select coalesce((p_res ->> p_card::text)::numeric, 0); $$;

-- Una línea de resultado para una comprobación "dentro de un rango".
create or replace function pg_temp.rango(p_titulo text, p_valor numeric, p_min numeric, p_max numeric)
returns text
language sql
as $$
  select p_titulo || '|dentro de ' || p_min || ' a ' || p_max || '|' ||
         case when p_valor between p_min and p_max then 'dentro de ' || p_min || ' a ' || p_max
              else round(p_valor, 3)::text end;
$$;

create or replace function pg_temp.prueba_pesos_sorteo()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $$
declare
  c_total constant integer := 600;
  c_corto constant integer := 400;
  c_cero constant integer := 150;
  v_user uuid;
  v_week date := public.game_week_start(public.game_day());
  v_ant_variant numeric;
  v_ant_weekly numeric;
  s1 uuid; s2 uuid; s4 uuid; s5 uuid;
  n1 uuid; n2 uuid; n3 uuid; v1 uuid; v2 uuid; r1 uuid; vl uuid; vs uuid; x1 uuid; i5 uuid;
  p_comun uuid; p_mix uuid; p_leg uuid; p_solovar uuid; p_vacio uuid; p_inactivo uuid; p_uno uuid;
  res jsonb;
  v_msg text;
  v_cnt integer;
  v_semillas integer;
  v_viejo uuid;
  v_nuevo uuid;
  v_antes_uc numeric;
  v_rows_weekly_antes integer;
  v_rows_weekly_despues integer;
  v_def text;
  r text[] := '{}';
  k integer;
  v_comun numeric;
begin
  select id into v_user from public.profiles order by created_at limit 1;
  if v_user is null then
    raise exception 'Hace falta al menos un jugador.';
  end if;
  select variant_draw_weight, weekly_featured_multiplier into v_ant_variant, v_ant_weekly
  from public.game_settings where id = true;

  -- Valores por defecto de las columnas (de la migración).
  r := r || ('Defecto de variant_draw_weight|0.2|' || (select column_default from information_schema.columns
             where table_schema = 'public' and table_name = 'game_settings' and column_name = 'variant_draw_weight'));
  r := r || ('Defecto de weekly_featured_multiplier|3|' || (select column_default from information_schema.columns
             where table_schema = 'public' and table_name = 'game_settings' and column_name = 'weekly_featured_multiplier'));

  begin
    -- ---------- datos de la prueba ----------
    insert into public.card_sets (name, slug) values ('zz Pesos 1', 'zz-pesos-1') returning id into s1;
    insert into public.card_sets (name, slug) values ('zz Pesos 2 (solo variantes)', 'zz-pesos-2') returning id into s2;
    insert into public.card_sets (name, slug) values ('zz Pesos 4 (otra expansión)', 'zz-pesos-4') returning id into s4;
    insert into public.card_sets (name, slug) values ('zz Pesos 5 (solo inactivas)', 'zz-pesos-5') returning id into s5;

    insert into public.cards (set_id, slug, name, rarity, sort_order) values (s1, 'zz-pesos-n1', 'zz N1', 'comun', 1) returning id into n1;
    insert into public.cards (set_id, slug, name, rarity, sort_order) values (s1, 'zz-pesos-n2', 'zz N2', 'comun', 2) returning id into n2;
    insert into public.cards (set_id, slug, name, rarity, sort_order, is_active) values (s1, 'zz-pesos-n3', 'zz N3 inactiva', 'comun', 3, false) returning id into n3;
    insert into public.cards (set_id, slug, name, rarity, sort_order, variant_of) values (s1, 'zz-pesos-v1', 'zz V1', 'comun', 4, n1) returning id into v1;
    insert into public.cards (set_id, slug, name, rarity, sort_order, variant_of) values (s1, 'zz-pesos-v2', 'zz V2', 'comun', 5, n1) returning id into v2;
    insert into public.cards (set_id, slug, name, rarity, sort_order) values (s1, 'zz-pesos-r1', 'zz R1', 'rara', 6) returning id into r1;
    insert into public.cards (set_id, slug, name, rarity, sort_order, variant_of) values (s1, 'zz-pesos-vl', 'zz VL (legendaria solo variante)', 'legendaria', 7, n1) returning id into vl;
    insert into public.cards (set_id, slug, name, rarity, sort_order, variant_of) values (s2, 'zz-pesos-vs', 'zz VS', 'comun', 8, n1) returning id into vs;
    insert into public.cards (set_id, slug, name, rarity, sort_order) values (s4, 'zz-pesos-x1', 'zz X1 otra expansión', 'comun', 9) returning id into x1;
    insert into public.cards (set_id, slug, name, rarity, sort_order, is_active) values (s5, 'zz-pesos-i5', 'zz I5 inactiva', 'comun', 10, false) returning id into i5;

    insert into public.pack_types (name, cards_count, rarity_weights, allowed_set_ids)
      values ('zz Pesos comunes', c_total, '{"comun":100}', array[s1]) returning id into p_comun;
    insert into public.pack_types (name, cards_count, rarity_weights, allowed_set_ids)
      values ('zz Pesos mezcla', c_total, '{"comun":50,"rara":50}', array[s1]) returning id into p_mix;
    insert into public.pack_types (name, cards_count, rarity_weights, allowed_set_ids)
      values ('zz Pesos legendaria', 100, '{"legendaria":100}', array[s1]) returning id into p_leg;
    insert into public.pack_types (name, cards_count, rarity_weights, allowed_set_ids)
      values ('zz Pesos solo variantes', 20, '{"comun":100}', array[s2]) returning id into p_solovar;
    insert into public.pack_types (name, cards_count, rarity_weights, allowed_set_ids)
      values ('zz Pesos vacío', 3, '{"comun":100}', '{}') returning id into p_vacio;
    insert into public.pack_types (name, cards_count, rarity_weights, allowed_set_ids)
      values ('zz Pesos solo inactivas', 3, '{"comun":100}', array[s5]) returning id into p_inactivo;
    insert into public.pack_types (name, cards_count, rarity_weights, allowed_set_ids, guaranteed_rarity)
      values ('zz Pesos una carta', 1, '{"comun":100}', array[s1], 'comun') returning id into p_uno;

    -- La carta de la semana en curso: N2 (si ya había una fila, se cambia; todo se deshace al final).
    insert into public.weekly_cards (week_start, card_id, chosen_by) values (v_week, n2, 'admin')
      on conflict (week_start) do update set card_id = excluded.card_id;
    select count(*) into v_rows_weekly_antes from public.weekly_cards where week_start not in (v_week, v_week - 7, v_week + 7);

    -- ---------- 1. Con los dos pesos en 1: idéntico a siempre ----------
    update public.game_settings set variant_draw_weight = 1, weekly_featured_multiplier = 1 where id = true;

    v_semillas := 0;
    for k in 1..30 loop
      perform setseed(k / 100.0);
      select c.id into v_viejo
      from public.cards c
      where c.is_active and c.set_id = any (array[s1]) and c.rarity = 'comun'
      order by random()
      limit 1;
      perform setseed(k / 100.0);
      v_nuevo := (public.open_pack_for_user(v_user, p_uno) -> 'cards' -> 0 ->> 'card_id')::uuid;
      if v_viejo = v_nuevo then v_semillas := v_semillas + 1; end if;
    end loop;
    r := r || ('Pesos en 1: con la misma semilla sale la misma carta que con order by random() (30 semillas)|30|' || v_semillas);

    res := pg_temp.contar(v_user, p_comun);
    r := r || ('Pesos en 1: total de cartas entregadas|' || c_total || '|' ||
               (pg_temp.veces(res, n1) + pg_temp.veces(res, n2) + pg_temp.veces(res, v1) + pg_temp.veces(res, v2)));
    r := r || pg_temp.rango('Pesos en 1: N1 sale parejo (de 600, esperado 150)', pg_temp.veces(res, n1), 90, 215);
    r := r || pg_temp.rango('Pesos en 1: N2 (carta de la semana, multiplicador 1) sale parejo', pg_temp.veces(res, n2), 90, 215);
    r := r || pg_temp.rango('Pesos en 1: V1 sale igual que una normal', pg_temp.veces(res, v1), 90, 215);
    r := r || pg_temp.rango('Pesos en 1: V2 sale igual que una normal', pg_temp.veces(res, v2), 90, 215);
    r := r || ('Pesos en 1: nunca sale la inactiva ni la de otra expansión|0|' ||
               (pg_temp.veces(res, n3) + pg_temp.veces(res, x1) + pg_temp.veces(res, r1) + pg_temp.veces(res, vs)));

    -- Las filas de user_cards: el jugador recibió exactamente las cartas del sobre.
    select coalesce(sum(quantity), 0) into v_antes_uc from public.user_cards
      where user_id = v_user and card_id = any (array[n1, n2, v1, v2]);
    perform pg_temp.contar(v_user, p_uno);
    r := r || ('Entrega: el sobre de una carta suma una copia en user_cards|1|' ||
               ((select coalesce(sum(quantity), 0) from public.user_cards
                 where user_id = v_user and card_id = any (array[n1, n2, v1, v2])) - v_antes_uc));

    -- La forma del resultado no cambia.
    res := public.open_pack_for_user(v_user, p_uno);
    r := r || ('Forma: claves del resultado|cards,pack_image_url,pack_type_name,skin,trade_default|' ||
               (select string_agg(k2, ',' order by k2) from jsonb_object_keys(res) k2));
    r := r || ('Forma: la carta trae 20 campos|20|' || (select count(*) from jsonb_object_keys(res -> 'cards' -> 0)));

    -- ---------- 2. Variantes con peso 0.2, carta de la semana sin efecto ----------
    update public.game_settings set variant_draw_weight = 0.2, weekly_featured_multiplier = 1 where id = true;
    res := pg_temp.contar(v_user, p_comun);
    r := r || pg_temp.rango('Variantes 0.2: V/N sale ~0.2 (variantes entre normales)',
                            (pg_temp.veces(res, v1) + pg_temp.veces(res, v2)) / nullif(pg_temp.veces(res, n1) + pg_temp.veces(res, n2), 0),
                            0.08, 0.34);
    r := r || pg_temp.rango('Variantes 0.2: las normales salen ~5 veces más que una variante (N1 / V1)',
                            pg_temp.veces(res, n1) / nullif(pg_temp.veces(res, v1), 0), 2.2, 14);

    -- ---------- 3. Variantes en 0: no salen ----------
    update public.game_settings set variant_draw_weight = 0, weekly_featured_multiplier = 1 where id = true;
    update public.pack_types set cards_count = c_cero where id = p_comun;
    res := pg_temp.contar(v_user, p_comun);
    update public.pack_types set cards_count = c_total where id = p_comun;
    r := r || ('Variantes 0: no sale ninguna variante|0|' || (pg_temp.veces(res, v1) + pg_temp.veces(res, v2)));
    r := r || ('Variantes 0: las normales siguen saliendo (todas las cartas son N1 o N2)|' || c_cero || '|' ||
               (pg_temp.veces(res, n1) + pg_temp.veces(res, n2)));

    -- ---------- 4. Carta de la semana x3 (variantes en 1) ----------
    update public.game_settings set variant_draw_weight = 1, weekly_featured_multiplier = 3 where id = true;
    res := pg_temp.contar(v_user, p_comun);
    r := r || pg_temp.rango('Semana x3: la carta de la semana (N2) sale ~3 veces más que N1', pg_temp.veces(res, n2) / nullif(pg_temp.veces(res, n1), 0), 1.7, 6.0);
    r := r || pg_temp.rango('Semana x3: las demás no cambian entre sí (V1 / N1)', pg_temp.veces(res, v1) / nullif(pg_temp.veces(res, n1), 0), 0.4, 2.5);

    -- ---------- 5. Los dos juntos ----------
    update public.game_settings set variant_draw_weight = 0.2, weekly_featured_multiplier = 3 where id = true;
    res := pg_temp.contar(v_user, p_comun);
    r := r || pg_temp.rango('Los dos: N2 / N1 ~3', pg_temp.veces(res, n2) / nullif(pg_temp.veces(res, n1), 0), 1.7, 6.0);
    r := r || pg_temp.rango('Los dos: V1 / N1 ~0.2', pg_temp.veces(res, v1) / nullif(pg_temp.veces(res, n1), 0), 0.04, 0.6);

    -- Sin efecto sobre las proporciones entre rarezas: mitad comunes, mitad raras (pesos 50/50).
    res := pg_temp.contar(v_user, p_mix);
    v_comun := pg_temp.veces(res, n1) + pg_temp.veces(res, n2) + pg_temp.veces(res, v1) + pg_temp.veces(res, v2);
    r := r || pg_temp.rango('Rarezas: con los dos pesos puestos, las comunes siguen siendo ~50 % (300 de 600)', v_comun, 230, 370);
    r := r || ('Rarezas: comunes + raras suman todo el sobre|' || c_total || '|' || (v_comun + pg_temp.veces(res, r1)));

    -- ---------- 6. La carta de la semana es una variante: pesa 0.2 x 3 = 0.6 ----------
    update public.weekly_cards set card_id = v1 where week_start = v_week;
    update public.pack_types set cards_count = c_corto where id = p_comun;
    res := pg_temp.contar(v_user, p_comun);
    r := r || pg_temp.rango('Semana en una variante: V1 (0.2 x 3) / V2 (0.2) ~3', pg_temp.veces(res, v1) / nullif(pg_temp.veces(res, v2), 0), 1.2, 12);

    -- ---------- 7. La carta de la semana no actúa ----------
    -- (a) está en otra expansión: el sobre no la ve y nada cambia entre las demás.
    update public.weekly_cards set card_id = x1 where week_start = v_week;
    res := pg_temp.contar(v_user, p_comun);
    r := r || pg_temp.rango('Semana en otra expansión: N2 / N1 ~1', pg_temp.veces(res, n2) / nullif(pg_temp.veces(res, n1), 0), 0.5, 2.0);
    r := r || ('Semana en otra expansión: nunca sale X1|0|' || pg_temp.veces(res, x1));
    -- (b) inactiva: nunca sale.
    update public.weekly_cards set card_id = n3 where week_start = v_week;
    update public.pack_types set cards_count = c_cero where id = p_comun;
    res := pg_temp.contar(v_user, p_comun);
    update public.pack_types set cards_count = c_corto where id = p_comun;
    r := r || ('Semana inactiva: nunca sale|0|' || pg_temp.veces(res, n3));
    -- (c) la carta es de OTRA semana (la anterior): el multiplicador no actúa.
    update public.weekly_cards set card_id = x1 where week_start = v_week;
    insert into public.weekly_cards (week_start, card_id, chosen_by) values (v_week - 7, n1, 'admin')
      on conflict (week_start) do update set card_id = excluded.card_id;
    insert into public.weekly_cards (week_start, card_id, chosen_by) values (v_week + 7, n1, 'admin')
      on conflict (week_start) do update set card_id = excluded.card_id;
    res := pg_temp.contar(v_user, p_comun);
    update public.pack_types set cards_count = c_total where id = p_comun;
    r := r || pg_temp.rango('Semana pasada o siguiente: N1 (carta de otra semana) / N2 ~1', pg_temp.veces(res, n1) / nullif(pg_temp.veces(res, n2), 0), 0.5, 2.0);

    -- ---------- 8. Red de seguridad ----------
    update public.game_settings set variant_draw_weight = 0, weekly_featured_multiplier = 3 where id = true;
    -- (a) la rareza sorteada (legendaria) solo tiene una variante con peso 0: reserva con pesos, sale una carta normal.
    res := pg_temp.contar(v_user, p_leg);
    r := r || ('Rareza solo de variantes con peso 0: el sobre se abre y entrega las 100 cartas|100|' ||
               (pg_temp.veces(res, n1) + pg_temp.veces(res, n2) + pg_temp.veces(res, r1)));
    r := r || ('Rareza solo de variantes con peso 0: no sale la variante|0|' || pg_temp.veces(res, vl));
    -- (b) con peso 0.2 la variante sí sale (es la única de su rareza).
    update public.game_settings set variant_draw_weight = 0.2 where id = true;
    res := pg_temp.contar(v_user, p_leg);
    r := r || ('Rareza solo de variantes con peso 0.2: sale la variante|100|' || pg_temp.veces(res, vl));
    -- (c) sobre cuyas expansiones solo tienen variantes con peso 0: sorteo uniforme sin pesos, no falla.
    update public.game_settings set variant_draw_weight = 0 where id = true;
    begin
      res := pg_temp.contar(v_user, p_solovar);
      v_msg := 'ok';
    exception when others then v_msg := sqlerrm; end;
    r := r || ('Expansiones solo con variantes y peso 0: el sobre se abre sin error|ok|' || v_msg);
    r := r || ('Expansiones solo con variantes y peso 0: salen las 20 cartas (la única candidata)|20|' || pg_temp.veces(res, vs));
    -- (d) no hay ninguna carta activa: el error de siempre.
    begin perform public.open_pack_for_user(v_user, p_vacio); v_msg := 'sin error';
    exception when others then v_msg := sqlerrm; end;
    r := r || ('Sin expansiones permitidas: el error de siempre|No hay cartas disponibles para este sobre. Contacta a un admin.|' || v_msg);
    begin perform public.open_pack_for_user(v_user, p_inactivo); v_msg := 'sin error';
    exception when others then v_msg := sqlerrm; end;
    r := r || ('Expansión con solo cartas inactivas: el error de siempre|No hay cartas disponibles para este sobre. Contacta a un admin.|' || v_msg);

    -- ---------- 9. Rangos de los ajustes (CHECK) ----------
    for k in 1..4 loop
      begin
        if k = 1 then update public.game_settings set variant_draw_weight = -0.01 where id = true;
        elsif k = 2 then update public.game_settings set variant_draw_weight = 1.01 where id = true;
        elsif k = 3 then update public.game_settings set weekly_featured_multiplier = 0.99 where id = true;
        else update public.game_settings set weekly_featured_multiplier = 10.01 where id = true;
        end if;
        v_msg := 'se guardó';
      exception when check_violation then v_msg := 'rechazado'; end;
      r := r || ('Rango fuera de límites rechazado (caso ' || k || ': ' ||
                 (array['variant_draw_weight -0.01', 'variant_draw_weight 1.01', 'weekly_featured_multiplier 0.99', 'weekly_featured_multiplier 10.01'])[k] ||
                 ')|rechazado|' || v_msg);
    end loop;
    begin
      update public.game_settings set variant_draw_weight = 0, weekly_featured_multiplier = 1 where id = true;
      update public.game_settings set variant_draw_weight = 1, weekly_featured_multiplier = 10 where id = true;
      v_msg := 'aceptados';
    exception when others then v_msg := sqlerrm; end;
    r := r || ('Los bordes (0, 1, 1 y 10) se aceptan|aceptados|' || v_msg);

    -- ---------- 10. Nada se creó en weekly_cards por abrir sobres ----------
    select count(*) into v_rows_weekly_despues from public.weekly_cards where week_start not in (v_week, v_week - 7, v_week + 7);
    r := r || ('Abrir sobres no crea filas en weekly_cards (las demás semanas no cambian)|' || v_rows_weekly_antes || '|' || v_rows_weekly_despues);

    -- Deshace TODO lo de arriba (rollback interno a propósito).
    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;  -- un error de verdad: se muestra tal cual
      end if;
  end;

  -- ---------- Permisos y definición de la función (no dependen de los datos) ----------
  r := r || ('Permisos: anon o authenticated pueden ejecutar open_pack_for_user|no|' ||
             case when has_function_privilege('anon', 'public.open_pack_for_user(uuid, uuid)', 'execute')
                    or has_function_privilege('authenticated', 'public.open_pack_for_user(uuid, uuid)', 'execute')
                  then 'sí' else 'no' end);
  r := r || ('Permisos: service_role puede ejecutarla|sí|' ||
             case when has_function_privilege('service_role', 'public.open_pack_for_user(uuid, uuid)', 'execute') then 'sí' else 'no' end);
  r := r || ('Permisos: PUBLIC no tiene EXECUTE|no|' ||
             case when exists (select 1 from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
                               where p.oid = 'public.open_pack_for_user(uuid, uuid)'::regprocedure
                                 and x.grantee = 0 and x.privilege_type = 'EXECUTE') then 'sí' else 'no' end);
  r := r || ('Definición: SECURITY DEFINER con search_path fijo|sí|' ||
             case when exists (select 1 from pg_proc p where p.oid = 'public.open_pack_for_user(uuid, uuid)'::regprocedure
                               and p.prosecdef and p.proconfig = array['search_path=public']) then 'sí' else 'no' end);
  v_def := pg_get_functiondef('public.open_pack_for_user(uuid, uuid)'::regprocedure);
  r := r || ('Definición: usa game_day() (reloj de pruebas) y no now()|sí|' ||
             case when position('game_day()' in v_def) > 0 and position('now()' in v_def) = 0 then 'sí' else 'no' end);

  -- ---------- No quedó nada ----------
  r := r || ('Sin datos: cartas de prueba que quedaron|0|' || (select count(*) from public.cards where slug like 'zz-pesos-%'));
  r := r || ('Sin datos: expansiones y sobres de prueba que quedaron|0|' ||
             ((select count(*) from public.card_sets where slug like 'zz-pesos-%') + (select count(*) from public.pack_types where name like 'zz Pesos%')));
  r := r || ('Sin datos: variant_draw_weight volvió a su valor|' || v_ant_variant || '|' ||
             (select variant_draw_weight from public.game_settings where id = true));
  r := r || ('Sin datos: weekly_featured_multiplier volvió a su valor|' || v_ant_weekly || '|' ||
             (select weekly_featured_multiplier from public.game_settings where id = true));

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

select * from pg_temp.prueba_pesos_sorteo();
