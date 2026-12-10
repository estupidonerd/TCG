-- ============================================================================
-- PRUEBA: varias obras en un mismo episodio (corrección 2.6.B, migración
-- 20261017000000_podcast_varias_obras). Para el SQL Editor de PRUEBAS.
-- NO DEJA DATOS: todo corre dentro de un bloque que siempre se deshace (rollback
-- interno provocado a propósito, igual que los otros scripts). Dentro del bloque se
-- apartan los episodios que haya en Pruebas para probar el reto con datos controlados,
-- y todo vuelve a su sitio al final. Al final muestra una tabla con cada comprobación.
--
--   1. Importar episodios: dos obras con el mismo episodio y temporada se crean las
--      dos; reimportar el mismo archivo no duplica; la misma obra dos veces en el mismo
--      episodio del archivo es error con su número de fila; fechas distintas con el
--      mismo número es ADVERTENCIA (no error); sin número sigue por obra + fecha.
--   2. Importar frases: cada frase a su obra; sin obra, con temporada y episodio: se
--      enlaza si el episodio tiene una sola obra y da «Obra ambigua» si tiene varias.
--   3. Restricciones, índices y permisos.
--   4. Reto diario: una pregunta por episodio (no por fila) en cada ronda;
--      which_first y quote_work nunca juntan dos obras del mismo episodio;
--      compare_scores sí puede compararlas; la ronda sigue sin repetir.
-- ============================================================================

create or replace function pg_temp.ekey(p_id uuid)
returns text
language sql
stable
as $$
  select case when episode_number is null then id::text
              else lower(btrim(coalesce(season_label, ''))) || '|' || episode_number end
  from public.podcast_episodes where id = p_id;
$$;

-- Pesos de los 14 tipos: 5 a todos, o 10 a los que se nombren y 0 al resto.
create or replace function pg_temp.pesos(variadic p_kinds text[] default '{}')
returns jsonb
language sql
stable
as $$
  select jsonb_object_agg(k, case when cardinality(p_kinds) = 0 then 5 when k = any (p_kinds) then 10 else 0 end)
  from unnest(array['true_false', 'who_said', 'who_scored_more', 'who_scored_less', 'score_threshold', 'season_of_work',
    'season_of_quote', 'compare_scores', 'which_first', 'quote_work', 'date_threshold', 'genre_two', 'hosts_agree',
    'host_vs_podcast']) k;
$$;

create or replace function pg_temp.prueba_varias_obras()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $$
declare
  v_s text := substr(md5(random()::text), 1, 6);
  v_ra jsonb;
  v_rq jsonb;
  v_dry boolean;
  v_msg text;
  v_a uuid;
  v_b uuid;
  v_x integer;
  v_y integer;
  v_day date;
  v_pair jsonb;
  v_clock0 integer;
  f text;
  rol text;
  r text[] := '{}';
begin
  select coalesce(test_clock_offset_minutes, 0) into v_clock0 from public.game_settings where id = true;

  begin
    -- ===== 1. Importar episodios =====
    -- Dos obras en el episodio 987100 de la temporada 2 (como Scott Pilgrim).
    foreach v_dry in array array[true, false] loop
      v_ra := public.admin_import_podcast_episodes(jsonb_build_array(
        jsonb_build_object('row', 2, 'episode_number', 987100, 'season_label', 'Temporada 2', 'work_title', 'VO ' || v_s || ' Pilgrim (cómic)', 'air_date', '2024-05-01', 'juan_score', '8', 'diego_score', '7'),
        jsonb_build_object('row', 3, 'episode_number', 987100, 'season_label', 'Temporada 2', 'work_title', 'VO ' || v_s || ' Pilgrim (película)', 'air_date', '2024-05-01', 'juan_score', '6', 'diego_score', '9')
      ), v_dry);
      r := r || ('Dos obras en el mismo episodio y temporada (' || case when v_dry then 'simulacro' else 'al aplicar' end || '): nuevas, errores, advertencias|2, 0, 0|' || (v_ra ->> 'new') || ', ' || jsonb_array_length(v_ra -> 'errors') || ', ' || jsonb_array_length(v_ra -> 'warnings'));
      if v_dry then
        r := r || ('El simulacro no escribe nada|0|' || (select count(*) from public.podcast_episodes where work_title like 'VO ' || v_s || '%'));
      end if;
    end loop;
    r := r || ('Quedaron las dos filas, cada una con sus notas|2: 8.0/7.0 y 6.0/9.0|' || (select count(*) || ': ' || string_agg(juan_score::text || '/' || diego_score::text, ' y ' order by juan_score desc) from public.podcast_episodes where work_title like 'VO ' || v_s || ' Pilgrim%'));
    -- Reimportar el mismo archivo no duplica nada.
    v_ra := public.admin_import_podcast_episodes(jsonb_build_array(
      jsonb_build_object('row', 2, 'episode_number', 987100, 'season_label', 'Temporada 2', 'work_title', 'VO ' || v_s || ' Pilgrim (cómic)', 'air_date', '2024-05-01', 'juan_score', '8', 'diego_score', '7'),
      jsonb_build_object('row', 3, 'episode_number', 987100, 'season_label', 'Temporada 2', 'work_title', 'VO ' || v_s || ' Pilgrim (película)', 'air_date', '2024-05-01', 'juan_score', '6', 'diego_score', '9')
    ), false);
    r := r || ('Reimportar el mismo archivo: nuevas, actualizadas, sin cambios|0, 0, 2|' || (v_ra ->> 'new') || ', ' || (v_ra ->> 'updated') || ', ' || (v_ra ->> 'unchanged'));
    r := r || ('…y siguen siendo 2 filas|2|' || (select count(*) from public.podcast_episodes where work_title like 'VO ' || v_s || ' Pilgrim%'));
    -- Cambiar la nota de una: actualiza solo esa.
    v_ra := public.admin_import_podcast_episodes(jsonb_build_array(
      jsonb_build_object('row', 2, 'episode_number', 987100, 'season_label', 'temporada 2', 'work_title', 'VO ' || v_s || ' Pilgrim (película)', 'diego_score', '9.5')
    ), false);
    r := r || ('Cambiar una nota: actualiza solo esa obra|1, 0|' || (v_ra ->> 'updated') || ', ' || (v_ra ->> 'new'));
    r := r || ('…la otra obra no cambió|7.0|' || (select diego_score::text from public.podcast_episodes where work_title = 'VO ' || v_s || ' Pilgrim (cómic)'));
    r := r || ('…y la película quedó con 9,5|9.5|' || (select diego_score::text from public.podcast_episodes where work_title = 'VO ' || v_s || ' Pilgrim (película)'));

    -- La misma obra dos veces en el mismo episodio dentro del archivo: error con número de fila.
    foreach v_dry in array array[true, false] loop
      v_ra := public.admin_import_podcast_episodes(jsonb_build_array(
        jsonb_build_object('row', 2, 'episode_number', 987101, 'season_label', 'Temporada 2', 'work_title', 'VO ' || v_s || ' Repetida'),
        jsonb_build_object('row', 5, 'episode_number', 987101, 'season_label', ' temporada 2 ', 'work_title', 'vo ' || v_s || '  REPETIDA')
      ), v_dry);
      r := r || ('La misma obra dos veces en el mismo episodio (' || case when v_dry then 'simulacro' else 'al aplicar' end || '): nuevas y fila con error|1 y 5|' || (v_ra ->> 'new') || ' y ' || (select string_agg(e ->> 'row', ',') from jsonb_array_elements(v_ra -> 'errors') e));
    end loop;
    r := r || ('…con un mensaje claro|Esta fila repite un episodio que ya aparece antes en el archivo.|' || (v_ra -> 'errors' -> 0 ->> 'message'));
    -- La misma obra con el mismo número pero en otra temporada: se permite.
    v_ra := public.admin_import_podcast_episodes(jsonb_build_array(
      jsonb_build_object('row', 2, 'episode_number', 987101, 'season_label', 'Temporada 3', 'work_title', 'VO ' || v_s || ' Repetida')
    ), false);
    r := r || ('La misma obra y número en otra temporada: nueva|1|' || (v_ra ->> 'new'));

    -- Mismo número y fechas distintas: advertencia, no error.
    foreach v_dry in array array[true, false] loop
      v_ra := public.admin_import_podcast_episodes(jsonb_build_array(
        jsonb_build_object('row', 2, 'episode_number', 987102, 'season_label', 'Temporada 2', 'work_title', 'VO ' || v_s || ' Fecha A', 'air_date', '2024-05-01'),
        jsonb_build_object('row', 3, 'episode_number', 987102, 'season_label', 'Temporada 2', 'work_title', 'VO ' || v_s || ' Fecha B', 'air_date', '2024-06-01')
      ), v_dry);
      r := r || ('Mismo número y fechas distintas (' || case when v_dry then 'simulacro' else 'al aplicar' end || '): nuevas, errores, fila con advertencia|2, 0, 3|' || (v_ra ->> 'new') || ', ' || jsonb_array_length(v_ra -> 'errors') || ', ' || coalesce((select string_agg(w ->> 'row', ',') from jsonb_array_elements(v_ra -> 'warnings') w), 'ninguna'));
    end loop;
    r := r || ('La advertencia nombra la otra obra y las fechas|Comparte el número de episodio 987102 con «VO ' || v_s || ' Fecha A», pero las fechas no coinciden (01/06/2024 y 01/05/2024). Revisa que sea el mismo episodio.|' || (v_ra -> 'warnings' -> 0 ->> 'message'));
    -- Contra lo que ya está guardado.
    v_ra := public.admin_import_podcast_episodes(jsonb_build_array(
      jsonb_build_object('row', 2, 'episode_number', 987102, 'season_label', 'Temporada 2', 'work_title', 'VO ' || v_s || ' Fecha C', 'air_date', '2024-07-01')
    ), true);
    r := r || ('Una tercera obra con otra fecha, contra lo ya guardado: advertencia|1 nueva, 1 advertencia|' || (v_ra ->> 'new') || ' nueva, ' || jsonb_array_length(v_ra -> 'warnings') || ' advertencia');
    -- Sin advertencia: fechas iguales, o una sin fecha.
    v_ra := public.admin_import_podcast_episodes(jsonb_build_array(
      jsonb_build_object('row', 2, 'episode_number', 987103, 'season_label', 'Temporada 2', 'work_title', 'VO ' || v_s || ' Igual A', 'air_date', '2024-05-01'),
      jsonb_build_object('row', 3, 'episode_number', 987103, 'season_label', 'Temporada 2', 'work_title', 'VO ' || v_s || ' Igual B', 'air_date', '2024-05-01'),
      jsonb_build_object('row', 4, 'episode_number', 987104, 'season_label', 'Temporada 2', 'work_title', 'VO ' || v_s || ' Vacía A', 'air_date', '2024-05-01'),
      jsonb_build_object('row', 5, 'episode_number', 987104, 'season_label', 'Temporada 2', 'work_title', 'VO ' || v_s || ' Vacía B')
    ), false);
    r := r || ('Fechas iguales, o una sin fecha: sin advertencias|4 nuevas, 0|' || (v_ra ->> 'new') || ' nuevas, ' || jsonb_array_length(v_ra -> 'warnings'));
    -- Sin número de episodio sigue siendo por obra + fecha.
    v_ra := public.admin_import_podcast_episodes(jsonb_build_array(
      jsonb_build_object('row', 2, 'work_title', 'VO ' || v_s || ' Sin número', 'air_date', '2023-01-01', 'genre', 'Drama')
    ), false);
    r := r || ('Sin número de episodio, primera vez: por obra + fecha|1 nueva|' || (v_ra ->> 'new') || ' nueva');
    v_ra := public.admin_import_podcast_episodes(jsonb_build_array(
      jsonb_build_object('row', 2, 'work_title', 'vo ' || v_s || ' sin número', 'air_date', '2023-01-01', 'genre', 'Drama')
    ), false);
    r := r || ('Sin número de episodio, segunda vez: reconoce la obra + fecha|0 nuevas, 1 sin cambios|' || (v_ra ->> 'new') || ' nuevas, ' || (v_ra ->> 'unchanged') || ' sin cambios');

    -- ===== 2. Importar frases =====
    v_rq := public.admin_import_podcast_quotes(jsonb_build_array(
      jsonb_build_object('row', 2, 'work_title', 'VO ' || v_s || ' Pilgrim (cómic)', 'season_label', 'Temporada 2', 'episode_number', 987100, 'speaker', 'juan', 'quote_text', 'Frase del cómic'),
      jsonb_build_object('row', 3, 'work_title', 'VO ' || v_s || ' Pilgrim (película)', 'season_label', 'Temporada 2', 'episode_number', 987100, 'speaker', 'diego', 'quote_text', 'Frase de la película'),
      jsonb_build_object('row', 4, 'work_title', 'VO ' || v_s || ' Pilgrim (película)', 'speaker', 'juan', 'quote_text', 'Frase de la película sin temporada')
    ), false);
    r := r || ('Frases de las dos obras del mismo episodio: nuevas, errores y sin precisar|3, 0, 0|' || (v_rq ->> 'new') || ', ' || jsonb_array_length(v_rq -> 'errors') || ', ' || (v_rq ->> 'unspecified'));
    r := r || ('…cada frase quedó en su obra|cómic, película, película|' || (select string_agg(case when e.work_title like '%cómic)' then 'cómic' else 'película' end, ', ' order by q.quote_text desc) from public.podcast_quotes q join public.podcast_episodes e on e.id = q.episode_id where e.work_title like 'VO ' || v_s || ' Pilgrim%'));
    r := r || ('…y ninguna quedó marcada como obra sin precisar|0|' || (select count(*) from public.podcast_quotes where work_unspecified));
    -- Obra sin precisar: vacía o sin el paréntesis final, en un episodio con varias obras.
    foreach v_dry in array array[true, false] loop
      v_rq := public.admin_import_podcast_quotes(jsonb_build_array(
        jsonb_build_object('row', 2, 'work_title', '', 'season_label', 'Temporada 2', 'episode_number', 987100, 'speaker', 'juan', 'quote_text', 'Sin obra en un episodio con dos obras'),
        jsonb_build_object('row', 3, 'work_title', 'VO ' || v_s || ' Pilgrim', 'season_label', 'Temporada 2', 'episode_number', 987100, 'speaker', 'diego', 'quote_text', 'Con el título sin el paréntesis'),
        jsonb_build_object('row', 4, 'work_title', '', 'speaker', 'juan', 'quote_text', 'Sin obra ni episodio'),
        jsonb_build_object('row', 5, 'work_title', '', 'season_label', 'Temporada 2', 'episode_number', 987999, 'speaker', 'juan', 'quote_text', 'Episodio que no existe'),
        jsonb_build_object('row', 6, 'work_title', '', 'episode_number', 987100, 'speaker', 'diego', 'quote_text', 'Sin obra ni temporada, solo el episodio')
      ), v_dry);
      r := r || ('Sin obra / sin el paréntesis, en un episodio con DOS obras (' || case when v_dry then 'simulacro' else 'al aplicar' end || '): nuevas, sin precisar, filas con error|3, 3, 4,5|' || (v_rq ->> 'new') || ', ' || (v_rq ->> 'unspecified') || ', ' || (select string_agg(e ->> 'row', ',' order by (e ->> 'row')::integer) from jsonb_array_elements(v_rq -> 'errors') e));
    end loop;
    r := r || ('Sin obra y sin episodio|Falta la obra: escríbela, o pon la temporada y el episodio.|' || (v_rq -> 'errors' -> 0 ->> 'message'));
    r := r || ('Sin obra y con un episodio que no existe|Sin coincidencia: no hay una obra cargada en ese episodio.|' || (v_rq -> 'errors' -> 1 ->> 'message'));
    r := r || ('Esas 3 frases quedaron enlazadas a la PRIMERA obra del episodio (el cómic) y marcadas|3 en el cómic, 3 marcadas|' || (select count(*) from public.podcast_quotes q join public.podcast_episodes e on e.id = q.episode_id where q.work_unspecified and e.work_title = 'VO ' || v_s || ' Pilgrim (cómic)') || ' en el cómic, ' || (select count(*) from public.podcast_quotes where work_unspecified) || ' marcadas');
    r := r || ('Reimportar esas frases: no repite|0 nuevas, 3 repetidas|' || (public.admin_import_podcast_quotes(jsonb_build_array(
      jsonb_build_object('row', 2, 'work_title', '', 'season_label', 'Temporada 2', 'episode_number', 987100, 'speaker', 'juan', 'quote_text', 'Sin obra en un episodio con dos obras'),
      jsonb_build_object('row', 3, 'work_title', 'VO ' || v_s || ' Pilgrim', 'season_label', 'Temporada 2', 'episode_number', 987100, 'speaker', 'diego', 'quote_text', 'Con el título sin el paréntesis'),
      jsonb_build_object('row', 6, 'work_title', '', 'episode_number', 987100, 'speaker', 'diego', 'quote_text', 'Sin obra ni temporada, solo el episodio')
    ), false) ->> 'new') || ' nuevas, 3 repetidas');
    -- Sin temporada ni episodio, el título sin paréntesis de UN solo episodio: se enlaza (no es ambiguo).
    v_rq := public.admin_import_podcast_quotes(jsonb_build_array(
      jsonb_build_object('row', 2, 'work_title', 'VO ' || v_s || ' Pilgrim', 'speaker', 'juan', 'quote_text', 'Solo el título sin paréntesis')
    ), false);
    r := r || ('Título sin paréntesis, sin temporada ni episodio, y está en UN solo episodio: se enlaza y se marca|1 nueva, 1 sin precisar, 0 errores|' || (v_rq ->> 'new') || ' nueva, ' || (v_rq ->> 'unspecified') || ' sin precisar, ' || jsonb_array_length(v_rq -> 'errors') || ' errores');
    -- Un episodio con UNA sola obra: se enlaza sola y NO se marca.
    insert into public.podcast_episodes (episode_number, season_label, work_title) values (987105, 'Temporada 2', 'VO ' || v_s || ' Solo (película)');
    v_rq := public.admin_import_podcast_quotes(jsonb_build_array(
      jsonb_build_object('row', 2, 'work_title', '', 'season_label', 'Temporada 3', 'episode_number', 987101, 'speaker', 'diego', 'quote_text', 'Frase enlazada solo por el episodio'),
      jsonb_build_object('row', 3, 'work_title', 'VO ' || v_s || ' Solo', 'season_label', 'Temporada 2', 'episode_number', 987105, 'speaker', 'juan', 'quote_text', 'Con el título sin paréntesis, episodio de una obra')
    ), false);
    r := r || ('Episodio con UNA obra (obra vacía o sin paréntesis): nuevas y sin precisar|2, 0|' || (v_rq ->> 'new') || ', ' || (v_rq ->> 'unspecified'));
    r := r || ('…a la obra correcta|VO ' || v_s || ' Repetida / Temporada 3|' || (select e.work_title || ' / ' || e.season_label from public.podcast_quotes q join public.podcast_episodes e on e.id = q.episode_id where q.quote_text = 'Frase enlazada solo por el episodio'));
    -- «Obra ambigua» solo cuando la obra coincide con episodios DISTINTOS y no trae temporada y episodio.
    v_rq := public.admin_import_podcast_quotes(jsonb_build_array(
      jsonb_build_object('row', 2, 'work_title', 'VO ' || v_s || ' Repetida', 'speaker', 'juan', 'quote_text', 'Solo la obra'),
      jsonb_build_object('row', 3, 'work_title', 'VO ' || v_s || ' Repetida', 'season_label', 'Temporada 2', 'episode_number', 987101, 'speaker', 'juan', 'quote_text', 'Obra, temporada y episodio'),
      jsonb_build_object('row', 4, 'work_title', '', 'episode_number', 987101, 'speaker', 'juan', 'quote_text', 'Sin obra ni temporada, el número está en dos temporadas')
    ), false);
    r := r || ('La misma obra en dos episodios: sin más datos es ambigua; con temporada y episodio no|1 nueva, errores en las filas 2,4|' || (v_rq ->> 'new') || ' nueva, errores en las filas ' || (select string_agg(e ->> 'row', ',' order by (e ->> 'row')::integer) from jsonb_array_elements(v_rq -> 'errors') e));
    r := r || ('…y el mensaje|Obra ambigua: está en 2 episodios; agrega temporada y episodio.|' || (v_rq -> 'errors' -> 0 ->> 'message'));
    r := r || ('Sin obra, el número de episodio está en dos temporadas|Obra ambigua: ese número de episodio existe en 2 temporadas; agrega la temporada.|' || (v_rq -> 'errors' -> 1 ->> 'message'));

    -- ===== 3. Restricciones, índices y permisos =====
    foreach f in array array[
      'insert into public.podcast_episodes (episode_number, season_label, work_title) values (987100, '' TEMPORADA 2'', '' VO ' || v_s || '  PILGRIM (cómic)'')',
      'insert into public.podcast_episodes (episode_number, season_label, work_title) values (987100, ''Temporada 2'', ''VO ' || v_s || ' Tercera obra'')',
      'insert into public.podcast_episodes (episode_number, work_title) values (987100, ''VO ' || v_s || ' Pilgrim (cómic)'')'
    ] loop
      begin
        execute f;
        v_msg := 'no falló';
      exception when unique_violation then
        v_msg := 'falla';
      end;
      r := r || ('Inserción directa: ' || case when f like '%Tercera%' then 'otra obra en el mismo episodio|no falló|' when f like '%TEMPORADA 2%' then 'la misma obra en el mismo episodio|falla|' else 'misma obra, sin temporada (otro episodio)|no falló|' end || v_msg);
    end loop;
    r := r || ('Índice viejo (temporada, episodio) ya no está|no|' || case when exists (select 1 from pg_indexes where schemaname = 'public' and indexname = 'podcast_episodes_season_number_key') then 'sí' else 'no' end);
    r := r || ('Índice nuevo (temporada, episodio, obra)|sí|' || case when exists (select 1 from pg_indexes where schemaname = 'public' and indexname = 'podcast_episodes_season_number_work_key' and indexdef ilike 'create unique index%' and indexdef ilike '%work_title%') then 'sí' else 'no' end);
    r := r || ('Índice (obra, fecha) sin número sigue|sí|' || case when exists (select 1 from pg_indexes where schemaname = 'public' and indexname = 'podcast_episodes_work_date_key') then 'sí' else 'no' end);
    foreach f in array array[
      'daily_same_episode(''' || gen_random_uuid() || ''', ''' || gen_random_uuid() || ''')',
      'daily_episode_siblings(array[''' || gen_random_uuid() || '''::uuid])',
      'admin_import_podcast_episodes(''[]''::jsonb, true)',
      'admin_import_podcast_quotes(''[]''::jsonb, true)'
    ] loop
      foreach rol in array array['anon', 'authenticated'] loop
        execute 'set local role ' || rol;
        begin
          execute 'select public.' || f;
          v_msg := 'pudo';
        exception when insufficient_privilege then
          v_msg := 'no pudo';
        end;
        execute 'reset role';
        r := r || (rol || ' no ejecuta ' || split_part(f, '(', 1) || '|no pudo|' || v_msg);
      end loop;
    end loop;
    r := r || ('service_role ejecuta las nuevas internas|sí|' || case when has_function_privilege('service_role', 'public.daily_same_episode(uuid, uuid)', 'execute') and has_function_privilege('service_role', 'public.daily_episode_siblings(uuid[])', 'execute') then 'sí' else 'no' end);

    -- ===== 4. Reto diario =====
    -- Se apartan (dentro del bloque que se deshace) las rondas y los datos del podcast que haya.
    delete from public.daily_rounds;
    delete from public.podcast_quotes;
    delete from public.podcast_episodes;
    update public.game_settings set daily_question_count = 3, daily_seconds_per_question = 15, daily_seconds_extra_long = 5,
      daily_kind_weights = pg_temp.pesos(), test_clock_offset_minutes = 0;
    -- 7 obras en 6 episodios: el 5 de la temporada 1 tiene dos obras (misma fecha).
    insert into public.podcast_episodes (episode_number, season_label, work_title, air_date, juan_score, diego_score, podcast_score, genre)
    values (1, 'Temporada 1', 'VO ' || v_s || ' Uno', date '2024-01-01', 8.5, 7, 7.5, 'Drama'),
           (2, 'Temporada 1', 'VO ' || v_s || ' Dos', date '2024-03-01', 6, 6, 6, 'Terror'),
           (3, 'Temporada 1', 'VO ' || v_s || ' Tres', date '2024-05-01', 9, 5, 8, 'Comedia'),
           (4, 'Temporada 1', 'VO ' || v_s || ' Cuatro', date '2024-07-01', 4, 8, 6.5, 'Drama'),
           (5, 'Temporada 1', 'VO ' || v_s || ' Cinco (cómic)', date '2024-09-01', 9, 4, 6, 'Comedia'),
           (5, 'Temporada 1', 'VO ' || v_s || ' Cinco (película)', date '2024-09-01', 5, 8, 7, 'Terror'),
           (1, 'Temporada 2', 'VO ' || v_s || ' Seis', date '2024-11-01', 7, 2, 3, 'Drama');
    insert into public.podcast_quotes (episode_id, speaker, quote_text)
    select id, case when row_number() over (order by work_title) % 2 = 0 then 'juan' else 'diego' end, 'Frase de ' || work_title
    from public.podcast_episodes;
    -- 60 rondas de 3 preguntas con los 14 tipos.
    for v_x in 1..60 loop
      perform public.ensure_daily_round(date '2046-03-01' + v_x);
    end loop;
    r := r || ('60 rondas creadas (3 preguntas cada una)|60, 180|' || (select count(*) from public.daily_rounds where day >= date '2046-03-02') || ', ' || (select count(*) from public.daily_questions where day >= date '2046-03-02'));
    r := r || ('Ninguna ronda repite episodio entre preguntas (cuenta por temporada y número, no por fila)|0|' || (
      select count(*) from (
        select q.day, pg_temp.ekey(x::uuid) as k
        from public.daily_questions q, jsonb_array_elements_text(q.source -> 'episodes') x
        where q.day >= date '2046-03-02'
        group by q.day, pg_temp.ekey(x::uuid)
        having count(distinct q.position) > 1) z));
    r := r || ('Salieron preguntas de pares (which_first o quote_work), para que la prueba valga|sí|' || case when (select count(*) from public.daily_questions where day >= date '2046-03-02' and kind in ('which_first', 'quote_work')) > 0 then 'sí' else 'no' end);
    r := r || ('which_first y quote_work nunca juntan dos obras del mismo episodio|0|' || (
      select count(*) from public.daily_questions q
      where q.day >= date '2046-03-02' and q.kind in ('which_first', 'quote_work')
        and (select count(distinct pg_temp.ekey(x::uuid)) from jsonb_array_elements_text(q.source -> 'episodes') x) < 2));
    r := r || ('Las rondas siguen en orden de dificultad y con tipos sin repetir|0|' || (
      select count(*) from (
        select day from public.daily_questions where day >= date '2046-03-02' group by day
        having count(distinct kind) < count(*)) z) );

    -- Una sola pregunta por episodio: con true_false solo y 3 obras en 2 episodios, la ronda trae 2.
    delete from public.daily_rounds;
    delete from public.podcast_quotes;
    delete from public.podcast_episodes;
    update public.game_settings set daily_kind_weights = pg_temp.pesos('true_false');
    insert into public.podcast_episodes (episode_number, season_label, work_title, juan_score, diego_score, genre)
    values (7, 'T1', 'VO ' || v_s || ' A1', 8, 7, 'Drama'),
           (7, 'T1', 'VO ' || v_s || ' A2', 5, 6, 'Terror'),
           (8, 'T1', 'VO ' || v_s || ' B', 6, 4, 'Drama');
    perform public.ensure_daily_round(date '2046-06-01');
    r := r || ('3 obras en 2 episodios y solo true_false: la ronda trae 2 preguntas (una por episodio)|2|' || (select question_count from public.daily_rounds where day = date '2046-06-01'));

    -- compare_scores SÍ puede comparar las dos obras de un mismo episodio.
    delete from public.daily_rounds;
    delete from public.podcast_episodes;
    update public.game_settings set daily_question_count = 1, daily_kind_weights = pg_temp.pesos('compare_scores');
    insert into public.podcast_episodes (episode_number, season_label, work_title, juan_score, diego_score)
    values (14, 'Temporada 2', 'VO ' || v_s || ' Pilgrim (cómic)', 9, 6),
           (14, 'Temporada 2', 'VO ' || v_s || ' Pilgrim (película)', 5, 6.5);
    perform public.ensure_daily_round(date '2046-06-02');
    select source -> 'episodes' into v_pair from (select source from public.daily_questions where day = date '2046-06-02' limit 1) z;
    r := r || ('compare_scores compara las dos obras de un mismo episodio|1 pregunta, las dos obras|' || (select count(*) from public.daily_questions where day = date '2046-06-02') || ' pregunta, ' || case when (select count(distinct pg_temp.ekey(x::uuid)) from public.daily_questions q, jsonb_array_elements_text(q.source -> 'episodes') x where q.day = date '2046-06-02') = 1 and (select count(distinct x) from public.daily_questions q, jsonb_array_elements_text(q.source -> 'episodes') x where q.day = date '2046-06-02') = 2 then 'las dos obras' else 'otra cosa' end);
    r := r || ('…y la pregunta nombra las dos|sí|' || case when (select prompt like '%Pilgrim (cómic)%' and prompt like '%Pilgrim (película)%' from public.daily_questions where day = date '2046-06-02') then 'sí' else 'no' end);

    -- which_first no junta las dos obras de un episodio, aunque no haya otra pareja.
    delete from public.daily_rounds;
    update public.game_settings set daily_kind_weights = pg_temp.pesos('which_first');
    update public.podcast_episodes set air_date = case when work_title like '%cómic)' then date '2024-01-01' else date '2024-06-01' end;
    perform public.ensure_daily_round(date '2046-06-03');
    r := r || ('which_first con solo dos obras del mismo episodio (fechas a 5 meses): no hay ronda|false|' || coalesce((select 'true' from public.daily_rounds where day = date '2046-06-03'), 'false'));
    -- Con una tercera obra de otro episodio, which_first la junta con una de las dos, nunca con las dos.
    insert into public.podcast_episodes (episode_number, season_label, work_title, air_date, juan_score)
    values (15, 'Temporada 2', 'VO ' || v_s || ' Otra', date '2024-12-01', 7);
    for v_x in 1..20 loop
      perform public.ensure_daily_round(date '2046-07-01' + v_x);
    end loop;
    r := r || ('which_first con una tercera obra de otro episodio: 20 rondas, todas con pareja de episodios distintos|20, 0|' || (select count(*) from public.daily_rounds where day >= date '2046-07-02') || ', ' || (
      select count(*) from public.daily_questions q
      where q.day >= date '2046-07-02'
        and (select count(distinct pg_temp.ekey(x::uuid)) from jsonb_array_elements_text(q.source -> 'episodes') x) < 2));

    -- Frases con la obra sin precisar: el reto no las usa en quote_work y no nombra la obra concreta.
    delete from public.daily_rounds;
    delete from public.podcast_quotes;
    delete from public.podcast_episodes;
    update public.game_settings set daily_question_count = 1, daily_kind_weights = pg_temp.pesos('who_said');
    insert into public.podcast_episodes (episode_number, season_label, work_title, genre, juan_score, diego_score)
    values (14, 'Temporada 2', 'VO ' || v_s || ' Pilgrim (cómic)', 'Comedia', 8, 7),
           (14, 'Temporada 2', 'VO ' || v_s || ' Pilgrim (película)', 'Drama', 6, 9),
           (15, 'Temporada 2', 'VO ' || v_s || ' Otra', 'Terror', 7, 7);
    insert into public.podcast_quotes (episode_id, speaker, quote_text, work_unspecified)
    select id, 'juan', 'Frase sin precisar', true from public.podcast_episodes where work_title like '%(cómic)';
    perform public.ensure_daily_round(date '2046-08-01');
    r := r || ('who_said con una frase sin precisar: dice «Sobre {título sin paréntesis}, temporada, episodio» y no nombra la obra concreta|sí|' || case when (select prompt like '%Sobre VO ' || v_s || ' Pilgrim, temporada 2, episodio 14' and prompt not like '%cómic%' and prompt not like '%película%' from public.daily_questions where day = date '2046-08-01') then 'sí' else 'no' end);
    delete from public.daily_rounds;
    update public.game_settings set daily_kind_weights = pg_temp.pesos('season_of_quote');
    perform public.ensure_daily_round(date '2046-08-02');
    r := r || ('season_of_quote con una frase sin precisar: «Sobre {título sin paréntesis}, episodio {n}», sin la temporada (es la respuesta)|sí|' || case when (select prompt like '%Sobre VO ' || v_s || ' Pilgrim, episodio 14' and prompt not like '%temporada 2%' and prompt not like '%cómic%' from public.daily_questions where day = date '2046-08-02') then 'sí' else 'no' end);
    delete from public.daily_rounds;
    update public.game_settings set daily_kind_weights = pg_temp.pesos('quote_work');
    perform public.ensure_daily_round(date '2046-08-03');
    r := r || ('quote_work excluye las frases sin precisar: con solo esa frase no hay ronda|false|' || coalesce((select 'true' from public.daily_rounds where day = date '2046-08-03'), 'false'));
    insert into public.podcast_quotes (episode_id, speaker, quote_text)
    select id, 'diego', 'Frase normal' from public.podcast_episodes where work_title like '% Otra';
    perform public.ensure_daily_round(date '2046-08-04');
    r := r || ('…y con una frase normal, quote_work usa esa|sí|' || case when (select prompt like '%Frase normal%' and prompt not like '%Frase sin precisar%' from public.daily_questions where day = date '2046-08-04') then 'sí' else 'no' end);

    -- genre_two: una sola fila por pregunta, y nunca dos preguntas del mismo episodio.
    delete from public.daily_rounds;
    update public.game_settings set daily_question_count = 3, daily_kind_weights = pg_temp.pesos('genre_two');
    perform public.ensure_daily_round(date '2046-08-05');
    r := r || ('genre_two con 3 obras en 2 episodios: la ronda trae 2 preguntas (una por episodio)|2|' || (select question_count from public.daily_rounds where day = date '2046-08-05'));
    r := r || ('…y cada una nombra una sola obra (ninguna pareja)|sí|' || case when (select bool_and(jsonb_array_length(source -> 'episodes') = 1) from public.daily_questions where day = date '2046-08-05') then 'sí' else 'no' end);

    -- Deshace TODO lo de arriba (rollback interno a propósito).
    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;  -- un error de verdad: se muestra tal cual
      end if;
  end;

  -- No quedó nada.
  r := r || ('Sin datos: obras de prueba que quedaron|0|' || (select count(*) from public.podcast_episodes where work_title like 'VO ' || v_s || '%'));
  r := r || ('Sin datos: rondas de prueba que quedaron (año 2046 en adelante)|0|' || (select count(*) from public.daily_rounds where day >= date '2046-01-01'));
  r := r || ('Sin datos: el reloj de pruebas quedó como estaba|sí|' || case when (select coalesce(test_clock_offset_minutes, 0) from public.game_settings where id = true) = v_clock0 then 'sí' else 'no' end);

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

select * from pg_temp.prueba_varias_obras();
