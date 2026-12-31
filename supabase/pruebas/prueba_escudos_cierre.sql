-- ============================================================================
-- PRUEBA: escudos de racha, semanas cerradas y entrega (migración 20261201000000_shields_at_week_close).
-- Para el SQL Editor de PRUEBAS. NO DEJA DATOS: todo corre dentro de un bloque que siempre se deshace. Crea
-- cuentas de mentira (@example.invalid), mueve el reloj de pruebas solo dentro del bloque y simula a los
-- jugadores con el rol `authenticated`. Necesita al menos una carta común o rara visible.
--
-- Semana 1 = la primera semana desde el arranque (game_settings.legendary_cycle_start). En los patrones, cada
-- letra es un día de jueves a miércoles: H = jugado, E = cubierto con escudo, F = sin jugar ni cubrir.
-- ============================================================================

create or replace function pg_temp.reloj(p_cuando timestamp)
returns void language plpgsql as $$
begin
  update public.game_settings set allow_test_clock = true,
    test_clock_offset_minutes = round(extract(epoch from ((p_cuando at time zone 'America/Bogota') - now())) / 60)::integer;
end;
$$;

-- El reloj a las 12:00 de un día.
create or replace function pg_temp.dia(p_dia date)
returns void language sql as $$ select pg_temp.reloj(p_dia + time '12:00') $$;

create or replace function pg_temp.como(p_uid uuid, p_sql text)
returns jsonb language plpgsql as $$
declare v jsonb;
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

-- Una cuenta de mentira registrada el día indicado (a las 12:00).
create or replace function pg_temp.cuenta(p_nombre text, p_registro date)
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email, raw_user_meta_data)
  values (v_id, 'escudos-' || v_id || '@example.invalid', json_build_object('full_name', 'Prueba ' || p_nombre)::jsonb);
  update public.profiles set created_at = (p_registro + time '12:00') at time zone 'America/Bogota' where id = v_id;
  return v_id;
end;
$$;

create or replace function pg_temp.dar(p_uid uuid, p_cuantos integer)
returns void language plpgsql as $$
begin
  perform public.grant_item(p_uid, 'shield', p_cuantos, 'admin_adjust');
exception when others then
  -- Inventario lleno: se sigue, y el caso mostrará cuántos quedaron.
  if sqlerrm <> 'limite_alcanzado' then raise; end if;
end;
$$;

-- Juega (completa el reto) los días marcados con H, cada uno a las 12:00 de su día.
create or replace function pg_temp.jugar(p_uid uuid, p_semana date, p_patron text)
returns void language plpgsql as $$
declare i integer;
begin
  for i in 0..length(p_patron) - 1 loop
    if substr(p_patron, i + 1, 1) = 'H' then
      perform pg_temp.dia(p_semana + i);
      insert into public.daily_rounds (day, question_count) values (p_semana + i, 3) on conflict (day) do nothing;
      insert into public.daily_attempts (user_id, day) values (p_uid, p_semana + i) on conflict (user_id, day) do nothing;
      update public.daily_attempts set completed_at = public.game_now()
      where user_id = p_uid and day = p_semana + i and completed_at is null;
    end if;
  end loop;
end;
$$;

create or replace function pg_temp.abrir(p_uid uuid)
returns jsonb language sql as $$ select pg_temp.como(p_uid, 'public.get_my_week()') $$;

create or replace function pg_temp.patron(p_uid uuid, p_semana date)
returns text language sql as $$
  select string_agg(case
    when exists (select 1 from public.daily_attempts a where a.user_id = p_uid and a.day = p_semana + i and a.completed_at is not null) then 'H'
    when exists (select 1 from public.shield_uses s where s.user_id = p_uid and s.day = p_semana + i) then 'E'
    else 'F' end, '' order by i)
  from generate_series(0, 6) as i;
$$;

create or replace function pg_temp.escudos(p_uid uuid)
returns integer language sql as $$
  select coalesce((select quantity from public.user_items where user_id = p_uid and item_key = 'shield'), 0);
$$;

-- Semanas entregadas, como «s1,s3».
create or replace function pg_temp.entregas(p_uid uuid, p_w1 date)
returns text language sql as $$
  select coalesce(string_agg('s' || ((week_start - p_w1) / 7 + 1), ',' order by week_start), 'ninguna')
  from public.weekly_claims where user_id = p_uid;
$$;

create or replace function pg_temp.prueba_escudos()
returns table (n integer, caso text, esperado text, obtenido text, resultado text)
language plpgsql as $$
declare
  r text[] := '{}';
  v_l date;
  w1 date;
  w2 date;
  w3 date;
  w4 date;
  u uuid;
  v_item uuid;
  v_j jsonb;
  v_txt text;
  v_cuentas uuid[] := '{}';
  v_reloj_antes text;
begin
  select legendary_cycle_start into v_l from public.game_settings where id = true;
  w1 := public.game_week_start(v_l + 6);
  w2 := w1 + 7;
  w3 := w1 + 14;
  w4 := w1 + 21;
  select allow_test_clock::text || '/' || test_clock_offset_minutes::text into v_reloj_antes from public.game_settings where id = true;

  begin
    update public.game_settings set weekly_streak_bonus_credits = 150 where id = true;
    insert into public.shop_items (kind, title, price, quantity, active, sort_order)
    values ('shield', 'Escudo de prueba', 10, 1, true, 999) returning id into v_item;

    -- ===== 1 =====
    u := pg_temp.cuenta('1', w1 - 10); v_cuentas := v_cuentas || u;
    perform pg_temp.dia(w1); perform pg_temp.dar(u, 2);
    perform pg_temp.jugar(u, w1, 'HHFFHHF');
    perform pg_temp.dia(w2); perform pg_temp.abrir(u);
    r := r || ('1. Semana 1 HHFFHHF con 2 escudos: cubre dos y no entrega|HHEEHHF · ninguna · 0|' || pg_temp.patron(u, w1) || ' · ' || pg_temp.entregas(u, w1) || ' · ' || pg_temp.escudos(u));
    perform pg_temp.dar(u, 2); perform pg_temp.abrir(u);
    r := r || ('1. Comprar escudos en la semana 2 no cambia la semana 1|HHEEHHF · ninguna · 2|' || pg_temp.patron(u, w1) || ' · ' || pg_temp.entregas(u, w1) || ' · ' || pg_temp.escudos(u));
    perform pg_temp.jugar(u, w2, 'HHHHHHH');
    r := r || ('1. Semana 2 completa: entrega y quedan los 2 escudos|s2 · 2|' || pg_temp.entregas(u, w1) || ' · ' || pg_temp.escudos(u));

    -- ===== 2 =====
    u := pg_temp.cuenta('2', w1 - 10); v_cuentas := v_cuentas || u;
    perform pg_temp.dia(w1); perform pg_temp.dar(u, 2);
    perform pg_temp.jugar(u, w1, 'HHHFHHF');
    perform pg_temp.dia(w2); perform pg_temp.abrir(u);
    r := r || ('2. HHHFHHF con 2 escudos: entrega|HHHEHHE · s1 · 0|' || pg_temp.patron(u, w1) || ' · ' || pg_temp.entregas(u, w1) || ' · ' || pg_temp.escudos(u));

    -- ===== 3a =====
    u := pg_temp.cuenta('3a', w1 - 10); v_cuentas := v_cuentas || u;
    perform pg_temp.jugar(u, w1, 'HHHHFFH');
    perform pg_temp.dia(w2); perform pg_temp.dar(u, 2); perform pg_temp.abrir(u);
    r := r || ('3a. 2 fallos sin escudos; compra 2 en la semana 2: la semana 1 no cambia|HHHHFFH · ninguna · 2|' || pg_temp.patron(u, w1) || ' · ' || pg_temp.entregas(u, w1) || ' · ' || pg_temp.escudos(u));
    perform pg_temp.dia(w2 + 2); perform pg_temp.abrir(u);
    r := r || ('3a. …esos 2 cubren los fallos de la semana 2, no los de la 1|HHHHFFH · EEFFFFF · 0|' || pg_temp.patron(u, w1) || ' · ' || pg_temp.patron(u, w2) || ' · ' || pg_temp.escudos(u));

    -- ===== 3b =====
    u := pg_temp.cuenta('3b', w1 - 10); v_cuentas := v_cuentas || u;
    perform pg_temp.jugar(u, w1, 'HHHHFFF');
    perform pg_temp.dia(w2); perform pg_temp.dar(u, 2); perform pg_temp.abrir(u);
    begin perform public.grant_item(u, 'shield', 1, 'admin_adjust'); v_txt := 'sin error'; exception when others then v_txt := sqlerrm; end;
    perform pg_temp.abrir(u);
    r := r || ('3b. 3 fallos; compra 2 y otro más: el tercero no cabe y la semana 1 no cambia|limite_alcanzado · HHHHFFF · ninguna · 2|' || v_txt || ' · ' || pg_temp.patron(u, w1) || ' · ' || pg_temp.entregas(u, w1) || ' · ' || pg_temp.escudos(u));

    -- ===== 4 =====
    u := pg_temp.cuenta('4', w1 - 10); v_cuentas := v_cuentas || u;
    perform pg_temp.dia(w1); perform pg_temp.dar(u, 2);
    perform pg_temp.jugar(u, w1, 'HHHHHHF');
    perform pg_temp.dia(w3); perform pg_temp.abrir(u);
    r := r || ('4. Vuelve en la semana 3: la 1 se completa y entrega|HHHHHHE · s1|' || pg_temp.patron(u, w1) || ' · ' || pg_temp.entregas(u, w1));
    r := r || ('4. …el segundo escudo cubre el primer día de la semana 2; la 3 empieza con 0|EFFFFFF · FFFFFFF · 0|' || pg_temp.patron(u, w2) || ' · ' || pg_temp.patron(u, w3) || ' · ' || pg_temp.escudos(u));

    -- ===== 5 =====
    u := pg_temp.cuenta('5a', w1 - 10); v_cuentas := v_cuentas || u;
    perform pg_temp.dia(w1); perform pg_temp.dar(u, 1);
    perform pg_temp.jugar(u, w1, 'HHHHHHF');
    perform pg_temp.jugar(u, w2, 'FFHFFFF');   -- vuelve el sábado y solo juega el reto
    r := r || ('5a. Vuelve días después y solo juega el reto, sin abrir Semanal: se aplica y entrega|HHHHHHE · s1 · 0|' || pg_temp.patron(u, w1) || ' · ' || pg_temp.entregas(u, w1) || ' · ' || pg_temp.escudos(u));
    r := r || ('5a. …y el bono atrasado queda con la fecha en que se entrega|' || (w2 + 2) || '|' ||
      coalesce((select public.game_day(created_at)::text from public.coin_ledger where user_id = u and reason = 'weekly_streak_bonus'), 'sin bono'));

    u := pg_temp.cuenta('5b', w1 - 10); v_cuentas := v_cuentas || u;
    perform pg_temp.dia(w1); perform pg_temp.dar(u, 1);
    perform pg_temp.jugar(u, w1, 'HHHHHHF');
    perform pg_temp.dia(w2 + 2); perform public.grant_coins(u, 100, 'admin_gift', 'prueba', 'x', 'escudos-5b');
    v_j := pg_temp.como(u, 'public.buy_shop_item(''' || v_item || ''')');
    r := r || ('5b. Igual, pero lo primero que hace es comprar un escudo: se aplica antes y entrega|sin error · HHHHHHE · s1 · 1|' || coalesce(v_j ->> '__error', 'sin error') || ' · ' || pg_temp.patron(u, w1) || ' · ' || pg_temp.entregas(u, w1) || ' · ' || pg_temp.escudos(u));

    u := pg_temp.cuenta('5c', w1 - 10); v_cuentas := v_cuentas || u;
    perform pg_temp.dia(w1); perform pg_temp.dar(u, 2);
    perform pg_temp.jugar(u, w1, 'HHHHHHF');
    perform pg_temp.dia(w2 + 1); perform public.grant_coins(u, 100, 'admin_gift', 'prueba', 'x', 'escudos-5c');
    v_j := pg_temp.como(u, 'public.buy_shop_item(''' || v_item || ''')');
    r := r || ('5c. Con 2 escudos que ya deberían estar gastados, la compra los aplica y no dice inventario lleno|sin error · 1|' || coalesce(v_j ->> '__error', 'sin error') || ' · ' || pg_temp.escudos(u));

    -- ===== 6 =====
    u := pg_temp.cuenta('6', w1 - 10); v_cuentas := v_cuentas || u;
    perform pg_temp.jugar(u, w1, 'HHHHHFF');
    perform pg_temp.dia(w1 + 6); perform pg_temp.dar(u, 1);
    v_j := pg_temp.abrir(u);
    r := r || ('6. Semana en curso: compra el miércoles, cubre el martes; el miércoles sigue por jugar|completed,completed,completed,completed,completed,covered,today · 0|' ||
      (select string_agg(e ->> 'status', ',' order by o) from jsonb_array_elements(v_j -> 'days') with ordinality t(e, o)) || ' · ' || pg_temp.escudos(u));
    perform pg_temp.jugar(u, w1, 'FFFFFFH');
    r := r || ('6. …al jugar el miércoles se entrega|s1|' || pg_temp.entregas(u, w1));

    -- ===== 7 =====
    u := pg_temp.cuenta('7', w1 - 10); v_cuentas := v_cuentas || u;
    perform pg_temp.dia(w1); perform pg_temp.dar(u, 2);
    perform pg_temp.dia(w1 + 2); perform pg_temp.abrir(u); perform pg_temp.dar(u, 2);
    perform pg_temp.dia(w1 + 4); perform pg_temp.abrir(u); perform pg_temp.dar(u, 2);
    perform pg_temp.dia(w1 + 6); perform pg_temp.abrir(u); perform pg_temp.dar(u, 1);
    perform pg_temp.dia(w2); perform pg_temp.abrir(u);
    r := r || ('7. Semana completada solo con escudos: entrega|EEEEEEE · s1 · 0|' || pg_temp.patron(u, w1) || ' · ' || pg_temp.entregas(u, w1) || ' · ' || pg_temp.escudos(u));

    -- ===== 8 =====
    u := pg_temp.cuenta('8a', w1 + 5); v_cuentas := v_cuentas || u;   -- se registra el martes
    perform pg_temp.dia(w1 + 5); perform pg_temp.dar(u, 1); perform pg_temp.abrir(u);
    r := r || ('8a. El día del registro, el escudo de bienvenida sigue ahí|1|' || pg_temp.escudos(u));
    perform pg_temp.dia(w1 + 6); perform pg_temp.abrir(u);
    r := r || ('8a. No jugó ese día: se gasta al cerrar, y no cubre días anteriores al registro|FFFFFEF · 0|' || pg_temp.patron(u, w1) || ' · ' || pg_temp.escudos(u));

    u := pg_temp.cuenta('8b', w1 - 10); v_cuentas := v_cuentas || u;
    perform pg_temp.dia(w1 - 3); perform pg_temp.dar(u, 2); perform pg_temp.abrir(u);
    perform pg_temp.dia(w1); perform pg_temp.abrir(u);
    r := r || ('8b. Cuenta anterior al arranque: no gasta en días anteriores al arranque|0 · 2|' ||
      (select count(*) from public.shield_uses where user_id = u) || ' · ' || pg_temp.escudos(u));
    perform pg_temp.dia(w1 + 1); perform pg_temp.abrir(u);
    r := r || ('8b. …y sí en el primer día del juego, cuando cierra|EFFFFFF · 1|' || pg_temp.patron(u, w1) || ' · ' || pg_temp.escudos(u));

    -- ===== 9 =====
    u := pg_temp.cuenta('9', w1 - 10); v_cuentas := v_cuentas || u;
    perform pg_temp.dia(w1); perform pg_temp.dar(u, 2);
    perform pg_temp.jugar(u, w1, 'HHHHHFF');
    perform pg_temp.dia(w2); perform pg_temp.abrir(u); perform pg_temp.abrir(u); perform public.apply_auto_shields(u);
    r := r || ('9. Tres llamadas seguidas: un gasto por día, una entrega, un bono y una carta|2 · 2 · 1 · 1 · 1|' ||
      (select count(*) from public.shield_uses where user_id = u) || ' · ' ||
      (select count(*) from public.item_ledger where user_id = u and reason = 'weekly_shield') || ' · ' ||
      (select count(*) from public.weekly_claims where user_id = u) || ' · ' ||
      (select count(*) from public.coin_ledger where user_id = u and reason = 'weekly_streak_bonus') || ' · ' ||
      (select coalesce(sum(quantity), 0) from public.user_cards
       where user_id = u and card_id = (select card_id from public.weekly_cards where week_start = w1)));

    -- ===== 10 =====
    u := pg_temp.cuenta('10', w1 - 10); v_cuentas := v_cuentas || u;
    perform pg_temp.dia(w1); perform pg_temp.dar(u, 2);
    perform pg_temp.jugar(u, w1, 'HHHHHFF');
    perform pg_temp.dia(w4); perform pg_temp.abrir(u);
    r := r || ('10. Ausencia planeada: vuelve 3 semanas después y recibe la semana 1|HHHHHEE · s1|' || pg_temp.patron(u, w1) || ' · ' || pg_temp.entregas(u, w1));
    r := r || ('10. …las semanas 2 y 3 quedan perdidas y termina con 0|FFFFFFF · FFFFFFF · 0|' || pg_temp.patron(u, w2) || ' · ' || pg_temp.patron(u, w3) || ' · ' || pg_temp.escudos(u));

    -- ===== 11 =====
    u := pg_temp.cuenta('11', w1 - 10); v_cuentas := v_cuentas || u;
    perform pg_temp.dia(w1); perform pg_temp.dar(u, 2);
    perform pg_temp.dia(w4); perform pg_temp.abrir(u);
    r := r || ('11. No vuelve en 3 semanas: los 2 se gastan en los primeros fallos|EEFFFFF · FFFFFFF · 0 · ninguna|' || pg_temp.patron(u, w1) || ' · ' || pg_temp.patron(u, w2) || ' · ' || pg_temp.escudos(u) || ' · ' || pg_temp.entregas(u, w1));

    -- ===== 12 =====
    u := pg_temp.cuenta('12', w1 - 10); v_cuentas := v_cuentas || u;
    perform pg_temp.dia(w1); perform pg_temp.dar(u, 1);
    perform pg_temp.jugar(u, w1, 'HHHHHFF');
    perform pg_temp.dia(w2); perform pg_temp.dar(u, 1); perform pg_temp.abrir(u);
    r := r || ('12. Tenía 1 al cierre y compra otro después: a la semana 1 solo le vale el que tenía|HHHHHEF · ninguna · 1|' || pg_temp.patron(u, w1) || ' · ' || pg_temp.entregas(u, w1) || ' · ' || pg_temp.escudos(u));

    -- ===== 13 =====
    u := pg_temp.cuenta('13a', w1 - 10); v_cuentas := v_cuentas || u;
    perform pg_temp.jugar(u, w1, 'HHHHHHF');
    perform pg_temp.reloj(w2 + time '00:02'); perform pg_temp.dar(u, 1); perform pg_temp.abrir(u);
    r := r || ('13a. Recibido el jueves 00:02: ya no vale para la semana que cerró|HHHHHHF · ninguna · 1|' || pg_temp.patron(u, w1) || ' · ' || pg_temp.entregas(u, w1) || ' · ' || pg_temp.escudos(u));

    u := pg_temp.cuenta('13b', w1 - 10); v_cuentas := v_cuentas || u;
    perform pg_temp.jugar(u, w1, 'HHHHHHF');
    perform pg_temp.reloj((w1 + 6) + time '23:58'); perform pg_temp.dar(u, 1);
    perform pg_temp.dia(w3); perform pg_temp.abrir(u);
    r := r || ('13b. Recibido el miércoles 23:58: sí vale, aunque entre semanas después|HHHHHHE · s1|' || pg_temp.patron(u, w1) || ' · ' || pg_temp.entregas(u, w1));

    -- ===== 14 =====
    u := pg_temp.cuenta('14', w1 - 10); v_cuentas := v_cuentas || u;
    perform pg_temp.jugar(u, w1, 'HHHHHHF');
    perform pg_temp.dia(w2); perform public.admin_grant_item(u, 'shield', 1, 'regalo de prueba'); perform pg_temp.abrir(u);
    r := r || ('14. Un escudo regalado después del cierre cuenta igual que uno comprado|HHHHHHF · ninguna · 1|' || pg_temp.patron(u, w1) || ' · ' || pg_temp.entregas(u, w1) || ' · ' || pg_temp.escudos(u));

    -- ===== 15 =====
    r := r || ('15. Un jugador no puede llamar a apply_auto_shields|permission denied for function apply_auto_shields|' ||
      coalesce(pg_temp.como(u, 'public.apply_auto_shields(''' || u || '''::uuid)') ->> '__error', 'sin error'));
    r := r || ('15. Cada día cubierto tiene exactamente un gasto en el libro de objetos|0|' ||
      (select count(*) from unnest(v_cuentas) c(id)
       where (select count(*) from public.shield_uses s where s.user_id = c.id)
          <> (select count(*) from public.item_ledger l where l.user_id = c.id and l.reason = 'weekly_shield'))::text);

    raise exception 'deshacer';
  exception when others then
    if sqlerrm <> 'deshacer' then
      raise;
    end if;
  end;

  r := r || ('No queda ninguna cuenta de prueba|0|' || (select count(*) from auth.users where email like 'escudos-%@example.invalid'));
  r := r || ('El reloj de pruebas quedó como estaba|' || v_reloj_antes || '|' ||
    (select allow_test_clock::text || '/' || test_clock_offset_minutes::text from public.game_settings where id = true));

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

select * from pg_temp.prueba_escudos();
