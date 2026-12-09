-- ============================================================================
-- ROLLBACK de 20261008000000_podcast_data.sql: borra TODO lo nuevo de los datos
-- del podcast (las tres funciones y las dos tablas, con sus índices). No toca
-- nada que existiera antes.
--
-- OJO: al borrar las tablas se pierden los episodios y las frases cargados. Si ya
-- hay datos, descarga antes un respaldo.
--
-- Es seguro correrlo más de una vez. No se ejecuta automáticamente.
-- ============================================================================

begin;

drop function if exists public.admin_podcast_stats();
drop function if exists public.admin_import_podcast_quotes(jsonb, boolean);
drop function if exists public.admin_import_podcast_episodes(jsonb, boolean);

drop table if exists public.podcast_quotes;
drop table if exists public.podcast_episodes;

commit;
