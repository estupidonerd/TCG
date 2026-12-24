-- ============================================================================
-- ROLLBACK de 20261124000000_welcome_tour: quita la tabla de avisos vistos y sus dos funciones. Quien ya había visto
-- el recorrido volvería a verlo si se instala otra vez. Se puede correr dos veces. Con «Run».
-- ============================================================================

begin;

drop function if exists public.has_seen_notice(text);
drop function if exists public.mark_notice_seen(text);
drop table if exists public.user_notices;

commit;

notify pgrst, 'reload schema';
