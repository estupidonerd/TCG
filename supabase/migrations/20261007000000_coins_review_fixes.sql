-- ============================================================================
-- ARREGLOS DE LA REVISIÓN DE 2.3 (monedas). Solo cambia el cuerpo de DOS
-- funciones existentes (CREATE OR REPLACE, misma firma, mismos permisos); no
-- crea ni borra tablas, columnas ni índices, y no toca ninguna otra función.
--
--   get_my_coin_history(p_limit, p_before)
--     Antes contaba TODOS los movimientos del jugador en cada llamada para saber
--     si había otra página (lento con miles de movimientos). Ahora pide
--     límite + 1 filas: si llega la fila de más, hay otra página; esa fila de más
--     no se devuelve. Misma respuesta de siempre ({items, next_before}).
--
--   admin_adjust_coins(p_user_id, p_amount, p_note)
--     Antes, con -2147483648 el cambio de signo se salía del rango de un entero y
--     fallaba con «integer out of range». Ahora cualquier monto fuera de
--     +-100.000.000 (el mismo tope de grant_coins y spend_coins) da monto_invalido
--     antes de tocar nada.
--
-- Rollback: supabase/rollback/revision_monedas_rollback.sql
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase
-- (primero en el proyecto de pruebas).
-- ============================================================================

begin;

create or replace function public.get_my_coin_history(p_limit integer default 30, p_before bigint default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_limit integer := least(greatest(coalesce(p_limit, 30), 1), 100);
  v_rows jsonb;
  v_total integer;
  v_last bigint;
begin
  if v_user_id is null then
    raise exception 'Tienes que iniciar sesión.';
  end if;

  -- Se piden v_limit + 1 filas; la de más solo sirve para saber si hay otra página.
  select
    coalesce(jsonb_agg(
      jsonb_build_object('id', page.id, 'amount', page.amount, 'reason', page.reason,
                         'label', page.label, 'created_at', page.created_at)
      order by page.id desc
    ) filter (where page.rn <= v_limit), '[]'::jsonb),
    count(*),
    min(page.id) filter (where page.rn <= v_limit)
  into v_rows, v_total, v_last
  from (
    select l.id, l.amount, l.reason, r.label, l.created_at,
           row_number() over (order by l.id desc) as rn
    from public.coin_ledger l
    join public.coin_reasons r on r.reason = l.reason
    where l.user_id = v_user_id
      and (p_before is null or l.id < p_before)
    order by l.id desc
    limit v_limit + 1
  ) page;

  return jsonb_build_object(
    'items', v_rows,
    -- Llegó la fila de más: hay otra página y se pide con este id.
    'next_before', case when v_total > v_limit then v_last end
  );
end;
$$;

create or replace function public.admin_adjust_coins(p_user_id uuid, p_amount integer, p_note text)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_note text := btrim(coalesce(p_note, ''));
begin
  -- Fuera de +-100.000.000 (o 0, o nulo): monto_invalido. Se revisa con bigint para
  -- que el valor más negativo de un entero no se salga de rango al cambiarle el signo.
  if p_amount is null or p_amount = 0 or abs(p_amount::bigint) > 100000000 then
    raise exception 'monto_invalido';
  end if;
  if char_length(v_note) = 0 then
    raise exception 'nota_obligatoria';
  end if;
  if char_length(v_note) > 300 then
    raise exception 'nota_muy_larga';
  end if;

  if p_amount > 0 then
    return public.grant_coins(p_user_id, p_amount, 'admin_adjust', 'admin', v_note, null);
  end if;
  return public.spend_coins(p_user_id, -p_amount, 'admin_adjust', 'admin', v_note, null);
end;
$$;

-- Los permisos no cambian (CREATE OR REPLACE los conserva); se repiten a propósito.
revoke execute on function public.get_my_coin_history(integer, bigint) from public, anon, authenticated;
grant execute on function public.get_my_coin_history(integer, bigint) to authenticated, service_role;
revoke execute on function public.admin_adjust_coins(uuid, integer, text) from public, anon, authenticated;
grant execute on function public.admin_adjust_coins(uuid, integer, text) to service_role;

-- ----------------------------------------------------------------------------
-- Verificación: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  h text := 'public.get_my_coin_history(integer, bigint)';
  a text := 'public.admin_adjust_coins(uuid, integer, text)';
  v_abierta text;
  f text;
begin
  if position('v_limit + 1' in pg_get_functiondef(h::regprocedure)) = 0
     or position('count(*) from public.coin_ledger' in lower(pg_get_functiondef(h::regprocedure))) > 0 then
    raise exception 'get_my_coin_history no quedó pidiendo límite + 1. Se deshace todo.';
  end if;
  if position('abs(p_amount::bigint)' in pg_get_functiondef(a::regprocedure)) = 0 then
    raise exception 'admin_adjust_coins no revisa el rango extremo. Se deshace todo.';
  end if;

  foreach f in array array[h, a] loop
    select p.oid::regprocedure::text into v_abierta
    from pg_proc p
    cross join lateral aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
    where p.oid = f::regprocedure and x.grantee = 0 and x.privilege_type = 'EXECUTE';
    if v_abierta is not null or has_function_privilege('anon', f, 'execute')
       or not has_function_privilege('service_role', f, 'execute') then
      raise exception 'La función % no quedó cerrada para PUBLIC y anon y abierta a service_role. Se deshace todo.', f;
    end if;
  end loop;
  if not has_function_privilege('authenticated', h, 'execute') or has_function_privilege('authenticated', a, 'execute') then
    raise exception 'Permisos de authenticated incorrectos (get_my_coin_history sí, admin_adjust_coins no). Se deshace todo.';
  end if;
  if not (select prosecdef from pg_proc where oid = h::regprocedure)
     or not (select prosecdef from pg_proc where oid = a::regprocedure) then
    raise exception 'Las dos funciones deben seguir siendo SECURITY DEFINER. Se deshace todo.';
  end if;
end
$verificar$;

-- Regla de CLAUDE.md: ninguna columna que apunte a usuarios sin ON DELETE
-- CASCADE ni SET NULL.
do $verificar_on_delete$
declare v_malas text;
begin
  select string_agg(c.conrelid::regclass::text || '.' || a.attname, ', ')
    into v_malas
  from pg_constraint c
  join pg_attribute a on a.attrelid = c.conrelid and a.attnum = any (c.conkey)
  where c.contype = 'f'
    and c.connamespace = 'public'::regnamespace
    and c.confrelid in ('auth.users'::regclass, 'public.profiles'::regclass)
    and c.confdeltype not in ('c', 'n');
  if v_malas is not null then
    raise exception 'Columnas que apuntan a usuarios sin ON DELETE CASCADE ni SET NULL: %. Decláralo en la migración (CASCADE si son datos del propio jugador, SET NULL si es historial compartido). Se deshace todo.', v_malas;
  end if;
end
$verificar_on_delete$;

commit;

notify pgrst, 'reload schema';
