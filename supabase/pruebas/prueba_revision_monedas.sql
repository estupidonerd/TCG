-- ============================================================================
-- PRUEBA: arreglos de la revisión de monedas (migración
-- 20261007000000_coins_review_fixes). Para el SQL Editor de PRUEBAS.
-- NO DEJA DATOS: todo corre dentro de un bloque que siempre se deshace
-- (rollback interno provocado a propósito). Al final muestra una tabla con cada
-- comprobación.
--
-- Usa dos cuentas que NO tengan saldo todavía (nunca la tuya si ya tiene). Las
-- llamadas «como jugador» se hacen con el rol authenticated y su id en la sesión
-- simulada, igual que desde el navegador.
--
--   1. get_my_coin_history pide límite + 1: páginas completas, justo múltiplo del
--      límite, jugador sin movimientos, límites fuera de rango, sin notas internas.
--   2. admin_adjust_coins da monto_invalido en el rango extremo y todo lo de antes
--      sigue igual (nota obligatoria, saldo insuficiente, topes exactos).
--   3. Los permisos no cambiaron.
-- ============================================================================

create or replace function pg_temp.prueba_revision_monedas()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $$
declare
  v_sufijo text := substr(md5(random()::text), 1, 6);
  v_a uuid;
  v_b uuid;
  v_msg text;
  v_saldo integer;
  v_p1 jsonb;
  v_p2 jsonb;
  v_p3 jsonb;
  v_def text;
  v_i integer;
  r text[] := '{}';
begin
  -- Dos cuentas sin saldo.
  select p.id into v_a from public.profiles p
  where not exists (select 1 from public.user_wallets w where w.user_id = p.id)
  order by p.is_admin, p.created_at limit 1;
  select p.id into v_b from public.profiles p
  where p.id <> v_a and not exists (select 1 from public.user_wallets w where w.user_id = p.id)
  order by p.is_admin, p.created_at limit 1;
  if v_a is null or v_b is null then
    raise exception 'Hacen falta dos cuentas sin saldo en Pruebas.';
  end if;

  begin
    -- Datos: la cuenta A con 8 movimientos y la B con 6.
    for v_i in 1..8 loop
      perform public.grant_coins(v_a, v_i, case when v_i % 2 = 1 then 'medal' else 'daily_correct' end, 'prueba', null, 'ra' || v_i || '-' || v_sufijo);
    end loop;
    for v_i in 1..6 loop
      perform public.grant_coins(v_b, v_i, 'medal', 'prueba', null, 'rb' || v_i || '-' || v_sufijo);
    end loop;

    -- ¿Quedó la versión nueva de las dos funciones?
    select pg_get_functiondef('public.get_my_coin_history(integer,bigint)'::regprocedure) into v_def;
    r := r || ('get_my_coin_history pide límite + 1|sí|' || case when position('v_limit + 1' in v_def) > 0 then 'sí' else 'no' end);
    r := r || ('…y ya no cuenta todo el libro|sí|' || case when position('count(*) from public.coin_ledger' in lower(v_def)) = 0 then 'sí' else 'no' end);
    select pg_get_functiondef('public.admin_adjust_coins(uuid,integer,text)'::regprocedure) into v_def;
    r := r || ('admin_adjust_coins revisa el rango extremo|sí|' || case when position('abs(p_amount::bigint)' in v_def) > 0 then 'sí' else 'no' end);

    -- 1. Historial, como el jugador A.
    perform set_config('request.jwt.claims', json_build_object('sub', v_a, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_a::text, true);
    execute 'set local role authenticated';
    v_p1 := public.get_my_coin_history(3);
    v_p2 := public.get_my_coin_history(3, (v_p1 ->> 'next_before')::bigint);
    v_p3 := public.get_my_coin_history(3, (v_p2 ->> 'next_before')::bigint);
    r := r || ('8 movimientos de 3 en 3: tamaños de las páginas|3 + 3 + 2|' ||
               jsonb_array_length(v_p1 -> 'items') || ' + ' || jsonb_array_length(v_p2 -> 'items') || ' + ' || jsonb_array_length(v_p3 -> 'items'));
    r := r || ('…solo la última página dice que no hay más|sí|' ||
               case when v_p1 ->> 'next_before' is not null and v_p2 ->> 'next_before' is not null and v_p3 ->> 'next_before' is null then 'sí' else 'no' end);
    r := r || ('…las 3 páginas traen 8 movimientos distintos, del más nuevo al más viejo|8 distintos y en orden|' ||
               (select count(distinct x ->> 'id') from jsonb_array_elements((v_p1 -> 'items') || (v_p2 -> 'items') || (v_p3 -> 'items')) x) || ' distintos' ||
               case when (select bool_and((a.v)::bigint > (b.v)::bigint)
                          from (select (x ->> 'id') as v, row_number() over () as k from jsonb_array_elements((v_p1 -> 'items') || (v_p2 -> 'items') || (v_p3 -> 'items')) x) a
                          join (select (x ->> 'id') as v, row_number() over () as k from jsonb_array_elements((v_p1 -> 'items') || (v_p2 -> 'items') || (v_p3 -> 'items')) x) b on b.k = a.k + 1)
                    then ' y en orden' else ' y desordenados' end);
    r := r || ('Cada movimiento trae id, monto, motivo, etiqueta y fecha (nunca la nota interna)|amount,created_at,id,label,reason|' ||
               (select string_agg(k, ',' order by k) from jsonb_object_keys(v_p1 -> 'items' -> 0) k));
    execute 'reset role';

    -- Justo múltiplo del límite (6 de 3 en 3), como el jugador B.
    perform set_config('request.jwt.claims', json_build_object('sub', v_b, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_b::text, true);
    execute 'set local role authenticated';
    v_p1 := public.get_my_coin_history(3);
    v_p2 := public.get_my_coin_history(3, (v_p1 ->> 'next_before')::bigint);
    r := r || ('6 movimientos de 3 en 3: la segunda página trae 3 y no avisa de una tercera|3 y no hay más|' ||
               jsonb_array_length(v_p2 -> 'items') || case when v_p2 ->> 'next_before' is null then ' y no hay más' else ' y hay más' end);
    r := r || ('Límite 0 se acota a 1 fila|1|' || jsonb_array_length(public.get_my_coin_history(0) -> 'items'));
    r := r || ('Límite 1000 trae todo (máximo 100)|6|' || jsonb_array_length(public.get_my_coin_history(1000) -> 'items'));
    execute 'reset role';

    -- 2. admin_adjust_coins en el rango extremo.
    begin perform public.admin_adjust_coins(v_a, -2147483648, 'prueba'); v_msg := 'se aplicó'; exception when others then v_msg := sqlerrm; end;
    r := r || ('admin_adjust_coins con -2147483648|monto_invalido|' || v_msg);
    begin perform public.admin_adjust_coins(v_a, 2147483647, 'prueba'); v_msg := 'se aplicó'; exception when others then v_msg := sqlerrm; end;
    r := r || ('admin_adjust_coins con 2147483647|monto_invalido|' || v_msg);
    begin perform public.admin_adjust_coins(v_a, 100000001, 'prueba'); v_msg := 'se aplicó'; exception when others then v_msg := sqlerrm; end;
    r := r || ('admin_adjust_coins con 100000001|monto_invalido|' || v_msg);
    begin perform public.admin_adjust_coins(v_a, -100000001, 'prueba'); v_msg := 'se aplicó'; exception when others then v_msg := sqlerrm; end;
    r := r || ('admin_adjust_coins con -100000001|monto_invalido|' || v_msg);
    begin perform public.admin_adjust_coins(v_a, 0, 'prueba'); v_msg := 'se aplicó'; exception when others then v_msg := sqlerrm; end;
    r := r || ('admin_adjust_coins con 0|monto_invalido|' || v_msg);
    select balance into v_saldo from public.user_wallets where user_id = v_a;
    r := r || ('…y los montos inválidos no cambiaron el saldo (1+2+…+8)|36|' || v_saldo);
    r := r || ('El tope exacto (+100000000) sí se puede dar|' || (36 + 100000000) || '|' || public.admin_adjust_coins(v_a, 100000000, 'tope ' || v_sufijo));
    r := r || ('…y el tope exacto negativo (-100000000) sí se puede quitar|36|' || public.admin_adjust_coins(v_a, -100000000, 'tope ' || v_sufijo));
    begin perform public.admin_adjust_coins(v_a, 5, '   '); v_msg := 'se aplicó'; exception when others then v_msg := sqlerrm; end;
    r := r || ('Lo de antes: sin nota|nota_obligatoria|' || v_msg);
    begin perform public.admin_adjust_coins(v_a, -37, 'prueba'); v_msg := 'se aplicó'; exception when others then v_msg := sqlerrm; end;
    r := r || ('Lo de antes: restar más del saldo|saldo_insuficiente|' || v_msg);
    r := r || ('Lo de antes: +50 con nota|86|' || public.admin_adjust_coins(v_a, 50, 'más ' || v_sufijo));
    r := r || ('Lo de antes: -50 con nota|36|' || public.admin_adjust_coins(v_a, -50, 'menos ' || v_sufijo));

    -- 3. Permisos sin cambios.
    perform set_config('request.jwt.claims', json_build_object('sub', v_a, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_a::text, true);
    execute 'set local role authenticated';
    begin perform public.admin_adjust_coins(v_a, 5, 'x'); v_msg := 'se pudo'; exception when insufficient_privilege then v_msg := 'permission denied'; when others then v_msg := sqlerrm; end;
    r := r || ('Jugador llama admin_adjust_coins desde el navegador|permission denied|' || v_msg);
    begin perform public.get_my_coin_history(); v_msg := 'se pudo'; exception when others then v_msg := sqlerrm; end;
    r := r || ('Jugador llama get_my_coin_history|se pudo|' || v_msg);
    execute 'reset role';
    execute 'set local role anon';
    begin perform public.get_my_coin_history(); v_msg := 'se pudo'; exception when insufficient_privilege then v_msg := 'permission denied'; when others then v_msg := sqlerrm; end;
    r := r || ('Visitante (anon) llama get_my_coin_history|permission denied|' || v_msg);
    execute 'reset role';

    -- Deshace TODO lo de arriba (rollback interno a propósito).
    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;  -- un error de verdad: se muestra tal cual
      end if;
  end;

  -- No quedó nada.
  r := r || ('Sin datos: movimientos de prueba que quedaron|0|' || (select count(*) from public.coin_ledger where ref_type = 'prueba' or idem_key like '%' || v_sufijo or ref_id like '%' || v_sufijo));
  r := r || ('Sin datos: las dos cuentas siguen sin saldo|0|' || (select count(*) from public.user_wallets where user_id in (v_a, v_b)));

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

select * from pg_temp.prueba_revision_monedas();
