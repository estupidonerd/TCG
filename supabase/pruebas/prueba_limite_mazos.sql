-- ============================================================================
-- PRUEBA: límite de mazos por jugador (migración
-- 20261005000000_max_decks_per_user). Para el SQL Editor de PRUEBAS.
-- NO DEJA DATOS: todo corre dentro de un bloque que siempre se deshace
-- (rollback interno provocado a propósito), incluido el cambio temporal del
-- límite. Al final muestra una tabla con cada comprobación.
--
-- Los mazos se crean como un jugador de verdad (rol authenticated con su id en
-- la sesión simulada), igual que desde el navegador.
--
-- Lo que esta prueba NO puede hacer: dos creaciones al mismo tiempo. El SQL
-- Editor usa una sola conexión; el bloqueo por jugador (advisory lock) se
-- comprobó en local.
-- ============================================================================

create or replace function pg_temp.prueba_limite_mazos()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $$
declare
  v_user uuid;
  v_antes integer;
  v_limite_antes integer;
  v_nuevo uuid;
  v_msg text;
  r text[] := '{}';
begin
  -- Un jugador que pueda guardar mazos.
  select p.id into v_user
  from public.profiles p
  where not public.is_banned(p.id)
  order by p.is_admin, p.created_at
  limit 1;
  if v_user is null then
    raise exception 'Hace falta al menos un jugador no baneado.';
  end if;
  select count(*) into v_antes from public.decks where user_id = v_user;
  select max_decks_per_user into v_limite_antes from public.game_settings where id;

  r := r || ('Valor del límite después de la migración|1|' || v_limite_antes);

  begin
    -- 2. El límite no acepta 0.
    begin
      update public.game_settings set max_decks_per_user = 0 where id;
      v_msg := 'se aceptó';
    exception when check_violation then v_msg := 'rechazado';
    end;
    r := r || ('El límite no acepta 0|rechazado|' || v_msg);

    -- Límite = los mazos que ya tiene + 1: puede crear uno más y no dos.
    update public.game_settings set max_decks_per_user = v_antes + 1 where id;
    perform set_config('request.jwt.claims', json_build_object('sub', v_user, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_user::text, true);

    execute 'set local role authenticated';
    begin
      v_nuevo := public.save_deck(null, 'PRUEBA LIMITE', '[]'::jsonb);
      v_msg := 'se creó';
    exception when others then v_msg := sqlerrm; end;
    execute 'reset role';
    r := r || ('Por debajo del límite: crea un mazo|se creó|' || v_msg);

    execute 'set local role authenticated';
    begin
      perform public.save_deck(null, 'PRUEBA LIMITE 2', '[]'::jsonb);
      v_msg := 'se creó';
    exception when others then v_msg := sqlerrm; end;
    execute 'reset role';
    r := r || ('En el límite: no crea otro|Llegaste al máximo de mazos.|' || v_msg);

    -- Bajar el límite a 1: conserva todos sus mazos, los puede editar, no crea.
    update public.game_settings set max_decks_per_user = 1 where id;
    r := r || ('Límite bajado a 1: conserva todos sus mazos|' || (v_antes + 1) || '|' ||
               (select count(*) from public.decks where user_id = v_user));

    execute 'set local role authenticated';
    begin
      perform public.save_deck(v_nuevo, 'PRUEBA LIMITE EDITADO', '[]'::jsonb);
      v_msg := 'se editó';
    exception when others then v_msg := sqlerrm; end;
    execute 'reset role';
    r := r || ('Límite bajado a 1: puede editar un mazo|se editó|' || v_msg);

    execute 'set local role authenticated';
    begin
      perform public.save_deck(null, 'PRUEBA LIMITE 3', '[]'::jsonb);
      v_msg := 'se creó';
    exception when others then v_msg := sqlerrm; end;
    execute 'reset role';
    r := r || ('Límite bajado a 1: no crea otro|Llegaste al máximo de mazos.|' || v_msg);

    -- Deshace TODO lo de arriba (rollback interno a propósito).
    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;  -- un error de verdad: se muestra tal cual
      end if;
  end;

  -- Permisos de save_deck: los mismos de siempre.
  r := r || ('Permisos: anon puede ejecutar save_deck|no|' ||
             case when has_function_privilege('anon', 'public.save_deck(uuid, text, jsonb)', 'execute') then 'sí' else 'no' end);
  r := r || ('Permisos: authenticated puede ejecutar save_deck|sí|' ||
             case when has_function_privilege('authenticated', 'public.save_deck(uuid, text, jsonb)', 'execute') then 'sí' else 'no' end);

  -- No quedó nada.
  r := r || ('Sin datos: mazos del jugador como antes|' || v_antes || '|' ||
             (select count(*) from public.decks where user_id = v_user));
  r := r || ('Sin datos: el límite quedó como estaba|' || v_limite_antes || '|' ||
             (select max_decks_per_user from public.game_settings where id));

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

select * from pg_temp.prueba_limite_mazos();
