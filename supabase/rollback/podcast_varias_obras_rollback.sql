-- ============================================================================
-- ROLLBACK de 20261017000000_podcast_varias_obras: vuelve al índice único de
-- (temporada, episodio) y a las versiones anteriores de las funciones.
--
-- OJO: volver al índice viejo FALLA si ya hay dos obras con el mismo número de episodio
-- en una misma temporada (justo lo que esta migración permite). En ese caso la
-- transacción entera se deshace y no cambia nada; hay que decidir antes qué fila de cada
-- par se conserva (o renumerar una) y volver a correr este rollback. Nada se borra solo.
--
-- También quita la columna podcast_quotes.work_unspecified: se pierde la marca de «obra sin
-- precisar» de las frases que la tengan (siguen enlazadas a la misma fila).
--
-- Es seguro correrlo más de una vez. No se ejecuta automáticamente.
-- ============================================================================

begin;

-- Funciones del reto diario como estaban (sin la regla de un episodio por pregunta).
create or replace function public.ensure_daily_round(p_day date)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_existing integer;
  v_target integer;
  v_per integer;
  v_extra integer;
  v_weights jsonb;
  v_kinds text[] := array['true_false', 'who_said', 'who_scored_more', 'who_scored_less', 'score_threshold',
    'season_of_work', 'season_of_quote', 'compare_scores', 'which_first', 'quote_work', 'date_threshold',
    'genre_two', 'hosts_agree', 'host_vs_podcast'];
  v_items jsonb := '[]'::jsonb;
  v_used uuid[] := '{}';
  v_used_kinds text[] := '{}';
  v_item jsonb;
  v_fallback jsonb;
  v_gen jsonb;
  v_cands text[];
  v_pick text;
  v_pass integer;
  v_count integer;
begin
  if p_day is null then
    raise exception 'dia_invalido';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('daily_round:' || p_day::text, 0));

  select question_count into v_existing from public.daily_rounds where day = p_day;
  if found then
    return jsonb_build_object('exists', true, 'day', p_day, 'question_count', v_existing, 'created', false);
  end if;

  select daily_question_count, daily_seconds_per_question, daily_seconds_extra_long, daily_kind_weights
    into v_target, v_per, v_extra, v_weights
  from public.game_settings where id = true;

  while jsonb_array_length(v_items) < v_target loop
    v_item := null;
    v_fallback := null;
    -- Orden de preferencia: (1) un tipo que todavía no salió en la ronda y con datos
    -- sin usar en 60 días; (2) un tipo que ya salió pero con datos sin usar; (3) un
    -- tipo nuevo cuyos datos ya se usaron (el menos reciente); (4) uno repetido con
    -- datos ya usados. Si un tipo no tiene datos, se salta.
    for v_pass in 1..2 loop
      v_cands := array(
        select k from unnest(v_kinds) k
        where coalesce((v_weights ->> k)::integer, 0) > 0 and (v_pass = 2 or k <> all (v_used_kinds)));
      while v_item is null and cardinality(v_cands) > 0 loop
        -- Azar ponderado: el menor de -ln(U) / peso.
        select k into v_pick from unnest(v_cands) k
        order by -ln(1 - random()) / (v_weights ->> k)::numeric limit 1;
        v_gen := public.daily_generate(v_pick, p_day, v_used);
        v_cands := array_remove(v_cands, v_pick);
        if v_gen is not null then
          if (v_gen ->> 'reused')::boolean then
            v_fallback := coalesce(v_fallback, v_gen);
          else
            v_item := v_gen;
          end if;
        end if;
      end loop;
      exit when v_item is not null;
    end loop;
    v_item := coalesce(v_item, v_fallback);
    exit when v_item is null;

    v_items := v_items || jsonb_build_array(v_item);
    v_used_kinds := v_used_kinds || (v_item ->> 'kind');
    v_used := v_used || array(select x::uuid from jsonb_array_elements_text(v_item -> 'source' -> 'episodes') x);
  end loop;

  v_count := jsonb_array_length(v_items);
  if v_count = 0 then
    return jsonb_build_object('exists', false, 'day', p_day);
  end if;

  insert into public.daily_rounds (day, question_count) values (p_day, v_count);
  -- Por dificultad creciente (a igual dificultad, en el orden en que salieron).
  insert into public.daily_questions
    (day, position, kind, difficulty, prompt, options, correct_index, fact, source, seconds_limit)
  select p_day,
         row_number() over (order by (t.x ->> 'difficulty')::integer, t.ord)::integer,
         t.x ->> 'kind',
         (t.x ->> 'difficulty')::integer,
         t.x ->> 'prompt',
         t.x -> 'options',
         (t.x ->> 'correct_index')::integer,
         coalesce(t.x ->> 'fact', ''),
         t.x -> 'source',
         case when v_per = 0 then 0
              else v_per + case when (t.x ->> 'has_quote')::boolean then v_extra else 0 end end
  from jsonb_array_elements(v_items) with ordinality as t(x, ord);

  return jsonb_build_object('exists', true, 'day', p_day, 'question_count', v_count, 'created', true);
end;
$$;

create or replace function public.daily_gen_which_first(p_day date, p_used uuid[])
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  a record;
  b record;
  v_try integer;
  v_tried uuid[] := '{}';
  v_la text;
  v_lb text;
  v_swap boolean;
begin
  for v_try in 1..8 loop
    select e.*, (u.dist is not null) as reused into a
    from public.podcast_episodes e
    left join public.daily_episode_use(p_day) u on u.episode_id = e.id
    where e.id <> all (coalesce(p_used, '{}'::uuid[]) || v_tried) and e.air_date is not null
    order by (u.dist is not null), coalesce(u.dist, 0) desc, random()
    limit 1;
    exit when not found;
    v_tried := v_tried || a.id;

    select e.*, (u.dist is not null) as reused into b
    from public.podcast_episodes e
    left join public.daily_episode_use(p_day) u on u.episode_id = e.id
    where e.id <> a.id and e.id <> all (coalesce(p_used, '{}'::uuid[]))
      and e.air_date is not null and abs(e.air_date - a.air_date) >= 30
    order by (u.dist is not null), coalesce(u.dist, 0) desc, random()
    limit 1;
    continue when not found;

    v_la := public.daily_work_label(a.id);
    v_lb := public.daily_work_label(b.id);
    continue when v_la = v_lb;
    v_swap := random() < 0.5;
    return jsonb_build_object(
      'kind', 'which_first',
      'difficulty', 1,
      'prompt', '¿Cuál se comentó primero en el podcast: '
        || case when v_swap then v_lb || ' o ' || v_la else v_la || ' o ' || v_lb end || '?',
      'options', case when v_swap then jsonb_build_array(v_lb, v_la) else jsonb_build_array(v_la, v_lb) end,
      'correct_index', case when (a.air_date < b.air_date) <> v_swap then 0 else 1 end,
      'fact', public.daily_pair_fact(a.id, b.id),
      'source', jsonb_build_object('episodes', jsonb_build_array(a.id, b.id), 'quotes', '[]'::jsonb),
      'has_quote', false,
      'reused', (a.reused or b.reused));
  end loop;
  return null;
end;
$$;

create or replace function public.daily_gen_quote_work(p_day date, p_used uuid[])
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_q record;
  b record;
  v_try integer;
  v_tried uuid[] := '{}';
  v_la text;
  v_lb text;
  v_swap boolean;
begin
  for v_try in 1..8 loop
    select q.id as qid, q.speaker, q.quote_text, e.id as eid, e.genre,
           (ue.dist is not null or uq.dist is not null) as reused
      into v_q
    from public.podcast_quotes q
    join public.podcast_episodes e on e.id = q.episode_id
    left join public.daily_episode_use(p_day) ue on ue.episode_id = e.id
    left join public.daily_quote_use(p_day) uq on uq.quote_id = q.id
    where q.active and e.id <> all (coalesce(p_used, '{}'::uuid[]) || v_tried)
    order by (ue.dist is not null or uq.dist is not null), coalesce(least(ue.dist, uq.dist), 0) desc, random()
    limit 1;
    exit when not found;
    v_tried := v_tried || v_q.eid;

    select e.*, (u.dist is not null) as reused into b
    from public.podcast_episodes e
    left join public.daily_episode_use(p_day) u on u.episode_id = e.id
    where e.id <> v_q.eid and e.id <> all (coalesce(p_used, '{}'::uuid[]))
    order by (case when v_q.genre is not null and e.genre = v_q.genre then 0 else 1 end),
             (u.dist is not null), coalesce(u.dist, 0) desc, random()
    limit 1;
    continue when not found;

    v_la := public.daily_work_label(v_q.eid);
    v_lb := public.daily_work_label(b.id);
    continue when v_la = v_lb;
    v_swap := random() < 0.5;
    return jsonb_build_object(
      'kind', 'quote_work',
      'difficulty', 2,
      'prompt', 'Esta frase, ¿es sobre '
        || case when v_swap then v_lb || ' o sobre ' || v_la else v_la || ' o sobre ' || v_lb end
        || '?' || E'\n\n' || '“' || v_q.quote_text || '”',
      'options', case when v_swap then jsonb_build_array(v_lb, v_la) else jsonb_build_array(v_la, v_lb) end,
      'correct_index', case when v_swap then 1 else 0 end,
      'fact', concat_ws(' ', 'Lo dijo ' || initcap(v_q.speaker) || '.', nullif(public.daily_episode_fact(v_q.eid), '')),
      'source', jsonb_build_object('episodes', jsonb_build_array(v_q.eid, b.id), 'quotes', jsonb_build_array(v_q.qid)),
      'has_quote', true,
      'reused', (v_q.reused or b.reused));
  end loop;
  return null;
end;
$$;

create or replace function public.daily_gen_who_said(p_day date, p_used uuid[])
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_q record;
  v_s integer;
  v_where text;
begin
  select q.id as qid, q.speaker, q.quote_text, e.id as eid, e.work_title, e.episode_number, e.season_label,
         (ue.dist is not null or uq.dist is not null) as reused
    into v_q
  from public.podcast_quotes q
  join public.podcast_episodes e on e.id = q.episode_id
  left join public.daily_episode_use(p_day) ue on ue.episode_id = e.id
  left join public.daily_quote_use(p_day) uq on uq.quote_id = q.id
  where q.active and e.id <> all (coalesce(p_used, '{}'::uuid[]))
  order by (ue.dist is not null or uq.dist is not null), coalesce(least(ue.dist, uq.dist), 0) desc, random()
  limit 1;
  if not found then
    return null;
  end if;
  v_s := public.daily_season_number(v_q.season_label);
  -- «Sobre {obra}, temporada {t}, episodio {n}» con lo que exista.
  v_where := v_q.work_title
    || coalesce(', ' || nullif(concat_ws(', ',
         case when v_s is not null then 'temporada ' || v_s end,
         case when v_q.episode_number is not null then 'episodio ' || v_q.episode_number end), ''), '');
  return jsonb_build_object(
    'kind', 'who_said',
    'difficulty', 2,
    'prompt', '¿Quién dijo esto?' || E'\n\n' || '“' || v_q.quote_text || '”' || E'\n\n' || 'Sobre ' || v_where,
    'options', jsonb_build_array('Juan', 'Diego'),
    'correct_index', case when v_q.speaker = 'juan' then 0 else 1 end,
    'fact', concat_ws(' ', 'Lo dijo ' || initcap(v_q.speaker) || '.', nullif(public.daily_episode_fact(v_q.eid), '')),
    'source', jsonb_build_object('episodes', jsonb_build_array(v_q.eid), 'quotes', jsonb_build_array(v_q.qid)),
    'has_quote', true,
    'reused', v_q.reused);
end;
$$;

create or replace function public.daily_gen_season_of_quote(p_day date, p_used uuid[])
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_q record;
  v_s integer;
  v_ds integer[];
  v_n integer;
begin
  select q.id as qid, q.speaker, q.quote_text, e.id as eid, e.season_label,
         (ue.dist is not null or uq.dist is not null) as reused
    into v_q
  from public.podcast_quotes q
  join public.podcast_episodes e on e.id = q.episode_id
  left join public.daily_episode_use(p_day) ue on ue.episode_id = e.id
  left join public.daily_quote_use(p_day) uq on uq.quote_id = q.id
  where q.active and e.id <> all (coalesce(p_used, '{}'::uuid[]))
    and public.daily_season_number(e.season_label) is not null
  order by (ue.dist is not null or uq.dist is not null), coalesce(least(ue.dist, uq.dist), 0) desc, random()
  limit 1;
  if not found then
    return null;
  end if;
  v_s := public.daily_season_number(v_q.season_label);
  v_ds := array(select d from generate_series(-1, 1) d where v_s + d >= 1);
  v_n := v_s + v_ds[1 + floor(random() * cardinality(v_ds))::integer];
  return jsonb_build_object(
    'kind', 'season_of_quote',
    'difficulty', 3,
    'prompt', '¿En qué temporada se dijo esto?' || E'\n\n' || '“' || v_q.quote_text || '”' || E'\n\n'
      || 'Sobre ' || public.daily_work_label(v_q.eid, false),
    'options', jsonb_build_array('Antes de la temporada ' || v_n, 'De la temporada ' || v_n || ' en adelante'),
    'correct_index', case when v_s < v_n then 0 else 1 end,
    'fact', concat_ws(' ', 'Lo dijo ' || initcap(v_q.speaker) || '.', nullif(public.daily_episode_fact(v_q.eid), '')),
    'source', jsonb_build_object('episodes', jsonb_build_array(v_q.eid), 'quotes', jsonb_build_array(v_q.qid)),
    'has_quote', true,
    'reused', v_q.reused);
end;
$$;

drop function if exists public.daily_episode_siblings(uuid[]);
drop function if exists public.daily_same_episode(uuid, uuid);

-- Importación como estaba (identifica por temporada + número; la obra solo es obligatoria).
create or replace function public.admin_import_podcast_episodes(
  p_rows jsonb,
  p_dry_run boolean default true
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  r jsonb;
  v_row integer;
  v_num integer;
  v_title text;
  v_norm text;
  v_date date;
  v_season text;
  v_season_norm text;
  v_genre text;
  v_trait text;
  v_juan numeric;
  v_diego numeric;
  v_pod numeric;
  v_ex public.podcast_episodes%rowtype;
  v_matches integer;
  v_cards integer;
  v_card uuid;
  v_new_id uuid;
  v_keys text[];
  v_seen text[] := '{}';
  v_new integer := 0;
  v_updated integer := 0;
  v_unchanged integer := 0;
  v_linked integer := 0;
  v_errors jsonb := '[]'::jsonb;
begin
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' then
    raise exception 'filas_invalidas';
  end if;
  if jsonb_array_length(p_rows) > 5000 then
    raise exception 'demasiadas_filas';
  end if;

  for r in select e.value from jsonb_array_elements(p_rows) e loop
    v_row := coalesce((r->>'row')::integer, 0);
    begin
      v_title := regexp_replace(btrim(coalesce(r->>'work_title', '')), '\s+', ' ', 'g');
      if v_title = '' then
        raise exception 'La obra está vacía.';
      end if;
      v_norm := lower(v_title);

      v_num := nullif(btrim(coalesce(r->>'episode_number', '')), '')::integer;
      if v_num is not null and v_num < 1 then
        raise exception 'El número de episodio tiene que ser 1 o más.';
      end if;
      v_date := nullif(btrim(coalesce(r->>'air_date', '')), '')::date;
      v_season := nullif(regexp_replace(btrim(coalesce(r->>'season_label', '')), '\s+', ' ', 'g'), '');
      v_season_norm := lower(coalesce(v_season, ''));
      v_genre := nullif(btrim(coalesce(r->>'genre', '')), '');
      v_trait := nullif(btrim(coalesce(r->>'trait', '')), '');

      v_juan := nullif(btrim(coalesce(r->>'juan_score', '')), '')::numeric;
      v_diego := nullif(btrim(coalesce(r->>'diego_score', '')), '')::numeric;
      v_pod := nullif(btrim(coalesce(r->>'podcast_score', '')), '')::numeric;
      if v_juan is not null and (v_juan < 0 or v_juan > 10 or v_juan <> round(v_juan, 1)) then
        raise exception 'La nota de Juan tiene que estar entre 0 y 10, con un decimal como máximo.';
      end if;
      if v_diego is not null and (v_diego < 0 or v_diego > 10 or v_diego <> round(v_diego, 1)) then
        raise exception 'La nota de Diego tiene que estar entre 0 y 10, con un decimal como máximo.';
      end if;
      if v_pod is not null and (v_pod < 0 or v_pod > 10 or v_pod <> round(v_pod, 1)) then
        raise exception 'La nota del podcast tiene que estar entre 0 y 10, con un decimal como máximo.';
      end if;

      -- ¿Ya existe? Con número, por temporada + número. Sin número, por obra +
      -- fecha (sin fecha, solo por obra).
      v_ex := null;
      if v_num is not null then
        -- Con número, por temporada + número (la numeración puede reiniciarse en
        -- cada temporada; sin temporada, vale como una «temporada» vacía).
        select * into v_ex
        from public.podcast_episodes e
        where e.episode_number = v_num
          and lower(regexp_replace(btrim(coalesce(e.season_label, '')), '\s+', ' ', 'g')) = v_season_norm;
      else
        select count(*) into v_matches
        from public.podcast_episodes e
        where lower(regexp_replace(btrim(e.work_title), '\s+', ' ', 'g')) = v_norm
          and (v_date is null or e.air_date = v_date);
        if v_matches > 1 then
          raise exception 'Hay % episodios con esa obra%; pon el número de episodio para saber a cuál te refieres.',
            v_matches, case when v_date is null then ' (y la fila no trae fecha)' else ' en esa fecha' end;
        end if;
        if v_matches = 1 then
          select * into v_ex
          from public.podcast_episodes e
          where lower(regexp_replace(btrim(e.work_title), '\s+', ' ', 'g')) = v_norm
            and (v_date is null or e.air_date = v_date);
        end if;
      end if;

      -- ¿Se repite dentro del mismo archivo?
      v_keys := array[]::text[];
      if v_num is not null then
        v_keys := v_keys || ('n:' || v_season_norm || '|' || v_num::text);
      else
        v_keys := v_keys || ('t:' || v_norm || '|' || coalesce(v_date::text, ''));
      end if;
      if v_ex.id is not null then
        v_keys := v_keys || ('id:' || v_ex.id::text);
      end if;
      if v_keys && v_seen then
        raise exception 'Esta fila repite un episodio que ya aparece antes en el archivo.';
      end if;

      if v_ex.id is not null then
        -- Actualizar: solo cambian las celdas que traen dato. Con número, la temporada
        -- es parte de lo que identifica al episodio y no se reescribe.
        -- El título solo se reescribe si el episodio se identificó por su número
        -- (si no, el título es justamente lo que lo identificó).
        if (v_num is not null and v_title is distinct from v_ex.work_title)
           or (v_date is not null and v_date is distinct from v_ex.air_date)
           or (v_num is null and v_season is not null and v_season is distinct from v_ex.season_label)
           or (v_juan is not null and v_juan is distinct from v_ex.juan_score)
           or (v_diego is not null and v_diego is distinct from v_ex.diego_score)
           or (v_pod is not null and v_pod is distinct from v_ex.podcast_score)
           or (v_genre is not null and v_genre is distinct from v_ex.genre)
           or (v_trait is not null and v_trait is distinct from v_ex.trait) then
          if not p_dry_run then
            update public.podcast_episodes
            set work_title = case when v_num is not null then v_title else work_title end,
                air_date = coalesce(v_date, air_date),
                season_label = case when v_num is not null then season_label else coalesce(v_season, season_label) end,
                juan_score = coalesce(v_juan, juan_score),
                diego_score = coalesce(v_diego, diego_score),
                podcast_score = coalesce(v_pod, podcast_score),
                genre = coalesce(v_genre, genre),
                trait = coalesce(v_trait, trait),
                updated_at = public.game_now()
            where id = v_ex.id;
          end if;
          v_updated := v_updated + 1;
        else
          v_unchanged := v_unchanged + 1;
        end if;
      else
        -- Nuevo. Se vincula a una carta solo si su nombre coincide con UNA.
        select count(*), (array_agg(c.id))[1] into v_cards, v_card
        from public.cards c
        where lower(regexp_replace(btrim(c.name), '\s+', ' ', 'g')) = v_norm;
        if v_cards <> 1 then
          v_card := null;
        end if;
        if not p_dry_run then
          insert into public.podcast_episodes
            (episode_number, work_title, air_date, season_label, juan_score, diego_score,
             podcast_score, genre, trait, card_id)
          values
            (v_num, v_title, v_date, v_season, v_juan, v_diego, v_pod, v_genre, v_trait, v_card)
          returning id into v_new_id;
          v_keys := v_keys || ('id:' || v_new_id::text);
        end if;
        v_new := v_new + 1;
        if v_card is not null then
          v_linked := v_linked + 1;
        end if;
      end if;

      -- Para detectar repetidas después, en simulacro y al aplicar por igual.
      v_seen := v_seen || v_keys;
      if v_num is not null then
        v_seen := v_seen || ('t:' || v_norm || '|' || coalesce(v_date::text, ''));
      end if;
    exception
      when raise_exception then
        v_errors := v_errors || jsonb_build_array(jsonb_build_object('row', v_row, 'message', sqlerrm));
      when invalid_text_representation or numeric_value_out_of_range or datetime_field_overflow
           or invalid_datetime_format or check_violation or unique_violation
           or string_data_right_truncation then
        v_errors := v_errors || jsonb_build_array(
          jsonb_build_object('row', v_row, 'message', 'Esta fila tiene datos con un formato que no se puede guardar.'));
    end;
  end loop;

  return jsonb_build_object(
    'applied', not p_dry_run,
    'new', v_new,
    'updated', v_updated,
    'unchanged', v_unchanged,
    'linked_cards', v_linked,
    'errors', v_errors
  );
end;
$$;

create or replace function public.admin_import_podcast_quotes(
  p_rows jsonb,
  p_dry_run boolean default true
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  r jsonb;
  v_row integer;
  v_title text;
  v_speaker text;
  v_text text;
  v_num integer;
  v_season text;
  v_norm_text text;
  v_matches integer;
  v_episode uuid;
  v_key text;
  v_seen text[] := '{}';
  v_new integer := 0;
  v_dups integer := 0;
  v_errors jsonb := '[]'::jsonb;
begin
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' then
    raise exception 'filas_invalidas';
  end if;
  if jsonb_array_length(p_rows) > 5000 then
    raise exception 'demasiadas_filas';
  end if;

  for r in select e.value from jsonb_array_elements(p_rows) e loop
    v_row := coalesce((r->>'row')::integer, 0);
    begin
      v_title := lower(regexp_replace(btrim(coalesce(r->>'work_title', '')), '\s+', ' ', 'g'));
      if v_title = '' then
        raise exception 'La obra está vacía.';
      end if;

      v_speaker := lower(btrim(coalesce(r->>'speaker', '')));
      if v_speaker not in ('juan', 'diego') then
        raise exception 'La columna «quien» tiene que decir juan o diego.';
      end if;

      v_text := btrim(coalesce(r->>'quote_text', ''));
      if v_text = '' then
        raise exception 'La frase está vacía.';
      end if;
      if char_length(v_text) > 280 then
        raise exception 'La frase tiene % caracteres y el máximo es 280.', char_length(v_text);
      end if;
      v_norm_text := lower(regexp_replace(v_text, '\s+', ' ', 'g'));

      -- Temporada y episodio son opcionales; si vienen, también tienen que coincidir.
      v_num := nullif(btrim(coalesce(r->>'episode_number', '')), '')::integer;
      v_season := nullif(lower(regexp_replace(btrim(coalesce(r->>'season_label', '')), '\s+', ' ', 'g')), '');

      select count(*), (array_agg(e.id))[1] into v_matches, v_episode
      from public.podcast_episodes e
      where lower(regexp_replace(btrim(e.work_title), '\s+', ' ', 'g')) = v_title
        and (v_season is null
             or lower(regexp_replace(btrim(coalesce(e.season_label, '')), '\s+', ' ', 'g')) = v_season)
        and (v_num is null or e.episode_number = v_num);
      if v_matches = 0 then
        raise exception 'Sin coincidencia: no hay un episodio cargado con esa obra%.',
          case when v_season is not null or v_num is not null then ' y esa temporada o ese episodio' else '' end;
      end if;
      if v_matches > 1 then
        if v_season is null and v_num is null then
          raise exception 'Obra ambigua: está en % episodios; agrega temporada y episodio.', v_matches;
        end if;
        raise exception 'Obra ambigua: con esa temporada o ese episodio sigue habiendo % episodios; agrega los dos.', v_matches;
      end if;

      v_key := v_episode::text || '|' || v_norm_text;
      if v_key = any (v_seen)
         or exists (
           select 1 from public.podcast_quotes q
           where q.episode_id = v_episode
             and lower(regexp_replace(btrim(q.quote_text), '\s+', ' ', 'g')) = v_norm_text
         ) then
        v_dups := v_dups + 1;
      else
        if not p_dry_run then
          insert into public.podcast_quotes (episode_id, speaker, quote_text)
          values (v_episode, v_speaker, v_text);
        end if;
        v_new := v_new + 1;
      end if;
      v_seen := v_seen || v_key;
    exception
      when raise_exception then
        v_errors := v_errors || jsonb_build_array(jsonb_build_object('row', v_row, 'message', sqlerrm));
      when invalid_text_representation or check_violation or unique_violation
           or string_data_right_truncation then
        v_errors := v_errors || jsonb_build_array(
          jsonb_build_object('row', v_row, 'message', 'Esta fila tiene datos con un formato que no se puede guardar.'));
    end;
  end loop;

  return jsonb_build_object(
    'applied', not p_dry_run,
    'new', v_new,
    'duplicates', v_dups,
    'errors', v_errors
  );
end;
$$;

revoke execute on function
  public.admin_import_podcast_episodes(jsonb, boolean), public.admin_import_podcast_quotes(jsonb, boolean),
  public.ensure_daily_round(date), public.daily_gen_which_first(date, uuid[]), public.daily_gen_quote_work(date, uuid[]),
  public.daily_gen_who_said(date, uuid[]), public.daily_gen_season_of_quote(date, uuid[])
  from public, anon, authenticated;
grant execute on function
  public.admin_import_podcast_episodes(jsonb, boolean), public.admin_import_podcast_quotes(jsonb, boolean),
  public.ensure_daily_round(date), public.daily_gen_which_first(date, uuid[]), public.daily_gen_quote_work(date, uuid[]),
  public.daily_gen_who_said(date, uuid[]), public.daily_gen_season_of_quote(date, uuid[])
  to service_role;

-- La columna de obra sin precisar y su ayuda (se pierde solo esa marca; las frases siguen
-- enlazadas a las filas a las que quedaron).
alter table public.podcast_quotes drop column if exists work_unspecified;
drop function if exists public.podcast_work_base_title(text);

-- Índice: si hay dos obras en un mismo episodio, esto falla y se deshace todo.
drop index if exists public.podcast_episodes_season_number_work_key;
create unique index if not exists podcast_episodes_season_number_key
  on public.podcast_episodes (
    lower(regexp_replace(btrim(coalesce(season_label, '')), '\s+', ' ', 'g')),
    episode_number
  )
  where episode_number is not null;

commit;
