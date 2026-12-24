-- ============================================================================
-- PERMISOS DE ESCRITURA DEL PERFIL (2.17.C).
--
-- El jugador solo escribe en profiles las columnas que la app usa. Deja de poder
-- escribir display_name y avatar_url, y anon deja de tener permiso de escritura
-- en la tabla. Vacía avatar_url (ninguna pantalla ni función la llena). No cambia
-- funciones, políticas ni columnas.
--
-- Rollback: supabase/rollback/permisos_perfil_rollback.sql
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase
-- (primero en el proyecto de pruebas), con «Run».
-- ============================================================================

begin;

update public.profiles set avatar_url = null where avatar_url is not null;

revoke update (display_name, avatar_url) on public.profiles from authenticated;
revoke update on public.profiles from anon;

do $verificar$
begin
  if has_column_privilege('authenticated', 'public.profiles', 'display_name', 'update')
     or has_column_privilege('authenticated', 'public.profiles', 'avatar_url', 'update')
     or has_any_column_privilege('anon', 'public.profiles', 'update') then
    raise exception 'Los permisos de escritura del perfil no quedaron como se esperaba. Se deshace todo.';
  end if;
  -- Lo que la app sí escribe.
  if not has_column_privilege('authenticated', 'public.profiles', 'trade_default', 'update')
     or not has_column_privilege('authenticated', 'public.profiles', 'has_seen_welcome', 'update') then
    raise exception 'Falta un permiso que la app usa. Se deshace todo.';
  end if;
end
$verificar$;

commit;

notify pgrst, 'reload schema';
