-- ============================================================================
-- DATOS PARA EL RETO DIARIO — VERSIÓN PARA ANTES DE MIGRAR. SOLO LEE.
--
-- Igual que datos_para_el_reto.sql, pero sin usar nada del reto diario (sus funciones y
-- ajustes todavía no existen en una base a la que no se le han corrido las migraciones
-- 20261013000000 en adelante): la temporada con número se saca con la misma regla de
-- daily_season_number, las preguntas por ronda se suponen 3 (el valor de fábrica) y
-- «sí se puede» significa «hay candidatos», no que el generador real la haya armado
-- (puede saltarse un tipo si al armarla no le sale, así que léelo como una estimación).
--
-- Para el SQL Editor de producción (o de Pruebas). No cambia nada y no deja datos.
--
--   1. Datos cargados: episodios y frases, y con qué datos.
--   2. Los 14 tipos: cuántos candidatos tiene cada uno y, si no, qué le falta.
--   3. Resumen.
-- ============================================================================

with
e as (
  select *, (case when (regexp_match(coalesce(season_label, ''), '\d{1,4}'))[1]::integer >= 1 then (regexp_match(coalesce(season_label, ''), '\d{1,4}'))[1]::integer end) as season_n
  from public.podcast_episodes
),
q as (
  select pq.id, pq.speaker, pq.active, e.id as episode_id, e.season_n
  from public.podcast_quotes pq join e on e.id = pq.episode_id
),
cfg as (
  select 3 as preguntas
),
-- Cuántas preguntas de cada tipo se pueden armar (candidatos) y si el generador
-- devuelve de verdad una pregunta hoy.
tipos as (
  select t.k, t.ord,
    case t.k
      when 'true_false' then (select count(*) from e where juan_score is not null or diego_score is not null or genre is not null or season_n is not null)
      when 'who_said' then (select count(*) from q where active)
      when 'who_scored_more' then (select count(*) from e where juan_score is not null and diego_score is not null and abs(juan_score - diego_score) >= 1)
      when 'who_scored_less' then (select count(*) from e where juan_score is not null and diego_score is not null and abs(juan_score - diego_score) >= 1)
      when 'score_threshold' then (select count(*) from e where juan_score is not null or diego_score is not null)
      when 'season_of_work' then (select count(*) from e where season_n is not null)
      when 'season_of_quote' then (select count(*) from q where active and season_n is not null)
      when 'compare_scores' then (select count(*) from e a where exists (select 1 from e b where b.id <> a.id and (
          (a.juan_score is not null and b.juan_score is not null and abs(a.juan_score - b.juan_score) >= 1)
          or (a.diego_score is not null and b.diego_score is not null and abs(a.diego_score - b.diego_score) >= 1))))
      when 'which_first' then (select count(*) from e a where a.air_date is not null and exists (select 1 from e b where b.id <> a.id and b.air_date is not null and abs(a.air_date - b.air_date) >= 30))
      when 'quote_work' then case when (select count(*) from e) >= 2 then (select count(*) from q where active) else 0 end
      when 'date_threshold' then (select count(*) from e where air_date is not null or episode_number is not null)
      when 'genre_two' then case when (select count(distinct genre) from e where genre is not null) >= 2 then (select count(*) from e where genre is not null) else 0 end
      when 'hosts_agree' then (select count(*) from e where juan_score is not null and diego_score is not null)
      when 'host_vs_podcast' then (select count(*) from e where podcast_score is not null and ((juan_score is not null and juan_score <> podcast_score) or (diego_score is not null and diego_score <> podcast_score)))
    end as candidatos,
    case t.k
      when 'true_false' then 'Episodios con alguna nota, género o temporada con número.'
      when 'who_said' then 'Frases activas.'
      when 'who_scored_more' then 'Episodios con la nota de Juan y la de Diego, a 1 punto o más de diferencia.'
      when 'who_scored_less' then 'Episodios con la nota de Juan y la de Diego, a 1 punto o más de diferencia.'
      when 'score_threshold' then 'Episodios con la nota de Juan o la de Diego.'
      when 'season_of_work' then 'Episodios cuya temporada tiene un número («Temporada 2»).'
      when 'season_of_quote' then 'Frases activas de episodios cuya temporada tiene un número.'
      when 'compare_scores' then 'Dos episodios con la nota del mismo anfitrión a 1 punto o más de diferencia.'
      when 'which_first' then 'Dos episodios con fecha, a 30 días o más uno del otro.'
      when 'quote_work' then 'Frases activas y al menos 2 episodios.'
      when 'date_threshold' then 'Episodios con fecha o con número de episodio.'
      when 'genre_two' then 'Episodios con género y al menos 2 géneros distintos en total.'
      when 'hosts_agree' then 'Episodios con la nota de Juan y la de Diego (mejor si hay de acuerdo y en desacuerdo).'
      when 'host_vs_podcast' then 'Episodios con nota del podcast y una nota de anfitrión distinta de ella.'
    end as necesita
  from unnest(array['true_false', 'who_said', 'who_scored_more', 'who_scored_less', 'score_threshold', 'season_of_work',
    'season_of_quote', 'compare_scores', 'which_first', 'quote_work', 'date_threshold', 'genre_two', 'hosts_agree',
    'host_vs_podcast']) with ordinality as t(k, ord)
),
tipos_ok as (
  select k, ord, (candidatos > 0) as se_genera, candidatos, necesita from tipos
),
filas(orden, seccion, dato, valor, nota) as (
  -- 1. Datos cargados
  select 101, '1 Datos cargados', 'Episodios en total', count(*)::text, '' from e
  union all select 102, '1 Datos cargados', 'Episodios con la nota de Juan', count(*)::text, '' from e where juan_score is not null
  union all select 103, '1 Datos cargados', 'Episodios con la nota de Diego', count(*)::text, '' from e where diego_score is not null
  union all select 104, '1 Datos cargados', 'Episodios con la nota de AMBOS anfitriones', count(*)::text, 'Los tipos de notas necesitan esto.' from e where juan_score is not null and diego_score is not null
  union all select 105, '1 Datos cargados', '…y con 1 punto o más de diferencia', count(*)::text, 'Para «¿quién le dio más/menos nota?».' from e where juan_score is not null and diego_score is not null and abs(juan_score - diego_score) >= 1
  union all select 106, '1 Datos cargados', '…y de acuerdo (1 punto o menos de diferencia)', count(*)::text, 'Para «¿se pusieron de acuerdo?» (Sí).' from e where juan_score is not null and diego_score is not null and abs(juan_score - diego_score) <= 1
  union all select 107, '1 Datos cargados', '…y en desacuerdo (más de 1 punto)', count(*)::text, 'Para «¿se pusieron de acuerdo?» (No).' from e where juan_score is not null and diego_score is not null and abs(juan_score - diego_score) > 1
  union all select 108, '1 Datos cargados', 'Episodios con la nota del podcast', count(*)::text, '' from e where podcast_score is not null
  union all select 109, '1 Datos cargados', 'Episodios con género', count(*)::text, '' from e where genre is not null
  union all select 110, '1 Datos cargados', 'Géneros distintos', count(distinct genre)::text, 'Hacen falta 2 o más para genre_two y para las falsas de true_false.' from e where genre is not null
  union all select 111, '1 Datos cargados', 'Episodios con temporada con número', count(*)::text, '«Temporada 2» sirve; «Especial», no.' from e where season_n is not null
  union all select 112, '1 Datos cargados', 'Temporadas distintas (con número)', count(distinct season_n)::text, '' from e where season_n is not null
  union all select 113, '1 Datos cargados', 'Episodios con fecha', count(*)::text, '' from e where air_date is not null
  union all select 114, '1 Datos cargados', 'Episodios con número de episodio', count(*)::text, '' from e where episode_number is not null
  union all select 115, '1 Datos cargados', 'Episodios sin ningún dato útil (solo el título)', count(*)::text, 'Nunca entran a una pregunta.'
    from e where juan_score is null and diego_score is null and podcast_score is null and genre is null and season_n is null and air_date is null and episode_number is null
  union all select 116, '1 Datos cargados', 'Obras que aparecen en más de un episodio', count(*)::text, 'El texto de la pregunta añade temporada y episodio.'
    from (select lower(btrim(work_title)) from e group by 1 having count(*) > 1) d
  union all select 120, '1 Datos cargados', 'Frases en total', count(*)::text, '' from q
  union all select 121, '1 Datos cargados', 'Frases activas', count(*)::text, 'Solo las activas salen en el reto.' from q where active
  union all select 122, '1 Datos cargados', '…activas de Juan', count(*)::text, '' from q where active and speaker = 'juan'
  union all select 123, '1 Datos cargados', '…activas de Diego', count(*)::text, '' from q where active and speaker = 'diego'
  union all select 124, '1 Datos cargados', '…activas de episodios con temporada con número', count(*)::text, 'Para season_of_quote.' from q where active and season_n is not null
  union all select 125, '1 Datos cargados', 'Episodios con alguna frase activa', count(distinct episode_id)::text, '' from q where active
  -- 2. Los 14 tipos
  union all select 200 + ord, '2 Los 14 tipos', k,
      case when se_genera then 'sí se puede · ' || candidatos || ' candidatos'
           when candidatos = 0 then 'NO se puede · 0 candidatos'
           else 'REVISAR: hay ' || candidatos || ' candidatos pero no devolvió una pregunta' end,
      case when se_genera then '' else 'Necesita: ' || necesita end
    from tipos_ok
  -- 3. Resumen
  union all select 301, '3 Resumen', 'Tipos que se pueden generar hoy', count(*) filter (where se_genera) || ' de 14',
      coalesce('Faltan: ' || string_agg(k, ', ' order by ord) filter (where not se_genera), 'Todos.') from tipos_ok
  union all select 302, '3 Resumen', 'Preguntas por ronda (ajuste)', preguntas::text, '' from cfg
  union all select 303, '3 Resumen', 'Episodios con algún dato útil', count(*)::text,
      'Con ' || (select preguntas from cfg) || ' preguntas al día, da para unos ' || (count(*) / greatest((select preguntas from cfg), 1)) || ' días sin repetir ningún episodio (los tipos de dos obras gastan 2 episodios).'
    from e where not (juan_score is null and diego_score is null and podcast_score is null and genre is null and season_n is null and air_date is null and episode_number is null)
  union all select 304, '3 Resumen', '¿Variedad real para probar pantallas?',
      case when (select count(*) from tipos_ok where se_genera) >= 12 and (select count(*) from e) >= 20 then 'sí'
           when (select count(*) from tipos_ok where se_genera) >= 8 then 'a medias'
           else 'no, conviene importar más datos' end,
      'Sí: 12 o más de los 14 tipos y 20 episodios o más. A medias: de 8 a 11 tipos.'
)
select row_number() over (order by orden)::integer as n, seccion, dato, valor, nota
from filas
order by orden;
