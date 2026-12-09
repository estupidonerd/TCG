-- ============================================================================
-- ROLLBACK de 20261011000000_challenge_banner_colors.sql: quita las dos columnas de
-- color de challenge_banners (con sus restricciones). Deja la tabla como quedó con
-- 20261010000000_challenges_tab. Se pierden los colores elegidos.
--
-- Para borrar TODO lo de la sección de retos, usa
-- supabase/rollback/retos_pestana_rollback.sql (sirve igual con o sin este ajuste).
--
-- Es seguro correrlo más de una vez. No se ejecuta automáticamente.
-- ============================================================================

begin;

alter table public.challenge_banners
  drop column if exists subtitle_color,
  drop column if exists title_color;

commit;
