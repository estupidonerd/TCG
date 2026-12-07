-- ============================================================================
-- LOTES DE CÓDIGOS SIN EL LÍMITE DE 1000 FILAS -- /admin/codes/stats descargaba
-- las filas de `codes` para contar y para borrar un lote, y Supabase devuelve
-- como máximo 1000 filas por consulta: un lote de más de 1000 códigos salía con
-- estadísticas incompletas y "Borrar lote" solo procesaba los primeros 1000.
--
-- Nuevo (no crea ni cambia tablas ni columnas):
--   admin_code_batch_stats()              estadísticas por lote, calculadas en
--                                         la base. Solo lectura. Devuelve jsonb
--                                         (una lista), así no le aplica el
--                                         límite de filas.
--   admin_delete_code_batch(p_batch_label) borra los códigos del lote que nunca
--                                         se usaron e inhabilita los ya
--                                         canjeados (mismas reglas que antes),
--                                         en una sola operación. Devuelve
--                                         cuántos borró y cuántos inhabilitó.
-- Las dos: SECURITY DEFINER, search_path fijo, EXECUTE solo para service_role
-- (las llaman acciones del admin después de requireAdmin()).
--
-- Los lotes no tienen un id propio: se identifican por codes.batch_label.
--
-- Rollback: supabase/rollback/lotes_codigos_rollback.sql
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase
-- (primero en el proyecto de pruebas).
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- Estadísticas por lote. Mismo cálculo que hacía la pantalla: agrupa por
-- etiqueta ("(sin etiqueta)" si no tiene), toma tipo de sobre, vencimiento y
-- fecha del código más reciente del lote, y ordena del lote más nuevo al más
-- viejo.
-- ----------------------------------------------------------------------------
create or replace function public.admin_code_batch_stats()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  with lotes as (
    select
      coalesce(c.batch_label, '(sin etiqueta)') as batch_label,
      (array_agg(c.pack_type_id order by c.created_at desc, c.id desc))[1] as pack_type_id,
      count(*) as total_codes,
      sum(c.max_uses) as total_max_uses,
      sum(c.uses_count) as total_uses_count,
      count(*) filter (where c.uses_count >= c.max_uses) as fully_redeemed_codes,
      count(*) filter (where c.is_active) as active_codes,
      (array_agg(c.expires_at order by c.created_at desc, c.id desc))[1] as expires_at,
      max(c.created_at) as created_at
    from public.codes c
    group by coalesce(c.batch_label, '(sin etiqueta)')
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'batch_label', l.batch_label,
           'pack_type_id', l.pack_type_id,
           'pack_type_name', coalesce(pt.name, '—'),
           'total_codes', l.total_codes,
           'total_max_uses', l.total_max_uses,
           'total_uses_count', l.total_uses_count,
           'fully_redeemed_codes', l.fully_redeemed_codes,
           'active_codes', l.active_codes,
           'expires_at', l.expires_at,
           'created_at', l.created_at
         ) order by l.created_at desc), '[]'::jsonb)
  from lotes l
  left join public.pack_types pt on pt.id = l.pack_type_id;
$$;

revoke execute on function public.admin_code_batch_stats() from public, anon, authenticated;
grant execute on function public.admin_code_batch_stats() to service_role;

-- ----------------------------------------------------------------------------
-- Borrar un lote: los códigos nunca usados se borran; los ya canjeados no se
-- pueden borrar (redemptions.code_id los referencia, a propósito sin cascada),
-- así que se inhabilitan. Todo en una sola transacción. Si un código se canjea
-- justo mientras tanto, la condición uses_count = 0 se vuelve a evaluar al
-- bloquear la fila, así que no se borra un código ya canjeado.
-- ----------------------------------------------------------------------------
create or replace function public.admin_delete_code_batch(p_batch_label text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_deleted integer;
  v_disabled integer;
begin
  if p_batch_label is null or btrim(p_batch_label) = '' then
    raise exception 'Falta la etiqueta del lote.';
  end if;

  delete from public.codes
  where batch_label = p_batch_label and uses_count = 0;
  get diagnostics v_deleted = row_count;

  update public.codes
  set is_active = false
  where batch_label = p_batch_label and uses_count > 0;
  get diagnostics v_disabled = row_count;

  return jsonb_build_object('deleted_count', v_deleted, 'disabled_count', v_disabled);
end;
$$;

revoke execute on function public.admin_delete_code_batch(text) from public, anon, authenticated;
grant execute on function public.admin_delete_code_batch(text) to service_role;

-- ----------------------------------------------------------------------------
-- Verificación: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  f text;
  v_abierta text;
begin
  foreach f in array array['public.admin_code_batch_stats()', 'public.admin_delete_code_batch(text)'] loop
    select p.oid::regprocedure::text into v_abierta
    from pg_proc p
    cross join lateral aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
    where p.oid = f::regprocedure and a.grantee = 0 and a.privilege_type = 'EXECUTE';
    if v_abierta is not null
       or has_function_privilege('anon', f, 'execute')
       or has_function_privilege('authenticated', f, 'execute')
       or not has_function_privilege('service_role', f, 'execute') then
      raise exception '% no quedó cerrada solo para service_role. Se deshace todo.', f;
    end if;
  end loop;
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
