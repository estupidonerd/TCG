-- ============================================================================
-- ROLLBACK de 20261001000000_admin_cards_in_circulation.sql: quita la función.
-- No toca tablas ni datos. Si el panel /admin ya usa la función, su tarjeta
-- «Cartas en circulación» fallará hasta volver a aplicar la migración (o volver
-- al commit anterior de la app). Es seguro correrlo más de una vez.
-- ============================================================================

begin;

drop function if exists public.admin_cards_in_circulation();

commit;

notify pgrst, 'reload schema';
