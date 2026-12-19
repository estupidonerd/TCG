-- ============================================================================
-- ROLLBACK de 20261103000000_secret_card_slug: borra la función is_secret_card_slug. Se puede correr más de una vez.
-- Ojo: sin ella, la ficha de una carta secreta que no tienes da 404 (el código nuevo la pide; con el código anterior no
-- pasa nada).
-- ============================================================================

begin;

drop function if exists public.is_secret_card_slug(text);

commit;
