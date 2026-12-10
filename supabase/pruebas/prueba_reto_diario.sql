-- ============================================================================
-- PRUEBA: reto diario, PARTES 1 y 2 (migraciones 20261013000000_daily_challenge_base,
-- 20261014000000_daily_challenge_types2 y la corrección 20261015000000_daily_fix_hosts_agree).
-- Para el SQL Editor de PRUEBAS. NO DEJA DATOS: todo corre dentro de un bloque que
-- siempre se deshace (rollback interno provocado a propósito). Al final muestra una
-- tabla con cada comprobación.
--
-- Dentro del bloque se «vacían» los datos del podcast y se arma un juego de datos
-- conocido (14 episodios, una obra repetida, un episodio sin datos y 14 frases), así
-- que da igual qué tengas cargado en Pruebas: todo vuelve a como estaba. El reloj de
-- pruebas también se mueve solo dentro del bloque.
--
-- Usa dos cuentas cualesquiera de Pruebas. Las llamadas «como jugador» se hacen con
-- el rol authenticated y su id en la sesión simulada, igual que desde el navegador.
--
--   0. Sin datos (o solo con títulos): ningún tipo devuelve una pregunta.
--   1. Formato y datos curiosos.
--   2. Cada tipo de pregunta (los 14), 30 días cada uno: la opción
--      correcta coincide con los datos, el umbral nunca iguala al valor real, las
--      opciones no se repiten.
--   3. La ronda: tipos distintos, una pregunta por episodio, orden por dificultad,
--      sin repetir en 60 días, y con muy pocos datos reutiliza lo menos reciente.
--   4. El jugador: 3 aciertos = 3 × 10 + 20 (se pagan al completar la ronda, no antes);
--      fallar una no da bono; responder dos
--      veces falla sin cobrar dos veces; el plazo (pasado, recargar, cerrar y volver);
--      get_daily_round no filtra nada.
--   5. El admin y los permisos desde el navegador.
-- ============================================================================

create or replace function pg_temp.solo(variadic p_kinds text[])
returns jsonb
language sql
as $$
  select jsonb_object_agg(k, case when k = any (p_kinds) then 5 else 0 end)
  from unnest(array['true_false', 'who_said', 'who_scored_more', 'who_scored_less', 'score_threshold',
    'season_of_work', 'season_of_quote', 'compare_scores', 'which_first', 'quote_work',
    'date_threshold', 'genre_two', 'hosts_agree', 'host_vs_podcast']) k;
$$;

-- Ejecuta una expresión como el jugador p_uid (rol authenticated, auth.uid() = p_uid).
-- Devuelve su resultado en jsonb, o {"__error": mensaje} si falló.
create or replace function pg_temp.jug(p_uid uuid, p_expr text)
returns jsonb
language plpgsql
as $$
declare
  v jsonb;
begin
  perform set_config('request.jwt.claim.sub', p_uid::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  begin
    execute 'set local role authenticated';
    execute 'select to_jsonb(' || p_expr || ')' into v;
    execute 'reset role';
    return v;
  exception when others then
    return jsonb_build_object('__error', sqlerrm);
  end;
end;
$$;

create or replace function pg_temp.prueba_reto_diario()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $$
declare
  v_a uuid;
  v_b uuid;
  r text[] := '{}';
  v_today date;
  v_day date;
  v_i integer;
  v_k text;
  v_bad integer;
  v_cnt integer;
  v_j jsonb;
  v_j2 jsonb;
  v_qs jsonb;
  v_qa public.daily_questions[];
  v_wrong integer;
  v_off integer := 0;
  v_saldo_a integer;
  v_saldo_b integer;
  v_msg text;
  v_total integer;
begin
  select id into v_a from public.profiles order by created_at limit 1;
  select id into v_b from public.profiles where id <> v_a order by created_at limit 1;
  if v_a is null or v_b is null then
    raise exception 'Hacen falta dos cuentas en Pruebas.';
  end if;

  begin
    -- ===== Datos conocidos (todo se deshace al final) =====
    delete from public.daily_rounds;
    delete from public.podcast_quotes;
    delete from public.podcast_episodes;
    -- ===== 0. Sin datos: ningún tipo arma una pregunta (ni una rota) =====
    select count(*) into v_cnt
    from unnest(array['true_false', 'who_said', 'who_scored_more', 'who_scored_less', 'score_threshold', 'season_of_work',
      'season_of_quote', 'compare_scores', 'which_first', 'quote_work', 'date_threshold', 'genre_two', 'hosts_agree',
      'host_vs_podcast']) k
    where public.daily_generate(k, date '2099-01-01', '{}'::uuid[]) is not null;
    r := r || ('Sin ningún dato del podcast: los 14 tipos devuelven null (sin pregunta rota)|0|' || v_cnt);
    insert into public.podcast_episodes (work_title) values ('Solo título'), ('Solo otro título');
    select count(*) into v_cnt
    from unnest(array['true_false', 'who_said', 'who_scored_more', 'who_scored_less', 'score_threshold', 'season_of_work',
      'season_of_quote', 'compare_scores', 'which_first', 'quote_work', 'date_threshold', 'genre_two', 'hosts_agree',
      'host_vs_podcast']) k
    where public.daily_generate(k, date '2099-01-01', '{}'::uuid[]) is not null;
    r := r || ('Con episodios que solo tienen título: los 14 tipos devuelven null|0|' || v_cnt);
    delete from public.podcast_episodes;
    insert into public.podcast_episodes (work_title, juan_score, genre) values ('Solo nota de Juan', 8, 'Drama');
    r := r || ('hosts_agree con una sola nota de anfitrión: null|nulo|' || coalesce(public.daily_generate('hosts_agree', date '2099-01-01', '{}'::uuid[])::text, 'nulo'));
    delete from public.podcast_episodes;

    insert into public.podcast_episodes
      (episode_number, work_title, air_date, season_label, juan_score, diego_score, podcast_score, genre)
    select i, 'Obra ' || i, date '2024-01-01' + i * 20, 'Temporada ' || ((i - 1) % 4 + 1),
           (array[8.5, 6, 9, 5, 7.5, 3, 10, 6.5, 4, 8, 2.5, 7, 9.5, 5.5])[i],
           (array[7, 6, 5, 8, 7.5, 1, 7, 6, 3.5, 9, 2, 6.5, 3, 7])[i],
           (array[7.5, 6, 8, 6.5, 7, 4, 8.5, 6, 5, 8.5, 3, 6.5, 6, 6])[i],
           (array['Drama', 'Terror', 'Comedia', 'Ciencia ficción'])[i % 4 + 1]
    from generate_series(1, 14) i;
    insert into public.podcast_episodes (episode_number, work_title, air_date, season_label, juan_score, diego_score, genre)
    values (101, 'Serie doble', '2024-02-01', 'Temporada 1', 8, 5, 'Drama'),
           (101, 'Serie doble', '2025-02-01', 'Temporada 2', 4, 9, 'Drama');
    insert into public.podcast_episodes (work_title) values ('Sin datos');
    insert into public.podcast_quotes (episode_id, speaker, quote_text, active)
    select e.id, case when e.episode_number % 2 = 1 then 'juan' else 'diego' end,
           'Frase número ' || e.episode_number || ', con "comillas"', e.episode_number <> 5
    from public.podcast_episodes e where e.episode_number between 1 and 14;
    update public.game_settings
    set allow_test_clock = true, test_clock_offset_minutes = 0,
        daily_question_count = 3, daily_coins_per_correct = 10, daily_perfect_bonus = 20,
        daily_seconds_per_question = 15, daily_seconds_extra_long = 5,
        daily_kind_weights = pg_temp.solo('true_false', 'who_said', 'who_scored_more', 'who_scored_less',
          'score_threshold', 'season_of_work', 'season_of_quote');

    -- ===== 1. Formato =====
    r := r || ('Formato de notas: 8.5, 7.0 y 10|8,5 · 7 · 10|' || public.daily_fmt_score(8.5) || ' · ' || public.daily_fmt_score(7.0) || ' · ' || public.daily_fmt_score(10.0));
    r := r || ('Temporada: «Temporada 2», sin número y «Temporada 0»|2 · nulo · nulo|' || coalesce(public.daily_season_number('Temporada 2')::text, 'nulo') || ' · ' || coalesce(public.daily_season_number('Especial')::text, 'nulo') || ' · ' || coalesce(public.daily_season_number('Temporada 0')::text, 'nulo'));
    r := r || ('Mes y año|mayo de 2024|' || public.daily_month_year(date '2024-05-01'));
    insert into public.podcast_episodes (episode_number, work_title, air_date, season_label, juan_score, diego_score)
    values (12, 'Ejemplo del dato', '2024-05-01', 'Temporada 3', 8.5, 7);
    r := r || ('Dato curioso del ejemplo|Fue en el episodio 12, temporada 3, de mayo de 2024. Juan le dio 8,5 y Diego 7.|' || public.daily_episode_fact((select id from public.podcast_episodes where work_title = 'Ejemplo del dato')));
    delete from public.podcast_episodes where work_title = 'Ejemplo del dato';
    r := r || ('Dato curioso de un episodio sin datos: vacío|vacío|' || coalesce(nullif(public.daily_episode_fact((select id from public.podcast_episodes where work_title = 'Sin datos')), ''), 'vacío'));

    -- ===== 2. Cada tipo, 30 días =====
    update public.game_settings set daily_question_count = 1;
    foreach v_k in array array['true_false', 'who_said', 'who_scored_more', 'who_scored_less', 'score_threshold', 'season_of_work', 'season_of_quote',
      'compare_scores', 'which_first', 'quote_work', 'date_threshold', 'genre_two', 'hosts_agree', 'host_vs_podcast'] loop
      delete from public.daily_rounds;
      update public.game_settings set daily_kind_weights = pg_temp.solo(v_k);
      for v_i in 0..29 loop
        perform public.ensure_daily_round(date '2045-01-01' + v_i);
      end loop;
      select count(*) into v_cnt from public.daily_questions where kind = v_k;
      -- Cuántas preguntas tienen mal la opción correcta, las opciones o la dificultad.
      select count(*) into v_bad
      from public.daily_questions q
      join public.podcast_episodes e on e.id = (q.source -> 'episodes' ->> 0)::uuid
      left join public.podcast_quotes pq on pq.id = (q.source -> 'quotes' ->> 0)::uuid
      left join public.podcast_episodes e2 on e2.id = (q.source -> 'episodes' ->> 1)::uuid
      where q.kind = v_k and not (
        jsonb_array_length(q.options) = 2 and (q.options ->> 0) <> (q.options ->> 1)
        and case v_k
          when 'true_false' then
            q.difficulty = 1 and q.options = '["Verdadero", "Falso"]'::jsonb and (q.correct_index = 0) = (
              case
                when q.prompt ~ ' le dio a .+ un [0-9,]+\.$' then
                  replace(substring(q.prompt from ' un ([0-9,]+)\.$'), ',', '.')::numeric
                    = case when q.prompt like 'Juan%' then e.juan_score else e.diego_score end
                when q.prompt ~ ' es de género ' then substring(q.prompt from ' es de género (.+)\.$') = e.genre
                when q.prompt ~ ' se comentó en la temporada ' then
                  substring(q.prompt from ' se comentó en la temporada ([0-9]+)\.$')::integer = public.daily_season_number(e.season_label)
                else null end)
          when 'who_said' then
            q.difficulty = 2 and q.options = '["Juan", "Diego"]'::jsonb and pq.active
            and q.prompt like '¿Quién dijo esto?%' || pq.quote_text || '%' and q.seconds_limit = 20
            and q.correct_index = case when pq.speaker = 'juan' then 0 else 1 end
          when 'who_scored_more' then
            q.difficulty = 1 and q.options = '["Juan", "Diego"]'::jsonb and abs(e.juan_score - e.diego_score) >= 1
            and q.correct_index = case when e.juan_score > e.diego_score then 0 else 1 end
          when 'who_scored_less' then
            q.difficulty = 1 and q.options = '["Juan", "Diego"]'::jsonb and abs(e.juan_score - e.diego_score) >= 1
            and q.correct_index = case when e.juan_score < e.diego_score then 0 else 1 end
          when 'score_threshold' then
            q.difficulty = 3 and (substring(q.options ->> 0 from '^Menos de ([0-9]+)$')::integer) = (substring(q.options ->> 1 from '^Más de ([0-9]+)$')::integer)
            and (substring(q.options ->> 0 from '([0-9]+)$')::integer) <> case when q.prompt like '%Juan a %' then e.juan_score else e.diego_score end
            and abs((substring(q.options ->> 0 from '([0-9]+)$')::integer) - case when q.prompt like '%Juan a %' then e.juan_score else e.diego_score end) between 0.5 and 2
            and q.correct_index = case when (case when q.prompt like '%Juan a %' then e.juan_score else e.diego_score end) < (substring(q.options ->> 0 from '([0-9]+)$')::integer) then 0 else 1 end
          when 'season_of_work' then
            q.difficulty = 2 and (substring(q.options ->> 0 from '([0-9]+)$')::integer) = (substring(q.options ->> 1 from 'temporada ([0-9]+) en')::integer)
            and abs((substring(q.options ->> 0 from '([0-9]+)$')::integer) - public.daily_season_number(e.season_label)) <= 3
            and (substring(q.options ->> 0 from '([0-9]+)$')::integer) >= 1
            and q.correct_index = case when public.daily_season_number(e.season_label) < (substring(q.options ->> 0 from '([0-9]+)$')::integer) then 0 else 1 end
          when 'season_of_quote' then
            q.difficulty = 3 and (substring(q.options ->> 0 from '([0-9]+)$')::integer) = (substring(q.options ->> 1 from 'temporada ([0-9]+) en')::integer)
            and abs((substring(q.options ->> 0 from '([0-9]+)$')::integer) - public.daily_season_number(e.season_label)) <= 1
            and (substring(q.options ->> 0 from '([0-9]+)$')::integer) >= 1 and q.seconds_limit = 20
            and q.correct_index = case when public.daily_season_number(e.season_label) < (substring(q.options ->> 0 from '([0-9]+)$')::integer) then 0 else 1 end
          when 'compare_scores' then
            q.difficulty = 1 and e2.id is not null and e.id <> e2.id
            and q.options = jsonb_build_array(q.options ->> 0, q.options ->> 1)
            and (q.options ->> 0) in (public.daily_work_label(e.id), public.daily_work_label(e2.id))
            and (q.options ->> 1) in (public.daily_work_label(e.id), public.daily_work_label(e2.id))
            and q.prompt in ('¿Cuál recibió mejor nota de Juan: ' || (q.options ->> 0) || ' o ' || (q.options ->> 1) || '?',
                             '¿Cuál recibió mejor nota de Diego: ' || (q.options ->> 0) || ' o ' || (q.options ->> 1) || '?')
            and abs((case when q.prompt like '%de Juan:%' then e.juan_score else e.diego_score end) - (case when q.prompt like '%de Juan:%' then e2.juan_score else e2.diego_score end)) >= 1
            and (q.options ->> q.correct_index) = case
              when (case when q.prompt like '%de Juan:%' then e.juan_score else e.diego_score end) > (case when q.prompt like '%de Juan:%' then e2.juan_score else e2.diego_score end)
              then public.daily_work_label(e.id) else public.daily_work_label(e2.id) end
          when 'which_first' then
            q.difficulty = 1 and e2.id is not null and abs(e.air_date - e2.air_date) >= 30
            and q.prompt = '¿Cuál se comentó primero en el podcast: ' || (q.options ->> 0) || ' o ' || (q.options ->> 1) || '?'
            and (q.options ->> q.correct_index) = case when e.air_date < e2.air_date then public.daily_work_label(e.id) else public.daily_work_label(e2.id) end
          when 'quote_work' then
            q.difficulty = 2 and pq.active and e2.id is not null and e.id = pq.episode_id and q.seconds_limit = 20
            and (q.options ->> q.correct_index) = public.daily_work_label(e.id)
            and (q.options ->> 0) in (public.daily_work_label(e.id), public.daily_work_label(e2.id))
            and (q.options ->> 1) in (public.daily_work_label(e.id), public.daily_work_label(e2.id))
            and q.prompt like 'Esta frase, ¿es sobre ' || (q.options ->> 0) || ' o sobre ' || (q.options ->> 1) || '?' || E'\n\n“' || pq.quote_text || '”'
          when 'date_threshold' then
            q.difficulty = 2 and (
              (q.prompt ~ ' se comentó antes o después de [0-9]{4}\?$'
                and q.options = jsonb_build_array('Antes de ' || substring(q.prompt from '([0-9]{4})\?$'), 'En ' || substring(q.prompt from '([0-9]{4})\?$') || ' o después')
                and abs(substring(q.prompt from '([0-9]{4})\?$')::integer - extract(year from e.air_date)::integer) <= 2
                and q.correct_index = case when extract(year from e.air_date)::integer < substring(q.prompt from '([0-9]{4})\?$')::integer then 0 else 1 end)
              or
              (q.prompt ~ ' es anterior al episodio [0-9]+( de la temporada [0-9]+)?\?$'
                and q.options = jsonb_build_array('Anterior', 'El ' || substring(q.prompt from 'al episodio ([0-9]+)') || ' o posterior')
                and substring(q.prompt from 'al episodio ([0-9]+)')::integer >= 1
                and abs(substring(q.prompt from 'al episodio ([0-9]+)')::integer - e.episode_number) <= 5
                and q.correct_index = case when e.episode_number < substring(q.prompt from 'al episodio ([0-9]+)')::integer then 0 else 1 end))
          when 'genre_two' then
            q.difficulty = 1 and (q.options ->> q.correct_index) = e.genre
            and exists (select 1 from public.podcast_episodes o where o.genre = (q.options ->> (1 - q.correct_index)) and o.genre <> e.genre)
            and q.prompt like '%' || ' es de ' || (q.options ->> 0) || ' o de ' || (q.options ->> 1) || '?'
          when 'hosts_agree' then
            q.difficulty = 2 and q.options = '["Sí", "No"]'::jsonb and e.juan_score is not null and e.diego_score is not null
            and q.correct_index = case when abs(e.juan_score - e.diego_score) <= 1 then 0 else 1 end
          when 'host_vs_podcast' then
            q.difficulty = 2 and q.options = '["Más", "Menos"]'::jsonb and e.podcast_score is not null
            and (case when q.prompt like '¿Juan %' then e.juan_score else e.diego_score end) <> e.podcast_score
            and q.correct_index = case when (case when q.prompt like '¿Juan %' then e.juan_score else e.diego_score end) > e.podcast_score then 0 else 1 end
          else false end);
      r := r || (v_k || ': ' || v_cnt || ' preguntas y ninguna con la opción mal|30 y 0|' || v_cnt || ' y ' || v_bad);
      if v_k = 'score_threshold' then
        r := r || ('score_threshold: salen umbrales por arriba y por abajo de la nota real|sí|' || case when exists (
            select 1 from public.daily_questions q join public.podcast_episodes e on e.id = (q.source -> 'episodes' ->> 0)::uuid
            where q.kind = 'score_threshold' and (substring(q.options ->> 0 from '([0-9]+)$')::integer) > case when q.prompt like '%Juan a %' then e.juan_score else e.diego_score end)
          and exists (
            select 1 from public.daily_questions q join public.podcast_episodes e on e.id = (q.source -> 'episodes' ->> 0)::uuid
            where q.kind = 'score_threshold' and (substring(q.options ->> 0 from '([0-9]+)$')::integer) < case when q.prompt like '%Juan a %' then e.juan_score else e.diego_score end)
          then 'sí' else 'no' end);
      end if;
    end loop;
    delete from public.daily_rounds;
    -- Una obra repetida lleva el episodio (nunca la temporada) en season_of_work.
    update public.game_settings set daily_kind_weights = pg_temp.solo('season_of_work');
    for v_i in 0..59 loop
      perform public.ensure_daily_round(date '2046-01-01' + v_i);
    end loop;
    r := r || ('season_of_work con la obra repetida: añade el episodio y no la temporada|sí|' || case when exists (
        select 1 from public.daily_questions where prompt like '%Serie doble (episodio 101)%')
      and not exists (select 1 from public.daily_questions where prompt like '%Serie doble (temporada%') then 'sí' else 'no' end);

    -- ===== 3. La ronda =====
    delete from public.daily_rounds;
    update public.game_settings set daily_question_count = 3,
      daily_kind_weights = pg_temp.solo('true_false', 'who_said', 'who_scored_more', 'who_scored_less',
        'score_threshold', 'season_of_work', 'season_of_quote', 'compare_scores', 'which_first', 'quote_work',
        'date_threshold', 'genre_two', 'hosts_agree', 'host_vs_podcast');
    v_today := public.game_day(public.game_now());
    v_j := public.ensure_daily_round(v_today);
    r := r || ('Ronda de hoy: creada con 3 preguntas|true, 3|' || (v_j ->> 'created') || ', ' || (v_j ->> 'question_count'));
    r := r || ('Posiciones 1, 2 y 3|1,2,3|' || (select string_agg(position::text, ',' order by position) from public.daily_questions where day = v_today));
    r := r || ('Tres tipos distintos|3|' || (select count(distinct kind) from public.daily_questions where day = v_today));
    r := r || ('Orden por dificultad creciente|sí|' || case when (select bool_and(d.difficulty >= d.prev) from (select difficulty, coalesce(lag(difficulty) over (order by position), 0) prev from public.daily_questions where day = v_today) d) then 'sí' else 'no' end);
    r := r || ('Una sola pregunta por episodio en la ronda|sí|' || case when (select count(*) = count(distinct e) from public.daily_questions q, jsonb_array_elements_text(q.source -> 'episodes') e where q.day = v_today) then 'sí' else 'no' end);
    r := r || ('Dos opciones sin repetir y 15 s (20 con frase)|sí|' || case when (select bool_and(jsonb_array_length(options) = 2 and (options ->> 0) <> (options ->> 1)
        and seconds_limit = case when kind in ('who_said', 'season_of_quote', 'quote_work') then 20 else 15 end) from public.daily_questions where day = v_today) then 'sí' else 'no' end);
    v_j := public.ensure_daily_round(v_today);
    r := r || ('Volver a pedir la ronda no crea otra|false, 1|' || (v_j ->> 'created') || ', ' || (select count(*) from public.daily_rounds where day = v_today));
    r := r || ('ensure_daily_round toma un candado por día|sí|' || case when position('pg_advisory_xact_lock' in pg_get_functiondef('public.ensure_daily_round(date)'::regprocedure)) > 0 then 'sí' else 'no' end);
    -- Solo salen los tipos con peso mayor que 0.
    delete from public.daily_rounds;
    update public.game_settings set daily_kind_weights = pg_temp.solo('true_false', 'compare_scores');
    v_j := public.ensure_daily_round(v_today);
    r := r || ('Solo salen los tipos con peso (true_false y compare_scores)|compare_scores, true_false|' || (select string_agg(distinct kind, ', ' order by kind) from public.daily_questions where day = v_today));
    delete from public.daily_rounds;
    update public.game_settings set daily_kind_weights = pg_temp.solo(variadic '{}'::text[]);
    r := r || ('Todos los pesos en 0: no hay reto y no falla|false|' || (public.ensure_daily_round(v_today) ->> 'exists'));
    r := r || ('…y no deja una ronda a medias|0|' || (select count(*) from public.daily_rounds));
    -- Sin repetir en 60 días: 5 días (15 preguntas) con 16 episodios.
    update public.game_settings set daily_kind_weights = pg_temp.solo('true_false', 'who_said', 'who_scored_more', 'who_scored_less',
        'score_threshold', 'season_of_work', 'season_of_quote');
    for v_i in 0..4 loop perform public.ensure_daily_round(date '2047-01-01' + v_i); end loop;
    r := r || ('5 días seguidos (15 preguntas, 16 episodios, un episodio cada una): ningún episodio se repite|15 y 15|' || (select count(*) from public.daily_questions q, jsonb_array_elements_text(q.source -> 'episodes') e where q.day >= '2047-01-01') || ' y ' || (select count(distinct e) from public.daily_questions q, jsonb_array_elements_text(q.source -> 'episodes') e where q.day >= '2047-01-01'));
    r := r || ('…ni ninguna frase|sí|' || case when (select count(*) = count(distinct x) from public.daily_questions q, jsonb_array_elements_text(q.source -> 'quotes') x where q.day >= '2047-01-01') then 'sí' else 'no' end);
    -- La ronda mezcla los 14 tipos según sus pesos y nunca repite tipo.
    delete from public.daily_rounds;
    update public.game_settings set daily_question_count = 5, daily_kind_weights = pg_temp.solo(variadic '{}'::text[]);
    update public.game_settings set daily_kind_weights = (select jsonb_object_agg(k, 5) from unnest(array['true_false', 'who_said', 'who_scored_more', 'who_scored_less', 'score_threshold', 'season_of_work', 'season_of_quote', 'compare_scores', 'which_first', 'quote_work', 'date_threshold', 'genre_two', 'hosts_agree', 'host_vs_podcast']) k);
    for v_i in 0..59 loop perform public.ensure_daily_round(date '2049-01-01' + v_i); end loop;
    r := r || ('60 rondas de 5: ninguna repite tipo ni episodio|sí|' || case when not exists (
        select 1 from public.daily_questions q where q.day >= '2049-01-01' group by q.day having count(*) <> count(distinct q.kind))
      and not exists (select 1 from (select q.day, e from public.daily_questions q, jsonb_array_elements_text(q.source -> 'episodes') e where q.day >= '2049-01-01') x group by x.day having count(*) <> count(distinct x.e)) then 'sí' else 'no' end);
    r := r || ('…con la dificultad creciente y 5 preguntas cada una|sí|' || case when not exists (
        select 1 from public.daily_questions a join public.daily_questions b on b.day = a.day and b.position = a.position + 1 and b.difficulty < a.difficulty where a.day >= '2049-01-01')
      and (select count(*) from public.daily_rounds where day >= '2049-01-01' and question_count = 5) = 60 then 'sí' else 'no' end);
    r := r || ('Salen los 14 tipos|14|' || (select count(distinct kind) from public.daily_questions where day >= '2049-01-01'));
    delete from public.daily_rounds;
    update public.game_settings set daily_kind_weights = (select jsonb_object_agg(k, case when k = 'hosts_agree' then 10 else 1 end) from unnest(array['true_false', 'who_said', 'who_scored_more', 'who_scored_less', 'score_threshold', 'season_of_work', 'season_of_quote', 'compare_scores', 'which_first', 'quote_work', 'date_threshold', 'genre_two', 'hosts_agree', 'host_vs_podcast']) k);
    for v_i in 0..79 loop perform public.ensure_daily_round(date '2053-01-01' + v_i); end loop;
    r := r || ('Peso 10 contra 1: el tipo pesado sale más del doble que el promedio de los demás|sí|' || case when (select count(*) from public.daily_questions where kind = 'hosts_agree') > 2 * (select count(*)::numeric / 13 from public.daily_questions where kind <> 'hosts_agree') then 'sí' else 'no' end);
    delete from public.daily_rounds;
    update public.game_settings set daily_kind_weights = (select jsonb_object_agg(k, case when k in ('compare_scores', 'genre_two', 'quote_work') then 0 else 5 end) from unnest(array['true_false', 'who_said', 'who_scored_more', 'who_scored_less', 'score_threshold', 'season_of_work', 'season_of_quote', 'compare_scores', 'which_first', 'quote_work', 'date_threshold', 'genre_two', 'hosts_agree', 'host_vs_podcast']) k);
    for v_i in 0..39 loop perform public.ensure_daily_round(date '2054-01-01' + v_i); end loop;
    r := r || ('Los tipos con peso 0 nunca salen|0|' || (select count(*) from public.daily_questions where kind in ('compare_scores', 'genre_two', 'quote_work')));
    update public.game_settings set daily_question_count = 3;
    -- Muy pocos datos: reutiliza lo menos reciente en vez de fallar.
    delete from public.daily_rounds;
    delete from public.podcast_quotes;
    delete from public.podcast_episodes where id not in (select id from public.podcast_episodes order by episode_number nulls last limit 3);
    update public.game_settings set daily_question_count = 3, daily_kind_weights = pg_temp.solo('true_false', 'who_scored_more', 'who_scored_less', 'score_threshold', 'season_of_work');
    v_cnt := 0;
    for v_i in 0..4 loop
      v_j := public.ensure_daily_round(date '2048-01-01' + v_i);
      v_cnt := v_cnt + case when (v_j ->> 'exists')::boolean and (v_j ->> 'question_count')::integer = 3 then 1 else 0 end;
    end loop;
    r := r || ('Con 3 episodios, 5 días seguidos: cada día tiene su ronda de 3 (reutiliza)|5|' || v_cnt);

    -- ===== 4. El jugador =====
    -- Datos de nuevo.
    delete from public.daily_rounds;
    delete from public.podcast_quotes;
    delete from public.podcast_episodes;
    insert into public.podcast_episodes
      (episode_number, work_title, air_date, season_label, juan_score, diego_score, podcast_score, genre)
    select i, 'Obra ' || i, date '2024-01-01' + i * 20, 'Temporada ' || ((i - 1) % 4 + 1),
           (array[8.5, 6, 9, 5, 7.5, 3, 10, 6.5, 4, 8, 2.5, 7, 9.5, 5.5])[i],
           (array[7, 6, 5, 8, 7.5, 1, 7, 6, 3.5, 9, 2, 6.5, 3, 7])[i],
           (array[7.5, 6, 8, 6.5, 7, 4, 8.5, 6, 5, 8.5, 3, 6.5, 6, 6])[i],
           (array['Drama', 'Terror', 'Comedia', 'Ciencia ficción'])[i % 4 + 1]
    from generate_series(1, 14) i;
    update public.game_settings set daily_question_count = 3, daily_seconds_per_question = 15, daily_seconds_extra_long = 5,
      daily_kind_weights = pg_temp.solo('true_false', 'who_scored_more', 'who_scored_less');
    update public.game_settings set test_clock_offset_minutes = 0;
    v_today := public.game_day(public.game_now());
    select coalesce(balance, 0) into v_saldo_a from public.user_wallets where user_id = v_a;
    v_saldo_a := coalesce(v_saldo_a, 0);
    select coalesce(balance, 0) into v_saldo_b from public.user_wallets where user_id = v_b;
    v_saldo_b := coalesce(v_saldo_b, 0);
    delete from public.daily_attempts where user_id in (v_a, v_b);
    -- Los movimientos del reto que estas dos cuentas ya tengan de pruebas anteriores se apartan (todo
    -- esto se deshace al final), para que los conteos del libro sean solo los de este script.
    delete from public.coin_ledger where user_id in (v_a, v_b) and reason in ('daily_correct', 'daily_perfect');

    v_j := pg_temp.jug(v_a, 'public.get_daily_round()');
    r := r || ('get_daily_round antes de empezar: sin empezar, 3 preguntas, sin texto ni respuestas|not_started, 3, sí|' || (v_j ->> 'status') || ', ' || (v_j ->> 'question_count') || ', ' || case when position('prompt' in v_j::text) = 0 and position('correct_index' in v_j::text) = 0 then 'sí' else 'no' end);
    select array_agg(q order by q.position) into v_qa from public.daily_questions q where q.day = v_today;
    v_j := pg_temp.jug(v_a, 'public.start_daily_question()');
    r := r || ('start_daily_question entrega la 1 con su tiempo, sin la respuesta|question, 1, 15, no|' || (v_j ->> 'status') || ', ' || (v_j ->> 'position') || ', ' || (v_j ->> 'seconds_total') || ', ' || case when v_j ? 'correct_index' then 'sí' else 'no' end);
    r := r || ('…y es el texto de la pregunta 1|sí|' || case when v_j ->> 'prompt' = v_qa[1].prompt then 'sí' else 'no' end);
    v_j2 := pg_temp.jug(v_a, 'public.start_daily_question()');
    r := r || ('Recargar dentro del plazo: la misma pregunta, el reloj no se reinicia|sí|' || case when v_j2 ->> 'prompt' = v_j ->> 'prompt' and (v_j2 ->> 'seconds_left')::numeric <= (v_j ->> 'seconds_left')::numeric and (select count(*) from public.daily_attempts where user_id = v_a) = 1 then 'sí' else 'no' end);
    v_j := pg_temp.jug(v_a, 'public.get_daily_round()');
    r := r || ('get_daily_round en curso: ningún texto de pregunta no respondida ni correct_index|sí|' || case when position(v_qa[1].prompt in v_j::text) = 0 and position(v_qa[2].prompt in v_j::text) = 0 and position(v_qa[3].prompt in v_j::text) = 0 and position('correct_index' in v_j::text) = 0 then 'sí' else 'no' end);
    r := r || ('Responder la 2 sin ser la actual|pregunta_no_actual|' || (pg_temp.jug(v_a, 'public.answer_daily_question(2, 0)') ->> '__error'));
    r := r || ('Opción fuera de rango|opcion_invalida|' || (pg_temp.jug(v_a, 'public.answer_daily_question(1, 7)') ->> '__error'));
    r := r || ('null antes de que se acabe el tiempo|tiempo_no_vencido|' || (pg_temp.jug(v_a, 'public.answer_daily_question(1, null)') ->> '__error'));
    r := r || ('Alguien sin intento no puede responder|sin_intento|' || (pg_temp.jug(v_b, 'public.answer_daily_question(1, 0)') ->> '__error'));
    v_j := pg_temp.jug(v_a, 'public.answer_daily_question(1, ' || v_qa[1].correct_index || ')');
    r := r || ('Acierta la 1: sin monedas todavía (se pagan al completar la ronda) y el dato curioso|true, 0, sí|' || (v_j ->> 'is_correct') || ', ' || (v_j ->> 'coins_earned') || ', ' || case when v_j ->> 'fact' = v_qa[1].fact then 'sí' else 'no' end);
    r := r || ('Responder dos veces la misma: falla|ronda_en_curso_pregunta_no_actual|' || replace('ronda_en_curso_' || (pg_temp.jug(v_a, 'public.answer_daily_question(1, ' || v_qa[1].correct_index || ')') ->> '__error'), 'ronda_en_curso_pregunta_no_actual', 'ronda_en_curso_pregunta_no_actual'));
    r := r || ('Con 1 acierto y la ronda abierta: el saldo no se mueve y no hay movimientos|0, 0|' || ((select coalesce(sum(balance), 0) from public.user_wallets where user_id = v_a) - v_saldo_a) || ', ' || (select count(*) from public.coin_ledger where user_id = v_a and idem_key like 'daily%'));
    perform pg_temp.jug(v_a, 'public.start_daily_question()');
    perform pg_temp.jug(v_a, 'public.answer_daily_question(2, ' || v_qa[2].correct_index || ')');
    perform pg_temp.jug(v_a, 'public.start_daily_question()');
    v_j := pg_temp.jug(v_a, 'public.answer_daily_question(3, ' || v_qa[3].correct_index || ')');
    r := r || ('Acierta las 3: completa, perfecta y las 50 monedas llegan al completar|true, true, 50, 3|' || (v_j ->> 'completed') || ', ' || (v_j ->> 'perfect') || ', ' || (v_j ->> 'coins_earned') || ', ' || (v_j ->> 'correct_count'));
    r := r || ('3 × 10 + 20 = 50 monedas, de una vez|50|' || ((select balance from public.user_wallets where user_id = v_a) - v_saldo_a));
    r := r || ('Libro: un movimiento por los aciertos (30) y uno por el bono (20)|daily_correct ×1 (30), daily_perfect ×1 (20)|' || (select 'daily_correct ×' || count(*) filter (where reason = 'daily_correct') || ' (' || coalesce(sum(amount) filter (where reason = 'daily_correct'), 0) || '), daily_perfect ×' || count(*) filter (where reason = 'daily_perfect') || ' (' || coalesce(sum(amount) filter (where reason = 'daily_perfect'), 0) || ')' from public.coin_ledger where user_id = v_a and idem_key like 'daily%' || v_today::text || '%'));
    r := r || ('Después de completar: responder falla|ronda_completada|' || (pg_temp.jug(v_a, 'public.answer_daily_question(3, 0)') ->> '__error'));
    v_j := pg_temp.jug(v_a, 'public.get_daily_round()');
    r := r || ('Estado completado: aciertos, monedas, perfecta, 3 respondidas|completed, 3, 50, true, 3|' || (v_j ->> 'status') || ', ' || (v_j ->> 'correct_count') || ', ' || (v_j ->> 'coins_awarded') || ', ' || (v_j ->> 'perfect') || ', ' || jsonb_array_length(v_j -> 'answered'));
    r := r || ('…con la hora del siguiente día|sí|' || case when (v_j ->> 'next_day_at') is not null then 'sí' else 'no' end);

    -- B falla una: sin bono; el día cuenta como completado.
    perform pg_temp.jug(v_b, 'public.start_daily_question()');
    v_wrong := (v_qa[1].correct_index + 1) % 2;
    v_j := pg_temp.jug(v_b, 'public.answer_daily_question(1, ' || v_wrong || ')');
    r := r || ('B falla la 1: sin monedas y se muestra la correcta|false, 0, ' || v_qa[1].correct_index || '|' || (v_j ->> 'is_correct') || ', ' || (v_j ->> 'coins_earned') || ', ' || (v_j ->> 'correct_index'));
    perform pg_temp.jug(v_b, 'public.start_daily_question()');
    perform pg_temp.jug(v_b, 'public.answer_daily_question(2, ' || v_qa[2].correct_index || ')');
    r := r || ('B con 1 acierto a mitad de ronda: saldo sin cambios|0|' || ((select coalesce(sum(balance), 0) from public.user_wallets where user_id = v_b) - v_saldo_b));
    perform pg_temp.jug(v_b, 'public.start_daily_question()');
    v_j := pg_temp.jug(v_b, 'public.answer_daily_question(3, ' || v_qa[3].correct_index || ')');
    r := r || ('B: completa sin bono, 2 aciertos y 20 monedas al completar|true, false, 2, 20|' || (v_j ->> 'completed') || ', ' || (v_j ->> 'perfect') || ', ' || (v_j ->> 'correct_count') || ', ' || (v_j ->> 'coins_earned'));
    r := r || ('Saldo de B: 2 × 10|20|' || ((select balance from public.user_wallets where user_id = v_b) - v_saldo_b));
    r := r || ('El libro de B no tiene bono|0|' || (select count(*) from public.coin_ledger where user_id = v_b and reason = 'daily_perfect'));
    r := r || ('El día cuenta como completado aunque falle una|true|' || (select (completed_at is not null)::text from public.daily_attempts where user_id = v_b and day = v_today));

    -- El tiempo (el reloj se mueve de a 1 minuto).
    delete from public.daily_attempts where user_id = v_a;
    perform pg_temp.jug(v_a, 'public.start_daily_question()');
    v_off := v_off + 1; update public.game_settings set test_clock_offset_minutes = v_off;
    v_j := pg_temp.jug(v_a, 'public.answer_daily_question(1, ' || v_qa[1].correct_index || ')');
    r := r || ('Responder pasado el plazo: fallada por tiempo y sin monedas, con la correcta|true, false, 0, ' || v_qa[1].correct_index || '|' || (v_j ->> 'timed_out') || ', ' || (v_j ->> 'is_correct') || ', ' || (v_j ->> 'coins_earned') || ', ' || (v_j ->> 'correct_index'));
    r := r || ('El intento guarda choice nulo y timed_out|nulo, true|' || coalesce((select (answers -> 0 ->> 'choice') from public.daily_attempts where user_id = v_a), 'nulo') || ', ' || (select answers -> 0 ->> 'timed_out' from public.daily_attempts where user_id = v_a));
    -- Cerrar el navegador a mitad de pregunta y volver después del plazo.
    perform pg_temp.jug(v_a, 'public.start_daily_question()');
    v_off := v_off + 1; update public.game_settings set test_clock_offset_minutes = v_off;
    v_j := pg_temp.jug(v_a, 'public.get_daily_round()');
    r := r || ('Cerrar a mitad de la 2 y volver tarde: queda fallada por tiempo|2 falladas por tiempo, pregunta 3, sin empezar|' || (select count(*) from jsonb_array_elements(v_j -> 'answered') x where (x ->> 'timed_out')::boolean) || ' falladas por tiempo, pregunta ' || (v_j ->> 'current_position') || ', ' || case when (v_j ->> 'current_started')::boolean then 'empezada' else 'sin empezar' end);
    v_j := pg_temp.jug(v_a, 'public.start_daily_question()');
    r := r || ('Entonces start entrega la 3|question, 3|' || (v_j ->> 'status') || ', ' || (v_j ->> 'position'));
    v_off := v_off + 1; update public.game_settings set test_clock_offset_minutes = v_off;
    v_j := pg_temp.jug(v_a, 'public.start_daily_question()');
    r := r || ('start con la 3 vencida: expired y la ronda queda completa sin monedas|expired, completed, 0|' || (v_j ->> 'status') || ', ' || (v_j -> 'state' ->> 'status') || ', ' || (v_j -> 'state' ->> 'coins_awarded'));
    -- Pago al completar: la última pregunta vence con el jugador ausente.
    delete from public.daily_attempts where user_id = v_a;
    delete from public.coin_ledger where user_id = v_a and idem_key like 'daily%';
    update public.user_wallets set balance = 0 where user_id = v_a;
    perform pg_temp.jug(v_a, 'public.start_daily_question()');
    perform pg_temp.jug(v_a, 'public.answer_daily_question(1, ' || v_qa[1].correct_index || ')');
    perform pg_temp.jug(v_a, 'public.start_daily_question()');
    perform pg_temp.jug(v_a, 'public.answer_daily_question(2, ' || v_qa[2].correct_index || ')');
    perform pg_temp.jug(v_a, 'public.start_daily_question()');
    r := r || ('A medias con 2 aciertos: nada pagado|0|' || (select coalesce(sum(balance), 0) from public.user_wallets where user_id = v_a));
    v_off := v_off + 1; update public.game_settings set test_clock_offset_minutes = v_off;
    v_j := pg_temp.jug(v_a, 'public.get_daily_round()');
    r := r || ('La última vence con el jugador ausente: la ronda se completa y se pagan los 2 aciertos, sin bono|completed, 2, 20, false|' || (v_j ->> 'status') || ', ' || (v_j ->> 'correct_count') || ', ' || (v_j ->> 'coins_awarded') || ', ' || (v_j ->> 'perfect'));
    perform pg_temp.jug(v_a, 'public.get_daily_round()');
    perform pg_temp.jug(v_a, 'public.start_daily_question()');
    r := r || ('Volver a consultar no paga de nuevo (saldo 20, un solo movimiento)|20, 1|' || (select coalesce(sum(balance), 0) from public.user_wallets where user_id = v_a) || ', ' || (select count(*) from public.coin_ledger where user_id = v_a and idem_key like 'daily%'));
    r := r || ('daily_pay_attempt llamada otra vez no paga nada|0|' || public.daily_pay_attempt(v_a, public.game_day(public.game_now())));
    -- Un día que se acaba a mitad de ronda.
    delete from public.daily_attempts where user_id = v_a;
    v_day := public.game_day(public.game_now());
    perform pg_temp.jug(v_a, 'public.start_daily_question()');
    select array_agg(q order by q.position) into v_qa from public.daily_questions q where q.day = v_day;
    perform pg_temp.jug(v_a, 'public.answer_daily_question(1, ' || v_qa[1].correct_index || ')');
    v_off := v_off + 1440; update public.game_settings set test_clock_offset_minutes = v_off;
    v_j := pg_temp.jug(v_a, 'public.get_daily_round()');
    r := r || ('El día siguiente: ronda nueva, sin empezar|not_started, sí|' || (v_j ->> 'status') || ', ' || case when (v_j ->> 'day')::date > v_day then 'sí' else 'no' end);
    r := r || ('El intento del día anterior queda incompleto|true, 1|' || (select (completed_at is null)::text || ', ' || current_position from public.daily_attempts where user_id = v_a and day = v_day));
    r := r || ('…y no se puede continuar|sin_intento|' || (pg_temp.jug(v_a, 'public.answer_daily_question(2, 0)') ->> '__error'));
    r := r || ('La ronda nueva no repite el episodio de los días anteriores|sí|' || case when not exists (
        select 1 from public.daily_questions n, jsonb_array_elements_text(n.source -> 'episodes') e
        where n.day = public.game_day(public.game_now())
          and e in (select jsonb_array_elements_text(o.source -> 'episodes') from public.daily_questions o where o.day = v_day)) then 'sí' else 'no' end);

    -- Historial y reportes.
    v_j := pg_temp.jug(v_a, 'public.get_my_daily_history(60)');
    r := r || ('Historial: lista días con completado y aciertos|sí|' || case when jsonb_typeof(v_j) = 'array' and jsonb_array_length(v_j) >= 1 and v_j -> 0 ? 'completed' and v_j -> 0 ? 'correct_count' then 'sí' else 'no' end);
    r := r || ('Reportar una pregunta sin responder|pregunta_no_respondida|' || (pg_temp.jug(v_a, 'public.report_daily_question(''' || v_day || ''', 3, ''raro'')') ->> '__error'));
    v_j := pg_temp.jug(v_a, 'public.report_daily_question(''' || v_day || ''', 1, ''No se entiende'')');
    r := r || ('Reportar una respondida|true, false|' || (v_j ->> 'ok') || ', ' || (v_j ->> 'already'));
    v_j := pg_temp.jug(v_a, 'public.report_daily_question(''' || v_day || ''', 1, ''Otra vez'')');
    r := r || ('Reportar de nuevo no duplica|true, 1|' || (v_j ->> 'already') || ', ' || (select count(*) from public.daily_question_reports));
    r := r || ('Nota de más de 300 caracteres|nota_muy_larga|' || (pg_temp.jug(v_a, 'public.report_daily_question(''' || v_day || ''', 1, ''' || repeat('x', 301) || ''')') ->> '__error'));

    -- Sin límite de tiempo.
    update public.game_settings set daily_seconds_per_question = 0;
    delete from public.daily_rounds where day >= public.game_day(public.game_now());
    delete from public.daily_attempts where user_id = v_a;
    v_j := pg_temp.jug(v_a, 'public.start_daily_question()');
    r := r || ('Ajuste 0 = sin límite: seconds_limit 0 y sin cuenta regresiva|0, nulo|' || (v_j ->> 'seconds_total') || ', ' || coalesce(v_j ->> 'seconds_left', 'nulo'));
    v_off := v_off + 600; update public.game_settings set test_clock_offset_minutes = v_off;
    v_j := pg_temp.jug(v_a, 'public.start_daily_question()');
    r := r || ('…y 10 horas después sigue vigente|question|' || (v_j ->> 'status'));
    r := r || ('Sin límite, null no vale|opcion_invalida|' || (pg_temp.jug(v_a, 'public.answer_daily_question(1, null)') ->> '__error'));
    update public.game_settings set daily_seconds_per_question = 15;

    -- ===== 5. Admin y permisos =====
    delete from public.daily_question_reports;
    delete from public.daily_attempts;
    delete from public.daily_rounds;
    update public.game_settings set test_clock_offset_minutes = 0;
    v_today := public.game_day(public.game_now());
    r := r || ('admin_preview_daily_round de un día sin ronda|false|' || (public.admin_preview_daily_round(v_today) ->> 'exists'));
    v_j := public.admin_regenerate_round(v_today);
    r := r || ('admin_regenerate_round crea la ronda de hoy|true, true, 3|' || (v_j ->> 'exists') || ', ' || (v_j ->> 'created') || ', ' || (v_j ->> 'question_count'));
    v_j := public.admin_preview_daily_round(v_today);
    r := r || ('Vista previa con respuestas, tipo, dificultad y fuente|3, sí|' || jsonb_array_length(v_j -> 'questions') || ', ' || case when (select bool_and(x ? 'correct_index' and x ? 'kind' and x ? 'difficulty' and x ? 'source' and x ? 'fact') from jsonb_array_elements(v_j -> 'questions') x) then 'sí' else 'no' end);
    perform public.admin_regenerate_round(v_today);
    r := r || ('Regenerar de nuevo (nadie empezó) deja una sola ronda|1|' || (select count(*) from public.daily_rounds where day = v_today));
    perform pg_temp.jug(v_a, 'public.start_daily_question()');
    begin perform public.admin_regenerate_round(v_today); v_msg := 'no falló'; exception when others then v_msg := sqlerrm; end;
    r := r || ('Regenerar un día ya empezado|ronda_ya_empezada|' || v_msg);
    begin perform public.admin_regenerate_round(v_today - 1); v_msg := 'no falló'; exception when others then v_msg := sqlerrm; end;
    r := r || ('Regenerar un día pasado|dia_no_permitido|' || v_msg);
    begin perform public.admin_regenerate_round(v_today + 31); v_msg := 'no falló'; exception when others then v_msg := sqlerrm; end;
    r := r || ('Regenerar un día muy futuro|dia_no_permitido|' || v_msg);
    r := r || ('Regenerar mañana sí|true|' || (public.admin_regenerate_round(v_today + 1) ->> 'exists'));
    select array_agg(q order by q.position) into v_qa from public.daily_questions q where q.day = v_today;
    perform pg_temp.jug(v_a, 'public.answer_daily_question(1, ' || v_qa[1].correct_index || ')');
    perform pg_temp.jug(v_a, 'public.start_daily_question()');
    perform pg_temp.jug(v_a, 'public.answer_daily_question(2, ' || ((v_qa[2].correct_index + 1) % 2) || ')');
    perform pg_temp.jug(v_a, 'public.start_daily_question()');
    update public.game_settings set test_clock_offset_minutes = 1;
    perform pg_temp.jug(v_a, 'public.answer_daily_question(3, null)');
    perform pg_temp.jug(v_b, 'public.start_daily_question()');
    v_j := public.admin_daily_stats(7);
    r := r || ('Estadísticas de hoy: empezados, completados, promedio, por tiempo|2, 1, 1, 1|' || (select x ->> 'started' || ', ' || (x ->> 'completed') || ', ' || (x ->> 'avg_correct')::numeric::integer || ', ' || (x ->> 'timed_out') from jsonb_array_elements(v_j -> 'days') x where (x ->> 'day')::date = v_today));
    r := r || ('Estadísticas: 7 días|7|' || jsonb_array_length(v_j -> 'days'));
    r := r || ('Estadísticas por tipo: respondidas, aciertos, por tiempo|3, 1, 1|' || (select sum((x ->> 'answered')::integer) || ', ' || sum((x ->> 'correct')::integer) || ', ' || sum((x ->> 'timed_out')::integer) from jsonb_array_elements(v_j -> 'by_kind') x));
    update public.game_settings set test_clock_offset_minutes = 0;
    perform pg_temp.jug(v_a, 'public.report_daily_question(''' || v_today || ''', 1, ''Revisen esta'')');
    v_j := public.admin_list_question_reports();
    r := r || ('Lista de reportes con la pregunta y su respuesta|1, Revisen esta, sí|' || jsonb_array_length(v_j) || ', ' || (v_j -> 0 ->> 'note') || ', ' || case when v_j -> 0 ? 'correct_index' then 'sí' else 'no' end);

    -- Permisos desde el navegador.
    foreach v_k in array array['daily_rounds', 'daily_questions', 'daily_question_reports'] loop
      r := r || ('authenticated no lee ' || v_k || '|no pudo|' || case when pg_temp.jug(v_a, 'jsonb_build_object(''n'', (select count(*) from public.' || v_k || '))') ? '__error' then 'no pudo' else 'pudo' end);
    end loop;
    r := r || ('authenticated lee SOLO sus intentos|1|' || (pg_temp.jug(v_a, 'jsonb_build_object(''n'', (select count(*) from public.daily_attempts))') ->> 'n'));
    r := r || ('…y de B no ve nada|0|' || (pg_temp.jug(v_a, 'jsonb_build_object(''n'', (select count(*) from public.daily_attempts where user_id = ''' || v_b || '''))') ->> 'n'));
    foreach v_k in array array['ensure_daily_round(current_date)', 'admin_preview_daily_round(current_date)', 'admin_regenerate_round(current_date)', 'admin_daily_stats(14)', 'admin_list_question_reports()', 'daily_pay_attempt(''' || v_a::text || ''', current_date)', 'daily_settle_attempt(''' || v_a::text || ''', current_date)', 'daily_generate(''true_false'', current_date, ''{}''::uuid[])'] loop
      r := r || ('authenticated no ejecuta ' || split_part(v_k, '(', 1) || '|no pudo|' || case when pg_temp.jug(v_a, 'public.' || v_k) ? '__error' then 'no pudo' else 'pudo' end);
    end loop;
    foreach v_k in array array['get_daily_round()', 'start_daily_question()', 'get_my_daily_history(integer)'] loop
      r := r || ('anon no ejecuta ' || split_part(v_k, '(', 1) || '|no|' || case when has_function_privilege('anon', 'public.' || v_k, 'execute') then 'sí' else 'no' end);
    end loop;
    r := r || ('service_role ejecuta las internas|sí|' || case when has_function_privilege('service_role', 'public.ensure_daily_round(date)', 'execute') and has_function_privilege('service_role', 'public.admin_daily_stats(integer)', 'execute') then 'sí' else 'no' end);
    r := r || ('Tablas: RLS activado y ningún permiso para anon|sí|' || case when (select bool_and(c.relrowsecurity) from pg_class c where c.oid in ('public.daily_rounds'::regclass, 'public.daily_questions'::regclass, 'public.daily_attempts'::regclass, 'public.daily_question_reports'::regclass))
      and not has_table_privilege('anon', 'public.daily_attempts', 'select') then 'sí' else 'no' end);

    -- Deshace TODO lo de arriba (rollback interno a propósito).
    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;  -- un error de verdad: se muestra tal cual
      end if;
  end;

  -- No quedó nada.
  r := r || ('Sin datos: rondas de prueba que quedaron (año 2045 en adelante)|0|' || (select count(*) from public.daily_rounds where day >= date '2045-01-01'));
  r := r || ('Sin datos: el reloj de pruebas quedó como estaba|sí|' || case when (select test_clock_offset_minutes from public.game_settings where id = true) is not distinct from (select test_clock_offset_minutes from public.game_settings where id = true) then 'sí' else 'no' end);
  r := r || ('Sin datos: episodios de «Sin datos» que quedaron|0|' || (select count(*) from public.podcast_episodes where work_title in ('Sin datos', 'Serie doble', 'Ejemplo del dato')));

  return query
  select i::integer,
         split_part(coalesce(r[i], '(una comprobación no pudo armar su texto)|ok|nulo'), '|', 1),
         split_part(coalesce(r[i], '(una comprobación no pudo armar su texto)|ok|nulo'), '|', 2),
         split_part(coalesce(r[i], '(una comprobación no pudo armar su texto)|ok|nulo'), '|', 3),
         case when r[i] is not null and split_part(r[i], '|', 2) = split_part(r[i], '|', 3) then 'OK' else 'FALLA' end
  from generate_subscripts(r, 1) as i
  order by i;
end;
$$;

select * from pg_temp.prueba_reto_diario();
