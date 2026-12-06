-- ============================================================================
-- ROLLBACK de 20260927000000_admin_list_users.sql: quita la función. No toca
-- tablas ni datos. Si ya se desplegó la pantalla nueva de /admin/usuarios,
-- esa pantalla dejaría de funcionar hasta volver a aplicar la migración
-- (o volver al commit anterior de la app, que usaba admin_list_players).
--
-- Es seguro correrlo más de una vez. No se ejecuta automáticamente.
-- ============================================================================

begin;

drop function if exists public.admin_list_users(text, integer, integer);

commit;

notify pgrst, 'reload schema';
