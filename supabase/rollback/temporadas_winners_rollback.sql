-- ============================================================================
-- ROLLBACK de 20261028000000_seasons_winners_lockdown.sql: vuelve a darle a authenticated el SELECT de
-- season_winners (la política season_winners_select_announced limita a las temporadas anunciadas, como en la parte 1)
-- y borra get_season_winners. OJO: con esto el navegador vuelve a poder leer la columna `total` de los ganadores, y
-- la pantalla de temporada de la parte 2 (que llama a get_season_winners) deja de mostrar ganadores hasta que se
-- revierta también ese código.
--
-- Es seguro correrlo más de una vez. No se ejecuta automáticamente.
-- ============================================================================

begin;

grant select on table public.season_winners to authenticated;
drop function if exists public.get_season_winners(uuid);

commit;
