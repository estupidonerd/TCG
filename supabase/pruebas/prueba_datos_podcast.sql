-- ============================================================================
-- PRUEBA: datos del podcast (migraciones 20261008000000_podcast_data y
-- 20261009000000_podcast_season_key). Para el SQL Editor de PRUEBAS.
-- NO DEJA DATOS: todo corre dentro de un bloque que siempre se deshace
-- (rollback interno provocado a propósito). Al final muestra una tabla con cada
-- comprobación.
--
-- Los nombres de obra y de carta llevan un sufijo al azar, así que no choca con
-- datos que ya existan.
--
--   1. Importar episodios: el simulacro no escribe; al aplicar, se cuentan nuevos,
--      actualizados y sin cambios; una celda vacía conserva el dato; se identifica
--      por número o por obra + fecha; errores con su número de fila; repetidas en
--      el mismo archivo; obra ambigua.
--   2. Vínculo con una carta: solo con UNA coincidencia exacta.
--   3. Importar frases: obra que no existe, hablante inválido, 280 y 281
--      caracteres, repetidas (aunque cambien las mayúsculas o quien las dice),
--      salto de línea dentro de la frase.
--   4. admin_podcast_stats().
--   4b. Temporada + episodio: el mismo número en dos temporadas, identificar por
--      temporada + número, y frases con temporada y/o episodio (única, ambigua,
--      sin coincidencia).
--   5. Restricciones de las tablas y borrados (carta -> SET NULL, episodio ->
--      frases en CASCADE).
--   6. Permisos: ni anon ni authenticated tocan nada; service_role sí.
-- ============================================================================

create or replace function pg_temp.prueba_datos_podcast()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $$
declare
  v_s text := substr(md5(random()::text), 1, 6);
  v_set uuid;
  v_ra jsonb;
  v_rq jsonb;
  v_s0 jsonb;
  v_s1 jsonb;
  v_msg text;
  v_before integer;
  v_q0 integer;
  v_ep1 uuid;
  v_dry boolean;
  f text;
  rol text;
  r text[] := '{}';
begin
  select id into v_set from public.card_sets limit 1;
  if v_set is null then
    raise exception 'Hace falta al menos una expansión en Pruebas.';
  end if;

  begin
    -- Cartas de prueba: una con nombre único y dos con el mismo nombre.
    insert into public.cards (set_id, slug, name, rarity, power, sort_order)
    values (v_set, 'pp-' || v_s || '-uno', 'PP ' || v_s || ' Carta', 'comun', 1, 99000),
           (v_set, 'pp-' || v_s || '-dos-a', 'PP ' || v_s || ' Doble', 'comun', 1, 99001),
           (v_set, 'pp-' || v_s || '-dos-b', 'pp ' || v_s || ' doble', 'comun', 1, 99002);

    v_s0 := public.admin_podcast_stats();
    select count(*) into v_q0 from public.podcast_quotes;
    select count(*) into v_before from public.podcast_episodes;

    -- 1. Simulacro: cuenta y no escribe.
    v_ra := public.admin_import_podcast_episodes(jsonb_build_array(
      jsonb_build_object('row', 2, 'episode_number', 987001, 'work_title', '  PP ' || v_s || '  Carta ', 'juan_score', '8.5', 'diego_score', '7', 'genre', 'Acción'),
      jsonb_build_object('row', 3, 'work_title', 'PP ' || v_s || ' Otra', 'air_date', '2024-05-01'),
      jsonb_build_object('row', 4, 'work_title', 'PP ' || v_s || ' Doble')
    ));
    r := r || ('Simulacro: nuevas, actualizadas, vinculadas, errores|3, 0, 1, 0|' || (v_ra ->> 'new') || ', ' || (v_ra ->> 'updated') || ', ' || (v_ra ->> 'linked_cards') || ', ' || jsonb_array_length(v_ra -> 'errors'));
    r := r || ('Simulacro: no escribió nada|0|' || ((select count(*) from public.podcast_episodes) - v_before));

    -- Aplicar.
    v_ra := public.admin_import_podcast_episodes(jsonb_build_array(
      jsonb_build_object('row', 2, 'episode_number', 987001, 'work_title', '  PP ' || v_s || '  Carta ', 'juan_score', '8.5', 'diego_score', '7', 'genre', 'Acción'),
      jsonb_build_object('row', 3, 'work_title', 'PP ' || v_s || ' Otra', 'air_date', '2024-05-01'),
      jsonb_build_object('row', 4, 'work_title', 'PP ' || v_s || ' Doble')
    ), false);
    r := r || ('Aplicar: guardó 3 episodios nuevos|3|' || (v_ra ->> 'new'));
    select id into v_ep1 from public.podcast_episodes where episode_number = 987001;
    r := r || ('El título se guarda sin espacios de más|PP ' || v_s || ' Carta|' || (select work_title from public.podcast_episodes where id = v_ep1));
    r := r || ('Se vinculó a la carta que coincide (una sola)|sí|' || case when (select card_id from public.podcast_episodes where id = v_ep1) = (select id from public.cards where slug = 'pp-' || v_s || '-uno') then 'sí' else 'no' end);
    r := r || ('Dos cartas con el mismo nombre: no se vincula|sí|' || case when (select card_id from public.podcast_episodes where work_title = 'PP ' || v_s || ' Doble') is null then 'sí' else 'no' end);
    r := r || ('Sin carta con ese nombre: no se vincula|sí|' || case when (select card_id from public.podcast_episodes where work_title = 'PP ' || v_s || ' Otra') is null then 'sí' else 'no' end);
    r := r || ('Notas con un decimal|8.5 y 7.0|' || (select juan_score::text || ' y ' || diego_score::text from public.podcast_episodes where id = v_ep1));

    -- Actualizar: por número y por obra + fecha; la celda vacía conserva.
    v_ra := public.admin_import_podcast_episodes(jsonb_build_array(
      jsonb_build_object('row', 2, 'episode_number', 987001, 'work_title', 'PP ' || v_s || ' Carta', 'podcast_score', '6,5'),
      jsonb_build_object('row', 3, 'work_title', 'pp ' || v_s || '  OTRA', 'air_date', '2024-05-01', 'genre', 'Drama'),
      jsonb_build_object('row', 4, 'work_title', 'pp ' || v_s || ' doble')
    ), true);
    -- (la coma decimal la resuelve la pantalla antes de llegar aquí; con coma la fila da error)
    r := r || ('Una nota con coma llega mal formada: fila con error|2|' || coalesce((v_ra -> 'errors' -> 0 ->> 'row'), 'ninguna'));
    v_ra := public.admin_import_podcast_episodes(jsonb_build_array(
      jsonb_build_object('row', 2, 'episode_number', 987001, 'work_title', 'PP ' || v_s || ' Carta', 'podcast_score', '6.5'),
      jsonb_build_object('row', 3, 'work_title', 'pp ' || v_s || '  OTRA', 'air_date', '2024-05-01', 'genre', 'Drama'),
      jsonb_build_object('row', 4, 'work_title', 'pp ' || v_s || ' doble')
    ), false);
    r := r || ('Actualizadas, sin cambios, nuevas|2, 1, 0|' || (v_ra ->> 'updated') || ', ' || (v_ra ->> 'unchanged') || ', ' || (v_ra ->> 'new'));
    r := r || ('Celda vacía conserva (nota de Juan y género)|8.5 y Acción|' || (select juan_score::text || ' y ' || genre from public.podcast_episodes where id = v_ep1));
    r := r || ('La nota nueva sí se guardó|6.5|' || (select podcast_score::text from public.podcast_episodes where id = v_ep1));
    r := r || ('Por obra + fecha: actualizó el género|Drama|' || (select genre from public.podcast_episodes where work_title = 'PP ' || v_s || ' Otra'));
    r := r || ('Una obra identificada por obra no cambia su mayúscula|PP ' || v_s || ' Doble|' || (select work_title from public.podcast_episodes where lower(work_title) = lower('PP ' || v_s || ' Doble')));
    r := r || ('Sigue habiendo 3 episodios de prueba|3|' || (select count(*) from public.podcast_episodes where work_title like 'PP ' || v_s || '%'));

    -- Errores con número de fila.
    v_ra := public.admin_import_podcast_episodes(jsonb_build_array(
      jsonb_build_object('row', 5, 'work_title', ''),
      jsonb_build_object('row', 6, 'work_title', 'X', 'juan_score', '10.5'),
      jsonb_build_object('row', 7, 'work_title', 'X', 'diego_score', '7.55'),
      jsonb_build_object('row', 8, 'work_title', 'X', 'air_date', 'no-es-fecha'),
      jsonb_build_object('row', 9, 'work_title', 'X', 'episode_number', '0'),
      jsonb_build_object('row', 10, 'work_title', 'PP ' || v_s || ' Buena')
    ));
    r := r || ('Errores: números de fila|5,6,7,8,9|' || (select string_agg(e ->> 'row', ',' order by (e ->> 'row')::integer) from jsonb_array_elements(v_ra -> 'errors') e));
    r := r || ('Errores: la fila buena sí cuenta como nueva|1|' || (v_ra ->> 'new'));
    r := r || ('Error de obra vacía|La obra está vacía.|' || (v_ra -> 'errors' -> 0 ->> 'message'));

    -- Repetidas dentro del mismo archivo: igual en simulacro y al aplicar.
    foreach v_dry in array array[true, false] loop
      v_ra := public.admin_import_podcast_episodes(jsonb_build_array(
        jsonb_build_object('row', 2, 'episode_number', 987050, 'work_title', 'PP ' || v_s || ' RepA'),
        jsonb_build_object('row', 3, 'episode_number', 987050, 'work_title', 'pp ' || v_s || '  repa'),
        jsonb_build_object('row', 4, 'work_title', 'PP ' || v_s || ' RepC', 'air_date', '2020-01-01'),
        jsonb_build_object('row', 5, 'work_title', 'pp ' || v_s || '  repc', 'air_date', '2020-01-01')
      ), v_dry);
      r := r || ('Repetidas en el archivo (' || case when v_dry then 'simulacro' else 'al aplicar' end || '): nuevas y filas con error|2 y 3,5|' || (v_ra ->> 'new') || ' y ' || (select string_agg(e ->> 'row', ',' order by (e ->> 'row')::integer) from jsonb_array_elements(v_ra -> 'errors') e));
    end loop;

    -- Obra en dos fechas: sin fecha es ambigua; con fecha se identifica.
    perform public.admin_import_podcast_episodes(jsonb_build_array(
      jsonb_build_object('row', 2, 'work_title', 'PP ' || v_s || ' Dos', 'air_date', '2021-01-01'),
      jsonb_build_object('row', 3, 'work_title', 'PP ' || v_s || ' Dos', 'air_date', '2022-01-01')
    ), false);
    v_ra := public.admin_import_podcast_episodes(jsonb_build_array(jsonb_build_object('row', 2, 'work_title', 'pp ' || v_s || ' dos')));
    r := r || ('Obra en dos episodios y fila sin fecha: error|1|' || jsonb_array_length(v_ra -> 'errors'));
    v_ra := public.admin_import_podcast_episodes(jsonb_build_array(jsonb_build_object('row', 2, 'work_title', 'pp ' || v_s || ' dos', 'air_date', '2022-01-01', 'genre', 'G')));
    r := r || ('Con fecha se identifica: actualiza, sin error|1, 0|' || (v_ra ->> 'updated') || ', ' || jsonb_array_length(v_ra -> 'errors'));

    -- 3. Frases.
    v_rq := public.admin_import_podcast_quotes(jsonb_build_array(
      jsonb_build_object('row', 2, 'work_title', 'PP ' || v_s || ' Carta', 'speaker', 'juan', 'quote_text', 'Hola'),
      jsonb_build_object('row', 3, 'work_title', 'PP ' || v_s || ' Carta', 'speaker', 'DIEGO ', 'quote_text', 'Frase, con coma'),
      jsonb_build_object('row', 4, 'work_title', 'PP ' || v_s || ' no existe', 'speaker', 'juan', 'quote_text', 'x'),
      jsonb_build_object('row', 5, 'work_title', 'PP ' || v_s || ' Carta', 'speaker', 'otro', 'quote_text', 'x'),
      jsonb_build_object('row', 6, 'work_title', 'PP ' || v_s || ' Carta', 'speaker', 'juan', 'quote_text', repeat('x', 281)),
      jsonb_build_object('row', 7, 'work_title', 'PP ' || v_s || ' Carta', 'speaker', 'juan', 'quote_text', '  hola '),
      jsonb_build_object('row', 8, 'work_title', 'PP ' || v_s || ' Dos', 'speaker', 'juan', 'quote_text', 'x'),
      jsonb_build_object('row', 9, 'work_title', 'PP ' || v_s || ' Carta', 'speaker', 'juan', 'quote_text', '')
    ));
    r := r || ('Frases (simulacro): nuevas, repetidas|2, 1|' || (v_rq ->> 'new') || ', ' || (v_rq ->> 'duplicates'));
    r := r || ('Frases: filas con error (obra que no existe, hablante, 281, obra en 2 episodios, vacía)|4,5,6,8,9|' || (select string_agg(e ->> 'row', ',' order by (e ->> 'row')::integer) from jsonb_array_elements(v_rq -> 'errors') e));
    r := r || ('Frases (simulacro): no escribió nada|0|' || ((select count(*) from public.podcast_quotes) - v_q0));
    v_rq := public.admin_import_podcast_quotes(jsonb_build_array(
      jsonb_build_object('row', 2, 'work_title', 'PP ' || v_s || ' Carta', 'speaker', 'juan', 'quote_text', 'Hola'),
      jsonb_build_object('row', 3, 'work_title', 'PP ' || v_s || ' Carta', 'speaker', 'DIEGO ', 'quote_text', 'Frase, con coma'),
      jsonb_build_object('row', 7, 'work_title', 'PP ' || v_s || ' Carta', 'speaker', 'juan', 'quote_text', '  hola '),
      jsonb_build_object('row', 8, 'work_title', 'PP ' || v_s || ' Carta', 'speaker', 'juan', 'quote_text', E'uno\ndos'),
      jsonb_build_object('row', 9, 'work_title', 'PP ' || v_s || ' Carta', 'speaker', 'diego', 'quote_text', repeat('y', 280))
    ), false);
    r := r || ('Frases (aplicar): nuevas, repetidas|4, 1|' || (v_rq ->> 'new') || ', ' || (v_rq ->> 'duplicates'));
    r := r || ('Quien lo dijo se guarda en minúscula y la frase sin espacios de más|diego|' || (select speaker from public.podcast_quotes where quote_text = 'Frase, con coma'));
    r := r || ('Frase con salto de línea se guarda entera|uno + dos|' || (select replace(quote_text, E'\n', ' + ') from public.podcast_quotes where quote_text like 'uno%'));
    v_rq := public.admin_import_podcast_quotes(jsonb_build_array(
      jsonb_build_object('row', 2, 'work_title', 'PP ' || v_s || ' Carta', 'speaker', 'juan', 'quote_text', 'HOLA'),
      jsonb_build_object('row', 3, 'work_title', 'PP ' || v_s || ' Carta', 'speaker', 'diego', 'quote_text', 'hola')
    ));
    r := r || ('Repetida con otra mayúscula o dicha por el otro: se omite|0 nuevas, 2 repetidas|' || (v_rq ->> 'new') || ' nuevas, ' || (v_rq ->> 'duplicates') || ' repetidas');

    -- 3b. Temporada + episodio (migración 20261009000000_podcast_season_key).
    v_ra := public.admin_import_podcast_episodes(jsonb_build_array(
      jsonb_build_object('row', 2, 'episode_number', 987030, 'season_label', 'Temporada 1', 'work_title', 'PP ' || v_s || ' Serie'),
      jsonb_build_object('row', 3, 'episode_number', 987030, 'season_label', ' temporada  2 ', 'work_title', 'PP ' || v_s || ' Serie')
    ), false);
    r := r || ('Mismo número de episodio en dos temporadas: se permite (nuevos, errores)|2, 0|' || (v_ra ->> 'new') || ', ' || jsonb_array_length(v_ra -> 'errors'));
    r := r || ('La temporada se guarda sin espacios de más|Temporada 1 y temporada 2|' || (select string_agg(season_label, ' y ' order by season_label) from public.podcast_episodes where work_title = 'PP ' || v_s || ' Serie'));
    foreach v_dry in array array[true, false] loop
      v_ra := public.admin_import_podcast_episodes(jsonb_build_array(
        jsonb_build_object('row', 2, 'episode_number', 987031, 'season_label', 'T9', 'work_title', 'PP ' || v_s || ' RepT1'),
        jsonb_build_object('row', 3, 'episode_number', 987031, 'season_label', 't9', 'work_title', 'pp ' || v_s || ' rept1'),
        jsonb_build_object('row', 4, 'episode_number', 987031, 'season_label', 'T8', 'work_title', 'PP ' || v_s || ' RepT3')
      ), v_dry);
      r := r || ('Mismo número y misma temporada en el archivo (' || case when v_dry then 'simulacro' else 'al aplicar' end || '): nuevos y fila con error|2 y 3|' || (v_ra ->> 'new') || ' y ' || (select string_agg(e ->> 'row', ',') from jsonb_array_elements(v_ra -> 'errors') e));
    end loop;
    v_ra := public.admin_import_podcast_episodes(jsonb_build_array(
      jsonb_build_object('row', 2, 'episode_number', 987030, 'season_label', 'TEMPORADA 2', 'work_title', 'PP ' || v_s || ' Serie', 'genre', 'Z')
    ), false);
    r := r || ('Se identifica por temporada + número (sin importar mayúsculas): nuevos, actualizados|0, 1|' || (v_ra ->> 'new') || ', ' || (v_ra ->> 'updated'));
    r := r || ('…solo cambió esa, y su temporada no se reescribió|temporada 2|' || (select season_label from public.podcast_episodes where work_title = 'PP ' || v_s || ' Serie' and genre = 'Z'));
    v_ra := public.admin_import_podcast_episodes(jsonb_build_array(
      jsonb_build_object('row', 2, 'episode_number', 987030, 'work_title', 'PP ' || v_s || ' Serie')
    ), false);
    r := r || ('Mismo número sin temporada es otro episodio: nuevos, actualizados|1, 0|' || (v_ra ->> 'new') || ', ' || (v_ra ->> 'updated'));
    foreach f in array array[
      'insert into public.podcast_episodes (episode_number, season_label, work_title) values (987030, '' TEMPORADA 1'', '' pp ' || v_s || '  SERIE'')',
      'insert into public.podcast_episodes (episode_number, work_title) values (987030, ''PP ' || v_s || ' Serie'')'
    ] loop
      begin
        execute f;
        v_msg := 'no falló';
      exception when unique_violation then
        v_msg := 'falla';
      end;
      r := r || ('Restricción: ' || case when f like '%TEMPORADA 1%' then '(Temporada 1, 987030, misma obra) repetido' else '(sin temporada, 987030, misma obra) repetido' end || '|falla|' || v_msg);
    end loop;
    insert into public.podcast_episodes (episode_number, season_label, work_title) values (987030, 'Temporada 3', 'PP ' || v_s || ' x');
    r := r || ('(Temporada 3, 987030) sí se puede (otra temporada)|sí|' || case when exists (select 1 from public.podcast_episodes where work_title = 'PP ' || v_s || ' x') then 'sí' else 'no' end);
    delete from public.podcast_episodes where work_title = 'PP ' || v_s || ' x';

    v_rq := public.admin_import_podcast_quotes(jsonb_build_array(
      jsonb_build_object('row', 2, 'work_title', 'PP ' || v_s || ' Serie', 'speaker', 'juan', 'quote_text', 'q2'),
      jsonb_build_object('row', 3, 'work_title', 'pp ' || v_s || ' serie', 'speaker', 'juan', 'quote_text', 'q3', 'season_label', 'temporada 2', 'episode_number', 987030),
      jsonb_build_object('row', 4, 'work_title', 'PP ' || v_s || ' Serie', 'speaker', 'juan', 'quote_text', 'q4', 'season_label', 'Temporada 1'),
      jsonb_build_object('row', 5, 'work_title', 'PP ' || v_s || ' Serie', 'speaker', 'juan', 'quote_text', 'q5', 'episode_number', 987030),
      jsonb_build_object('row', 6, 'work_title', 'PP ' || v_s || ' Serie', 'speaker', 'juan', 'quote_text', 'q6', 'season_label', 'Temporada 3'),
      jsonb_build_object('row', 7, 'work_title', 'PP ' || v_s || ' Serie', 'speaker', 'juan', 'quote_text', 'q7', 'episode_number', 987099)
    ));
    r := r || ('Frases con temporada y/o episodio: nuevas|2|' || (v_rq ->> 'new'));
    r := r || ('Frases: filas con error (sin datos, solo episodio, temporada que no existe, episodio que no existe)|2,5,6,7|' || (select string_agg(e ->> 'row', ',' order by (e ->> 'row')::integer) from jsonb_array_elements(v_rq -> 'errors') e));
    r := r || ('Mensaje de obra ambigua sin temporada ni episodio|Obra ambigua: está en 3 episodios; agrega temporada y episodio.|' || (v_rq -> 'errors' -> 0 ->> 'message'));
    r := r || ('Mensaje de obra ambigua con solo el episodio|Obra ambigua: con esa temporada o ese episodio sigue habiendo 3 episodios; agrega los dos.|' || (v_rq -> 'errors' -> 1 ->> 'message'));
    r := r || ('Mensaje sin coincidencia|Sin coincidencia: no hay un episodio cargado con esa obra y esa temporada o ese episodio.|' || (v_rq -> 'errors' -> 2 ->> 'message'));
    v_rq := public.admin_import_podcast_quotes(jsonb_build_array(
      jsonb_build_object('row', 3, 'work_title', 'pp ' || v_s || ' serie', 'speaker', 'juan', 'quote_text', 'q3', 'season_label', 'temporada 2', 'episode_number', 987030),
      jsonb_build_object('row', 4, 'work_title', 'PP ' || v_s || ' Serie', 'speaker', 'juan', 'quote_text', 'q4', 'season_label', 'Temporada 1')
    ), false);
    r := r || ('Cada frase cayó en su episodio|temporada 2 y Temporada 1|' || (select string_agg(e.season_label, ' y ' order by q.quote_text) from public.podcast_quotes q join public.podcast_episodes e on e.id = q.episode_id where q.quote_text in ('q3', 'q4')));
    r := r || ('Una fila sin temporada ni episodio (formato viejo) sigue sirviendo en una obra que no se repite|1|' || (public.admin_import_podcast_quotes(jsonb_build_array(
      jsonb_build_object('row', 2, 'work_title', 'PP ' || v_s || ' Carta', 'speaker', 'juan', 'quote_text', 'sin los datos nuevos')
    )) ->> 'new'));

    -- 4. Estadísticas (diferencias respecto de antes de la prueba).
    update public.podcast_episodes set diego_score = 4 where id = v_ep1;
    insert into public.podcast_quotes (episode_id, speaker, quote_text, active) values (v_ep1, 'juan', 'apagada ' || v_s, false);
    v_s1 := public.admin_podcast_stats();
    r := r || ('Estadísticas: episodios nuevos|12|' || ((v_s1 ->> 'episodes')::integer - (v_s0 ->> 'episodes')::integer));
    r := r || ('Estadísticas: con notas de host distintas (8.5 y 4.0)|1|' || ((v_s1 ->> 'with_different_host_scores')::integer - (v_s0 ->> 'with_different_host_scores')::integer));
    r := r || ('Estadísticas: con género (Acción, Drama y Z)|3|' || ((v_s1 ->> 'with_genre')::integer - (v_s0 ->> 'with_genre')::integer));
    r := r || ('Estadísticas: frases activas de Juan (Hola, uno/dos, q3 y q4; la apagada no cuenta)|4|' || ((v_s1 ->> 'active_quotes_juan')::integer - (v_s0 ->> 'active_quotes_juan')::integer));
    r := r || ('Estadísticas: frases activas de Diego|2|' || ((v_s1 ->> 'active_quotes_diego')::integer - (v_s0 ->> 'active_quotes_diego')::integer));

    -- 5. Restricciones de las tablas.
    foreach f in array array[
      'insert into public.podcast_episodes (work_title, juan_score) values (''z'', 10.1)',
      'insert into public.podcast_episodes (episode_number, work_title) values (987001, ''  pp ' || v_s || '   CARTA '')',
      'insert into public.podcast_episodes (work_title, air_date) values (''PP ' || v_s || ' OTRA'', ''2024-05-01'')',
      'insert into public.podcast_episodes (work_title) values (''PP ' || v_s || ' DOBLE'')',
      'insert into public.podcast_episodes (work_title) values (''   '')',
      'insert into public.podcast_quotes (episode_id, speaker, quote_text) values (''' || v_ep1 || ''', ''juan'', repeat(''q'', 281))',
      'insert into public.podcast_quotes (episode_id, speaker, quote_text) values (''' || v_ep1 || ''', ''ana'', ''k'')',
      'insert into public.podcast_quotes (episode_id, speaker, quote_text) values (''' || v_ep1 || ''', ''diego'', ''  HOLA'')'
    ] loop
      begin
        execute f;
        v_msg := 'no falló';
      exception when others then
        v_msg := 'falla';
      end;
      r := r || ('Restricción: ' || split_part(split_part(f, ' values', 1), 'public.', 2) || ' ' || left(split_part(f, 'values', 2), 28) || '|falla|' || v_msg);
    end loop;

    -- Borrados: la carta -> card_id queda null; el episodio -> sus frases se van.
    delete from public.cards where slug = 'pp-' || v_s || '-uno';
    r := r || ('Al borrar la carta, el episodio queda sin vínculo|sí|' || case when (select card_id from public.podcast_episodes where id = v_ep1) is null then 'sí' else 'no' end);
    r := r || ('Al borrar la carta, el episodio sigue existiendo|sí|' || case when exists (select 1 from public.podcast_episodes where id = v_ep1) then 'sí' else 'no' end);
    select count(*) into v_before from public.podcast_quotes where episode_id = v_ep1;
    delete from public.podcast_episodes where id = v_ep1;
    r := r || ('Al borrar el episodio, sus frases se van (tenía ' || v_before || ')|0|' || (select count(*) from public.podcast_quotes where episode_id = v_ep1));

    -- 6. Permisos.
    foreach f in array array['public.podcast_episodes', 'public.podcast_quotes'] loop
      r := r || (f || ': anon y authenticated sin ningún permiso|no|' || case when has_table_privilege('anon', f, 'select,insert,update,delete') or has_table_privilege('authenticated', f, 'select') or has_table_privilege('authenticated', f, 'insert') or has_table_privilege('authenticated', f, 'update') or has_table_privilege('authenticated', f, 'delete') then 'sí' else 'no' end);
      r := r || (f || ': service_role con todo|sí|' || case when has_table_privilege('service_role', f, 'select,insert,update,delete') then 'sí' else 'no' end);
      r := r || (f || ': RLS activado y sin políticas|sí, 0|' || case when (select relrowsecurity from pg_class where oid = f::regclass) then 'sí' else 'no' end || ', ' || (select count(*) from pg_policies where schemaname = 'public' and tablename = split_part(f, '.', 2)));
    end loop;
    foreach f in array array['public.admin_import_podcast_episodes(jsonb,boolean)', 'public.admin_import_podcast_quotes(jsonb,boolean)', 'public.admin_podcast_stats()'] loop
      r := r || (split_part(f, '(', 1) || ': solo service_role la ejecuta|no, no, sí|' ||
        case when has_function_privilege('anon', f, 'execute') then 'sí' else 'no' end || ', ' ||
        case when has_function_privilege('authenticated', f, 'execute') then 'sí' else 'no' end || ', ' ||
        case when has_function_privilege('service_role', f, 'execute') then 'sí' else 'no' end);
    end loop;
    foreach rol in array array['anon', 'authenticated'] loop
      execute 'set local role ' || rol;
      begin
        perform count(*) from public.podcast_episodes;
        v_msg := 'pudo leer';
      exception when insufficient_privilege then
        v_msg := 'no pudo';
      end;
      execute 'reset role';
      r := r || (rol || ' no puede leer podcast_episodes|no pudo|' || v_msg);
      execute 'set local role ' || rol;
      begin
        perform public.admin_podcast_stats();
        v_msg := 'pudo llamar';
      exception when insufficient_privilege then
        v_msg := 'no pudo';
      end;
      execute 'reset role';
      r := r || (rol || ' no puede llamar admin_podcast_stats|no pudo|' || v_msg);
    end loop;

    -- Deshace TODO lo de arriba (rollback interno a propósito).
    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;  -- un error de verdad: se muestra tal cual
      end if;
  end;

  -- No quedó nada.
  r := r || ('Sin datos: episodios de prueba que quedaron|0|' || (select count(*) from public.podcast_episodes where work_title like 'PP ' || v_s || '%'));
  r := r || ('Sin datos: frases de esos episodios que quedaron|0|' || (select count(*) from public.podcast_quotes q join public.podcast_episodes e on e.id = q.episode_id where e.work_title like 'PP ' || v_s || '%'));
  r := r || ('Sin datos: cartas de prueba que quedaron|0|' || (select count(*) from public.cards where slug like 'pp-' || v_s || '%'));

  return query
  select i::integer,
         split_part(r[i], '|', 1),
         split_part(r[i], '|', 2),
         split_part(r[i], '|', 3),
         case when split_part(r[i], '|', 2) = split_part(r[i], '|', 3) then 'OK' else 'FALLA' end
  from generate_subscripts(r, 1) as i
  order by i;
end;
$$;

select * from pg_temp.prueba_datos_podcast();
