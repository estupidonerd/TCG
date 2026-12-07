-- ============================================================================
-- CARTAS EN CIRCULACIÓN (tarjeta del panel /admin, 1.6.B): la suma de
-- user_cards.quantity se calcula en la base. Antes la pantalla descargaba las
-- filas de user_cards para sumarlas, y Supabase devuelve como máximo 1000 filas
-- por consulta: con más de 1000 filas el total salía más bajo de lo real.
--
-- Nuevo: admin_cards_in_circulation(), solo lectura, EXECUTE solo para
-- service_role (la llama getAdminStats en app/admin/actions.ts después de
-- requireAdmin()). No crea ni cambia tablas ni columnas.
--
-- Rollback: supabase/rollback/cartas_en_circulacion_rollback.sql
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase
-- (primero en el proyecto de pruebas).
-- ============================================================================

begin;

create or replace function public.admin_cards_in_circulation()
returns bigint
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(sum(quantity), 0)::bigint from public.user_cards;
$$;

revoke execute on function public.admin_cards_in_circulation() from public, anon, authenticated;
grant execute on function public.admin_cards_in_circulation() to service_role;

comment on function public.admin_cards_in_circulation() is
  'Total de copias de cartas en colecciones (suma de user_cards.quantity). Solo lectura. Solo service_role (panel /admin).';

-- ----------------------------------------------------------------------------
-- Verificación: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  v_abierta text;
begin
  select p.oid::regprocedure::text into v_abierta
  from pg_proc p
  cross join lateral aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
  where p.oid = 'public.admin_cards_in_circulation()'::regprocedure
    and a.grantee = 0 and a.privilege_type = 'EXECUTE';
  if v_abierta is not null
     or has_function_privilege('anon', 'public.admin_cards_in_circulation()', 'execute')
     or has_function_privilege('authenticated', 'public.admin_cards_in_circulation()', 'execute')
     or not has_function_privilege('service_role', 'public.admin_cards_in_circulation()', 'execute') then
    raise exception 'admin_cards_in_circulation no quedó cerrada solo para service_role. Se deshace todo.';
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
