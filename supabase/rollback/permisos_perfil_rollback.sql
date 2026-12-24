-- ============================================================================
-- ROLLBACK de 20261125000000_profile_write_grants: devuelve los permisos de escritura anteriores. No recupera los
-- valores que la migración vació. Se puede correr dos veces. Con «Run».
-- ============================================================================

begin;

grant update (display_name, avatar_url) on public.profiles to authenticated;
grant update on public.profiles to anon;

commit;

notify pgrst, 'reload schema';
