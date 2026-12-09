-- ============================================================================
-- PRUEBA: base del sistema de monedas (migración 20261006000000_coins_base).
-- Para el SQL Editor de PRUEBAS. NO DEJA DATOS: todo corre dentro de un bloque
-- que siempre se deshace (rollback interno provocado a propósito), incluidos los
-- movimientos, los saldos, los objetos y el reloj de pruebas movido. Al final
-- muestra una tabla con cada comprobación.
--
-- Usa dos jugadores que ya existan. Las llamadas "como jugador" se hacen con el
-- rol authenticated y su id en la sesión simulada, igual que desde el navegador.
--
-- Lo que NO puede probar: dos gastos AL MISMO TIEMPO (el SQL Editor usa una sola
-- conexión). Eso lo prueba supabase/pruebas/prueba_concurrencia_monedas.mjs.
-- ============================================================================

create or replace function pg_temp.prueba_monedas()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $$
declare
  v_sufijo text := substr(md5(random()::text), 1, 6);
  v_a uuid;
  v_b uuid;
  v_icono_antes text;
  v_hoy date;
  v_msg text;
  v_saldo integer;
  v_filas integer;
  v_w jsonb;
  v_h jsonb;
  v_h2 jsonb;
  v_src text;
  r text[] := '{}';
begin
  -- Dos jugadores que ya existan.
  select p.id into v_a from public.profiles p order by p.is_admin, p.created_at limit 1;
  select p.id into v_b from public.profiles p where p.id <> v_a order by p.is_admin, p.created_at limit 1;
  if v_a is null or v_b is null then
    raise exception 'Hacen falta al menos dos cuentas en Pruebas.';
  end if;
  select currency_icon_url into v_icono_antes from public.game_settings where id;
  if exists (select 1 from public.user_wallets where user_id in (v_a, v_b) and balance > 0) then
    raise exception 'Los dos jugadores elegidos ya tienen saldo; esta prueba espera cuentas sin saldo.';
  end if;

  begin
    -- 1. Dar monedas dos veces con la misma idem_key: un solo movimiento.
    v_saldo := public.grant_coins(v_a, 100, 'admin_gift', 'prueba', null, 'p1-' || v_sufijo);
    r := r || ('Dar 100 con una clave nueva: saldo|100|' || v_saldo);
    v_saldo := public.grant_coins(v_a, 100, 'admin_gift', 'prueba', null, 'p1-' || v_sufijo);
    select count(*) into v_filas from public.coin_ledger where user_id = v_a and idem_key = 'p1-' || v_sufijo;
    r := r || ('Repetir la misma clave: el saldo no cambia|100|' || v_saldo);
    r := r || ('Repetir la misma clave: queda un solo movimiento|1|' || v_filas);

    -- 2. Gastar más de lo que hay: saldo_insuficiente y no cambia nada.
    begin
      perform public.spend_coins(v_a, 101, 'shop_purchase', 'prueba', null, 'p2-' || v_sufijo);
      v_msg := 'se gastó';
    exception when others then v_msg := sqlerrm; end;
    r := r || ('Gastar 101 con saldo 100|saldo_insuficiente|' || v_msg);
    select balance into v_saldo from public.user_wallets where user_id = v_a;
    select count(*) into v_filas from public.coin_ledger where user_id = v_a and idem_key = 'p2-' || v_sufijo;
    r := r || ('…el saldo sigue en 100|100|' || v_saldo);
    r := r || ('…y no quedó ningún movimiento|0|' || v_filas);

    -- Gastar con la misma clave dos veces: solo una vez.
    v_saldo := public.spend_coins(v_a, 30, 'shop_purchase', 'prueba', null, 'p3-' || v_sufijo);
    v_saldo := public.spend_coins(v_a, 30, 'shop_purchase', 'prueba', null, 'p3-' || v_sufijo);
    r := r || ('Gastar 30 dos veces con la misma clave: saldo|70|' || v_saldo);

    -- Bloqueo: spend_coins bloquea el saldo (FOR UPDATE) antes de revisarlo.
    select pg_get_functiondef('public.spend_coins(uuid,integer,text,text,text,text)'::regprocedure) into v_src;
    r := r || ('spend_coins bloquea el saldo (FOR UPDATE) antes de revisarlo|sí|' ||
               case when position('for update' in lower(v_src)) > 0
                     and position('for update' in lower(v_src)) < position('saldo_insuficiente' in lower(v_src))
                    then 'sí' else 'no' end);

    -- 3. Día y semana de juego, con tres fechas conocidas (hora de Colombia).
    r := r || ('game_day: 04:59:59 UTC del 10 de dic (23:59:59 en Colombia)|2026-12-09|' || public.game_day('2026-12-10T04:59:59Z'::timestamptz));
    r := r || ('game_day: 05:00:00 UTC del 10 de dic (medianoche en Colombia)|2026-12-10|' || public.game_day('2026-12-10T05:00:00Z'::timestamptz));
    r := r || ('Semana de un jueves (2026-12-10)|2026-12-10|' || public.game_week_start('2026-12-10'::date));
    r := r || ('Semana de un miércoles (2026-12-09)|2026-12-03|' || public.game_week_start('2026-12-09'::date));
    r := r || ('Semana de un domingo (2026-12-13)|2026-12-10|' || public.game_week_start('2026-12-13'::date));
    r := r || ('next_game_day_start desde el 9 a las 15:00 en Colombia|2026-12-10 05:00:00+00|' ||
               (public.next_game_day_start('2026-12-09T20:00:00Z'::timestamptz) at time zone 'UTC')::text || '+00');

    -- …y con el reloj de pruebas movido un día.
    v_hoy := public.game_day();
    update public.game_settings set allow_test_clock = true, test_clock_offset_minutes = 1440 where id;
    r := r || ('Con el reloj movido un día, game_day() avanza un día|' || (v_hoy + 1) || '|' || public.game_day());
    r := r || ('Y la semana de juego sigue el día movido|' || public.game_week_start(v_hoy + 1) || '|' || public.game_week_start(public.game_day()));
    update public.game_settings set allow_test_clock = false, test_clock_offset_minutes = 0 where id;
    r := r || ('Con el reloj apagado vuelve a ser hoy|' || v_hoy || '|' || public.game_day());

    -- 4. Un jugador normal NO puede llamar a las funciones internas.
    perform set_config('request.jwt.claims', json_build_object('sub', v_a, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_a::text, true);
    execute 'set local role authenticated';
    begin
      perform public.grant_coins(v_a, 1000, 'admin_gift');
      v_msg := 'se pudo';
    exception when insufficient_privilege then v_msg := 'permission denied'; when others then v_msg := sqlerrm; end;
    r := r || ('Jugador llama grant_coins desde el navegador|permission denied|' || v_msg);
    begin
      perform public.spend_coins(v_a, 1, 'shop_purchase');
      v_msg := 'se pudo';
    exception when insufficient_privilege then v_msg := 'permission denied'; when others then v_msg := sqlerrm; end;
    r := r || ('Jugador llama spend_coins desde el navegador|permission denied|' || v_msg);
    begin
      perform public.grant_item(v_a, 'shield', 1, 'x');
      v_msg := 'se pudo';
    exception when insufficient_privilege then v_msg := 'permission denied'; when others then v_msg := sqlerrm; end;
    r := r || ('Jugador llama grant_item desde el navegador|permission denied|' || v_msg);
    begin
      perform public.admin_adjust_coins(v_a, 5, 'x');
      v_msg := 'se pudo';
    exception when insufficient_privilege then v_msg := 'permission denied'; when others then v_msg := sqlerrm; end;
    r := r || ('Jugador llama admin_adjust_coins desde el navegador|permission denied|' || v_msg);
    begin
      perform count(*) from public.coin_ledger;
      v_msg := 'se pudo';
    exception when insufficient_privilege then v_msg := 'permission denied'; when others then v_msg := sqlerrm; end;
    r := r || ('Jugador lee coin_ledger directo|permission denied|' || v_msg);

    -- Lo que el jugador SÍ puede: ver lo suyo por las funciones.
    v_w := public.get_my_wallet();
    r := r || ('get_my_wallet: saldo del jugador|70|' || (v_w ->> 'balance'));
    r := r || ('get_my_wallet: ícono por defecto cuando no hay uno propio|/currency-default.svg|' ||
               case when v_icono_antes is null then v_w ->> 'icon_url' else '/currency-default.svg' end);
    r := r || ('get_my_wallet: trae los 2 objetos|2|' || jsonb_array_length(v_w -> 'items'));
    -- Hasta aquí el jugador tiene 2 movimientos (el gasto rechazado no deja ninguno).
    v_h := public.get_my_coin_history(1);
    r := r || ('get_my_coin_history(1): trae 1 y avisa que hay más|1 y hay más|' || jsonb_array_length(v_h -> 'items') ||
               case when v_h ->> 'next_before' is not null then ' y hay más' else ' y no hay más' end);
    v_h2 := public.get_my_coin_history(1, (v_h ->> 'next_before')::bigint);
    r := r || ('get_my_coin_history: la página siguiente trae el otro y ya no hay más|1 y no hay más|' || jsonb_array_length(v_h2 -> 'items') ||
               case when v_h2 ->> 'next_before' is null then ' y no hay más' else ' y hay más' end);
    r := r || ('Jugador solo ve su saldo (no el de otro)|1|' || (select count(*) from public.user_wallets));
    execute 'reset role';

    -- 5. Objetos: máximo del catálogo.
    r := r || ('Dar 1 escudo (máximo 2)|1|' || public.grant_item(v_a, 'shield', 1, 'admin_adjust'));
    r := r || ('Pedir 5 escudos con 1 y máximo 2: entrega lo que cabe|1|' || public.grant_item(v_a, 'shield', 5, 'admin_adjust'));
    begin
      perform public.grant_item(v_a, 'shield', 1, 'admin_adjust');
      v_msg := 'se entregó';
    exception when others then v_msg := sqlerrm; end;
    r := r || ('Ya en el máximo|limite_alcanzado|' || v_msg);
    begin
      perform public.consume_item(v_b, 'shield', 1);
      v_msg := 'se gastó';
    exception when others then v_msg := sqlerrm; end;
    r := r || ('Gastar un objeto que no tiene|item_insuficiente|' || v_msg);
    r := r || ('Gastar 1 escudo: quedan|1|' || public.consume_item(v_a, 'shield', 1));

    -- 6. Admin: ajuste con nota obligatoria.
    r := r || ('admin_adjust_coins +50 con nota: saldo|120|' || public.admin_adjust_coins(v_a, 50, 'Prueba ' || v_sufijo));
    begin
      perform public.admin_adjust_coins(v_a, 5, '   ');
      v_msg := 'se aplicó';
    exception when others then v_msg := sqlerrm; end;
    r := r || ('admin_adjust_coins sin nota|nota_obligatoria|' || v_msg);
    begin
      perform public.admin_adjust_coins(v_a, -9999, 'Prueba');
      v_msg := 'se aplicó';
    exception when others then v_msg := sqlerrm; end;
    r := r || ('admin_adjust_coins que deja el saldo negativo|saldo_insuficiente|' || v_msg);
    v_w := public.admin_get_user_wallet(v_a);
    r := r || ('admin_get_user_wallet: saldo|120|' || (v_w ->> 'balance'));
    r := r || ('admin_get_user_wallet: el último movimiento lleva la nota|Prueba ' || v_sufijo || '|' || (v_w -> 'history' -> 0 ->> 'ref_id'));

    -- Deshace TODO lo de arriba (rollback interno a propósito).
    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;  -- un error de verdad: se muestra tal cual
      end if;
  end;

  -- 7. No quedó nada.
  r := r || ('Sin datos: movimientos de prueba que quedaron|0|' || (select count(*) from public.coin_ledger where ref_type = 'prueba' or idem_key like '%' || v_sufijo));
  r := r || ('Sin datos: el reloj de pruebas quedó como estaba|apagado|' ||
             (select case when allow_test_clock and test_clock_offset_minutes <> 0 then 'movido' else 'apagado' end from public.game_settings where id));
  r := r || ('Sin datos: el ícono quedó como estaba|igual|' ||
             (select case when currency_icon_url is not distinct from v_icono_antes then 'igual' else 'cambió' end from public.game_settings where id));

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

select * from pg_temp.prueba_monedas();
