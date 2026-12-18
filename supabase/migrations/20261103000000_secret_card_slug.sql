-- ============================================================================
-- FICHA «CENSURADA» de una carta secreta que el jugador no tiene.
--
-- Con el cierre de lectura de cards (20261101000000_card_read_lockdown), una carta secreta o variante que no tienes ya
-- no se puede leer: la ficha /coleccion/<slug> daría 404. Antes salía la ficha gris «carta secreta» (la misma para todas,
-- sin ningún dato de la carta). Esta función devuelve SOLO un sí o un no, para que la pantalla siga mostrándola:
--
--   is_secret_card_slug(p_slug)   true si ese slug es el de una carta ACTIVA y secreta según is_card_secret (variante o
--                                 marcada is_secret). Sin sesión, false. No devuelve ningún dato de la carta.
--
-- Una carta inactiva o que no existe da false (404, como antes). Lo único que revela es lo que ya revelaba la ficha
-- censurada: que existe una carta secreta con ese slug.
--
-- Función nueva: REVOKE ... FROM PUBLIC y anon, GRANT solo a authenticated. Solo funciones: sin tablas ni columnas.
-- Rollback: supabase/rollback/card_slug_secreta_rollback.sql
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase (primero en Pruebas).
-- ============================================================================

begin;

create or replace function public.is_secret_card_slug(p_slug text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select (select auth.uid()) is not null
     and exists (
       select 1 from public.cards c
       where c.slug = p_slug and c.is_active and public.is_card_secret(c.id)
     );
$$;

revoke execute on function public.is_secret_card_slug(text) from public, anon;
grant execute on function public.is_secret_card_slug(text) to authenticated;

comment on function public.is_secret_card_slug(text) is
  'true si el slug es el de una carta activa y secreta (is_card_secret). Solo un booleano: sirve para mostrar la ficha censurada de una carta que el jugador no puede leer.';

-- ----------------------------------------------------------------------------
-- Autoverificación: si algo falla, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
begin
  if not has_function_privilege('authenticated', 'public.is_secret_card_slug(text)', 'execute') then
    raise exception 'is_secret_card_slug debe poder ejecutarla authenticated. Se deshace todo.';
  end if;
  if has_function_privilege('anon', 'public.is_secret_card_slug(text)', 'execute') then
    raise exception 'is_secret_card_slug no debe poder ejecutarla anon. Se deshace todo.';
  end if;
  if exists (
    select 1 from pg_proc p cross join lateral aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
    where p.oid = 'public.is_secret_card_slug(text)'::regprocedure and a.grantee = 0 and a.privilege_type = 'EXECUTE'
  ) then
    raise exception 'PUBLIC no debe tener EXECUTE en is_secret_card_slug. Se deshace todo.';
  end if;
  if not (select prosecdef and provolatile = 's' from pg_proc where oid = 'public.is_secret_card_slug(text)'::regprocedure) then
    raise exception 'is_secret_card_slug debe ser SECURITY DEFINER y STABLE. Se deshace todo.';
  end if;
end
$verificar$;

commit;
