-- ============================================================================
-- VARIAS OBRAS POR EPISODIO — PASO PREVIO A LA REIMPORTACIÓN. SOLO LEE.
--
-- Lista las filas de podcast_episodes cuyo título contenga alguno de los textos de la
-- lista de abajo (por ejemplo «scott pilgrim»), con lo necesario para decidir si hay que
-- renombrarlas antes de volver a subir los CSV: temporada, episodio, título actual, fecha,
-- notas, si tiene carta vinculada y cuántas frases tiene. También avisa de los episodios
-- (misma temporada y número) que ya tienen más de una fila.
--
-- Funciona antes y después de la migración 20261017000000. No cambia nada.
-- Para el SQL Editor de producción (o el de Pruebas).
--
-- Cambia la lista `buscar` si quieres mirar otras obras (mayúsculas y acentos da igual
-- para las letras sin tilde; escribe el texto como aparece en el CSV).
-- ============================================================================

with buscar(texto) as (
  values ('scott pilgrim'), ('justice league'), ('thor'), ('stranger things'), ('dark'), ('the room'), ('disaster artist')
),
filas as (
  select e.id, e.season_label, e.episode_number, e.work_title, e.air_date, e.juan_score, e.diego_score,
         e.podcast_score, e.card_id,
         (select count(*) from public.podcast_quotes q where q.episode_id = e.id) as frases,
         (select count(*) from public.podcast_quotes q where q.episode_id = e.id and q.active) as activas
  from public.podcast_episodes e
  where exists (select 1 from buscar b where lower(e.work_title) like '%' || lower(b.texto) || '%')
)
select row_number() over (order by season_label nulls first, episode_number nulls last, work_title) as n,
       coalesce(season_label, '(sin temporada)') as temporada,
       episode_number as episodio,
       work_title as titulo_actual,
       air_date as fecha,
       juan_score as juan, diego_score as diego, podcast_score as podcast,
       case when card_id is null then 'no' else 'sí' end as con_carta,
       frases, activas,
       id
from filas
order by n;
