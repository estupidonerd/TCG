-- ============================================================================
-- ROLLBACK de 20261012000000_challenge_banner_layout.sql: quita las dos columnas
-- content_below y alt_content_below de challenge_banners. Deja la tabla como quedó
-- con 20261011000000_challenge_banner_colors. Se pierde lo elegido.
--
-- Para borrar TODO lo de la sección de retos, usa
-- supabase/rollback/retos_pestana_rollback.sql (sirve igual con o sin este ajuste).
--
-- Es seguro correrlo más de una vez. No se ejecuta automáticamente.
-- ============================================================================

begin;

alter table public.challenge_banners
  drop column if exists alt_content_below,
  drop column if exists content_below;

commit;
