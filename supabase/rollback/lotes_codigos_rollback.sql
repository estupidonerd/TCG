-- ============================================================================
-- ROLLBACK de 20261002000000_code_batch_functions.sql: quita las dos funciones.
-- No toca tablas ni datos. Si la app ya las usa, /admin/codes/stats fallará
-- hasta volver a aplicar la migración (o volver al commit anterior de la app).
-- Es seguro correrlo más de una vez.
-- ============================================================================

begin;

drop function if exists public.admin_code_batch_stats();
drop function if exists public.admin_delete_code_batch(text);

commit;

notify pgrst, 'reload schema';
