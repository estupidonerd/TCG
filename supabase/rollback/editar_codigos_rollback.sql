-- ============================================================================
-- ROLLBACK de 20261003000000_admin_update_codes.sql: quita la función de
-- edición de códigos. No toca tablas ni datos (los cambios que ya se hicieron
-- a códigos se quedan). Si la app ya la usa, editar códigos fallará hasta
-- volver a aplicar la migración (o volver al commit anterior de la app).
-- Es seguro correrlo más de una vez.
-- ============================================================================

begin;

drop function if exists public.admin_update_codes(uuid[], jsonb, boolean);

commit;

notify pgrst, 'reload schema';
