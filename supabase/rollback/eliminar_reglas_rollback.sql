-- ============================================================================
-- ROLLBACK de 20261123000000_delete_pack_rule: quita la función de eliminar reglas. No devuelve las reglas que ya
-- se hayan eliminado. Se puede correr dos veces. Con «Run».
-- ============================================================================

begin;

drop function if exists public.admin_delete_pack_rule(uuid, uuid, boolean);

commit;

notify pgrst, 'reload schema';
