-- ============================================================================
-- CONTEOS DEL PODCAST — SOLO LEE. Para comprobar una importación.
--
-- Una fila de podcast_episodes es una OBRA comentada en un episodio; un episodio es una
-- pareja (temporada, número). Corre esto ANTES de importar y DESPUÉS, y compara:
--   - obras: las filas de la tabla. Después de importar = antes + «Episodios nuevos» que
--     mostró la vista previa del CSV de episodios (las actualizadas no suman).
--   - episodios con número: parejas (temporada, número) distintas.
--   - frases: después = antes + «Frases nuevas» de la vista previa del CSV de frases.
-- Funciona antes y después de la migración 20261017000000. No cambia nada.
-- ============================================================================

with e as (
  select *, lower(regexp_replace(btrim(coalesce(season_label, '')), '\s+', ' ', 'g')) as temporada
  from public.podcast_episodes
),
parejas as (
  select temporada, episode_number, count(*) as obras
  from e where episode_number is not null group by temporada, episode_number
)
select row_number() over (order by orden)::integer as n, dato, valor
from (values
  (1, 'Obras (filas de podcast_episodes)', (select count(*)::text from e)),
  (2, '…con número de episodio', (select count(*)::text from e where episode_number is not null)),
  (3, '…sin número de episodio', (select count(*)::text from e where episode_number is null)),
  (4, 'Episodios con número (temporada + número distintos)', (select count(*)::text from parejas)),
  (5, 'Episodios con más de una obra', (select count(*)::text from parejas where obras > 1)),
  (6, '…y cuántas obras suman esos episodios', (select coalesce(sum(obras), 0)::text from parejas where obras > 1)),
  (7, 'Temporadas distintas', (select count(distinct temporada)::text from e where temporada <> '')),
  (8, 'Obras con la nota de Juan y la de Diego', (select count(*)::text from e where juan_score is not null and diego_score is not null)),
  (9, 'Obras con fecha', (select count(*)::text from e where air_date is not null)),
  (10, 'Obras con carta vinculada', (select count(*)::text from e where card_id is not null)),
  (11, 'Frases en total', (select count(*)::text from public.podcast_quotes)),
  (12, 'Frases activas', (select count(*)::text from public.podcast_quotes where active)),
  (13, 'Obras sin ninguna frase', (select count(*)::text from e where not exists (select 1 from public.podcast_quotes q where q.episode_id = e.id)))
) t(orden, dato, valor)
order by n;
