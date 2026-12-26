-- ============================================================================
-- ROLLBACK de 20261126000000_banner_content_line: quita las dos columnas nuevas
-- de challenge_banners (sus restricciones se van con ellas). Se pierde la línea
-- que se haya ajustado en cada banner; todo lo demás queda igual.
--
-- ANTES de correrlo hay que volver a desplegar la versión anterior del juego: la
-- versión nueva lee estas columnas y sin ellas los banners no se ven.
-- ============================================================================

begin;

alter table public.challenge_banners
  drop column if exists alt_content_line,
  drop column if exists content_line;

commit;
