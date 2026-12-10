-- ============================================================================
-- RETO DIARIO (2.6), PARTE 2: los 7 tipos de pregunta nuevos. Solo agrega
-- funciones (un generador por tipo) y reemplaza el despachador daily_generate para
-- que los conozca; no crea ni cambia tablas ni columnas, ni toca permisos de lo que
-- ya existía. ensure_daily_round NO cambia: ya sabe pedirle a daily_generate
-- cualquiera de los 14 tipos.
--
-- Todos con dos opciones y las mismas reglas de la parte 1 (datos suficientes, una
-- pregunta por episodio en la ronda, no repetir en 60 días y reutilizar lo menos
-- reciente si no queda nada, dato curioso con lo que exista, tiempos y orden por
-- dificultad). Las opciones de Juan y Diego van siempre en ese orden; las de obras o
-- géneros se barajan al azar.
--
--   compare_scores  (dif. 1)  «¿Cuál recibió mejor nota de {Juan o Diego}: {A} o {B}?»
--                              Dos episodios con notas del anfitrión a 1 punto o más.
--   which_first     (dif. 1)  «¿Cuál se comentó primero en el podcast: {A} o {B}?»
--                              Fechas a 30 días o más.
--   quote_work      (dif. 2)  «Esta frase, ¿es sobre {A} o sobre {B}?» con B de otro
--                              episodio y, si se puede, del mismo género que A.
--   date_threshold  (dif. 2)  «¿{obra} se comentó antes o después de {año}?» o, con
--                              número de episodio, «¿El episodio de {obra} es anterior
--                              al episodio {n}?».
--   genre_two       (dif. 1)  «¿{obra} es de {G1} o de {G2}?»
--   hosts_agree     (dif. 2)  «¿Juan y Diego se pusieron de acuerdo en {obra}?»
--                              (diferencia de 1 punto o menos), equilibrando Sí y No.
--   host_vs_podcast (dif. 2)  «¿{Juan o Diego} le dio más o menos nota que la nota del
--                              podcast a {obra}?»
--
-- Cambio respecto de lo pedido (para que no sorprenda): como la numeración de
-- episodios se reinicia en cada temporada, la variante de date_threshold con número
-- de episodio, cuando la obra tiene temporada, dice «el episodio {n} de la temporada
-- {t}»; así no es ambigua.
--
-- Hora: no usa now() ni game_now() (solo datos del podcast).
--
-- Rollback de esta parte: supabase/rollback/reto_diario_parte2_rollback.sql (deja la
-- parte 1 tal cual). El de todo: supabase/rollback/reto_diario_rollback.sql.
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- Ayuda: el dato curioso de dos episodios («Obra 3: Fue en … Obra 7: Fue en …»).
-- ----------------------------------------------------------------------------
create or replace function public.daily_pair_fact(p_a uuid, p_b uuid)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(concat_ws(' ',
    nullif(concat_ws(': ', public.daily_work_label(p_a), nullif(public.daily_episode_fact(p_a), '')), public.daily_work_label(p_a)),
    nullif(concat_ws(': ', public.daily_work_label(p_b), nullif(public.daily_episode_fact(p_b), '')), public.daily_work_label(p_b))), '');
$$;

-- ----------------------------------------------------------------------------
-- compare_scores (dificultad 1).
-- ----------------------------------------------------------------------------
create or replace function public.daily_gen_compare_scores(p_day date, p_used uuid[])
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  a record;
  b record;
  v_host text;
  v_try integer;
  v_tried uuid[];
  v_sa numeric;
  v_sb numeric;
  v_la text;
  v_lb text;
  v_swap boolean;
begin
  foreach v_host in array (case when random() < 0.5 then array['Juan', 'Diego'] else array['Diego', 'Juan'] end) loop
    v_tried := '{}';
    for v_try in 1..8 loop
      select e.*, (u.dist is not null) as reused into a
      from public.podcast_episodes e
      left join public.daily_episode_use(p_day) u on u.episode_id = e.id
      where e.id <> all (coalesce(p_used, '{}'::uuid[]) || v_tried)
        and (case when v_host = 'Juan' then e.juan_score else e.diego_score end) is not null
      order by (u.dist is not null), coalesce(u.dist, 0) desc, random()
      limit 1;
      exit when not found;
      v_tried := v_tried || a.id;
      v_sa := case when v_host = 'Juan' then a.juan_score else a.diego_score end;

      select e.*, (u.dist is not null) as reused into b
      from public.podcast_episodes e
      left join public.daily_episode_use(p_day) u on u.episode_id = e.id
      where e.id <> a.id and e.id <> all (coalesce(p_used, '{}'::uuid[]))
        and (case when v_host = 'Juan' then e.juan_score else e.diego_score end) is not null
        and abs((case when v_host = 'Juan' then e.juan_score else e.diego_score end) - v_sa) >= 1
      order by (u.dist is not null), coalesce(u.dist, 0) desc, random()
      limit 1;
      continue when not found;
      v_sb := case when v_host = 'Juan' then b.juan_score else b.diego_score end;

      v_la := public.daily_work_label(a.id);
      v_lb := public.daily_work_label(b.id);
      continue when v_la = v_lb;
      v_swap := random() < 0.5;
      -- El prompt nombra las obras en el mismo orden en que salen las opciones.
      return jsonb_build_object(
        'kind', 'compare_scores',
        'difficulty', 1,
        'prompt', '¿Cuál recibió mejor nota de ' || v_host || ': '
          || case when v_swap then v_lb || ' o ' || v_la else v_la || ' o ' || v_lb end || '?',
        'options', case when v_swap then jsonb_build_array(v_lb, v_la) else jsonb_build_array(v_la, v_lb) end,
        'correct_index', case when (v_sa > v_sb) <> v_swap then 0 else 1 end,
        'fact', public.daily_pair_fact(a.id, b.id),
        'source', jsonb_build_object('episodes', jsonb_build_array(a.id, b.id), 'quotes', '[]'::jsonb),
        'has_quote', false,
        'reused', (a.reused or b.reused));
    end loop;
  end loop;
  return null;
end;
$$;

-- ----------------------------------------------------------------------------
-- which_first (dificultad 1): fechas a 30 días o más.
-- ----------------------------------------------------------------------------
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

-- ----------------------------------------------------------------------------
-- quote_work (dificultad 2): la frase es de A; B es de otro episodio y, si se
-- puede, del mismo género.
-- ----------------------------------------------------------------------------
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

-- ----------------------------------------------------------------------------
-- date_threshold (dificultad 2): por año, o por número de episodio.
-- ----------------------------------------------------------------------------
create or replace function public.daily_gen_date_threshold(p_day date, p_used uuid[])
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  e record;
  v_s integer;
  v_variant text;
  v_year integer;
  v_y integer;
  v_k integer;
  v_n integer;
  v_prompt text;
  v_options jsonb;
  v_correct integer;
begin
  select e2.*, (u.dist is not null) as reused into e
  from public.podcast_episodes e2
  left join public.daily_episode_use(p_day) u on u.episode_id = e2.id
  where e2.id <> all (coalesce(p_used, '{}'::uuid[])) and (e2.air_date is not null or e2.episode_number is not null)
  order by (u.dist is not null), coalesce(u.dist, 0) desc, random()
  limit 1;
  if not found then
    return null;
  end if;
  v_s := public.daily_season_number(e.season_label);

  v_variant := case
    when e.air_date is null then 'episode'
    when e.episode_number is null then 'year'
    when random() < 0.5 then 'year'
    else 'episode' end;

  if v_variant = 'year' then
    v_year := extract(year from e.air_date)::integer;
    -- Un año cerca del real (2 de distancia como mucho).
    v_y := v_year + (array[-2, -1, 0, 1, 2])[1 + floor(random() * 5)::integer];
    v_prompt := '¿' || public.daily_work_label(e.id, false) || ' se comentó antes o después de ' || v_y || '?';
    v_options := jsonb_build_array('Antes de ' || v_y, 'En ' || v_y || ' o después');
    v_correct := case when v_year < v_y then 0 else 1 end;
  else
    v_k := e.episode_number;
    -- Un número cerca del real (5 de distancia como mucho), nunca menor que 1.
    select x into v_n from (select v_k + d as x from generate_series(-5, 5) d) s where x >= 1 order by random() limit 1;
    v_prompt := '¿El episodio de ' || public.daily_work_label(e.id, false) || ' es anterior al episodio ' || v_n
      || case when v_s is not null then ' de la temporada ' || v_s else '' end || '?';
    v_options := jsonb_build_array('Anterior', 'El ' || v_n || ' o posterior');
    v_correct := case when v_k < v_n then 0 else 1 end;
  end if;

  return jsonb_build_object(
    'kind', 'date_threshold',
    'difficulty', 2,
    'prompt', v_prompt,
    'options', v_options,
    'correct_index', v_correct,
    'fact', public.daily_episode_fact(e.id),
    'source', jsonb_build_object('episodes', jsonb_build_array(e.id), 'quotes', '[]'::jsonb),
    'has_quote', false,
    'reused', e.reused);
end;
$$;

-- ----------------------------------------------------------------------------
-- genre_two (dificultad 1).
-- ----------------------------------------------------------------------------
create or replace function public.daily_gen_genre_two(p_day date, p_used uuid[])
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  e record;
  v_other text;
  v_swap boolean;
begin
  select e2.*, (u.dist is not null) as reused into e
  from public.podcast_episodes e2
  left join public.daily_episode_use(p_day) u on u.episode_id = e2.id
  where e2.id <> all (coalesce(p_used, '{}'::uuid[])) and e2.genre is not null
    and exists (select 1 from public.podcast_episodes o where o.genre is not null and o.genre <> e2.genre)
  order by (u.dist is not null), coalesce(u.dist, 0) desc, random()
  limit 1;
  if not found then
    return null;
  end if;
  select o.genre into v_other
  from (select distinct genre from public.podcast_episodes where genre is not null and genre <> e.genre) o
  order by random() limit 1;
  v_swap := random() < 0.5;
  return jsonb_build_object(
    'kind', 'genre_two',
    'difficulty', 1,
    'prompt', '¿' || public.daily_work_label(e.id) || ' es de '
      || case when v_swap then v_other || ' o de ' || e.genre else e.genre || ' o de ' || v_other end || '?',
    'options', case when v_swap then jsonb_build_array(v_other, e.genre) else jsonb_build_array(e.genre, v_other) end,
    'correct_index', case when v_swap then 1 else 0 end,
    'fact', concat_ws(' ', nullif(public.daily_episode_fact(e.id), ''), 'Es de género ' || e.genre || '.'),
    'source', jsonb_build_object('episodes', jsonb_build_array(e.id), 'quotes', '[]'::jsonb),
    'has_quote', false,
    'reused', e.reused);
end;
$$;

-- ----------------------------------------------------------------------------
-- hosts_agree (dificultad 2): de acuerdo = diferencia de 1 punto o menos. Equilibra
-- Sí y No mirando las últimas 30 preguntas de este tipo.
-- ----------------------------------------------------------------------------
create or replace function public.daily_gen_hosts_agree(p_day date, p_used uuid[])
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  e record;
  v_yes integer;
  v_no integer;
  v_want_yes boolean;
  v_try integer;
begin
  select count(*) filter (where correct_index = 0), count(*) filter (where correct_index = 1)
    into v_yes, v_no
  from (select correct_index from public.daily_questions where kind = 'hosts_agree' order by day desc, position desc limit 30) s;
  v_want_yes := case when v_yes < v_no then true when v_yes > v_no then false else random() < 0.5 end;

  -- Si no hay datos para la respuesta que toca, se prueba con la otra.
  for v_try in 1..2 loop
    select e2.*, (u.dist is not null) as reused into e
    from public.podcast_episodes e2
    left join public.daily_episode_use(p_day) u on u.episode_id = e2.id
    where e2.id <> all (coalesce(p_used, '{}'::uuid[]))
      and e2.juan_score is not null and e2.diego_score is not null
      and (abs(e2.juan_score - e2.diego_score) <= 1) = v_want_yes
    order by (u.dist is not null), coalesce(u.dist, 0) desc, random()
    limit 1;
    exit when found;
    v_want_yes := not v_want_yes;
  end loop;
  if not found then
    return null;
  end if;
  return jsonb_build_object(
    'kind', 'hosts_agree',
    'difficulty', 2,
    'prompt', '¿Juan y Diego se pusieron de acuerdo en ' || public.daily_work_label(e.id) || '?',
    'options', jsonb_build_array('Sí', 'No'),
    'correct_index', case when abs(e.juan_score - e.diego_score) <= 1 then 0 else 1 end,
    'fact', public.daily_episode_fact(e.id),
    'source', jsonb_build_object('episodes', jsonb_build_array(e.id), 'quotes', '[]'::jsonb),
    'has_quote', false,
    'reused', e.reused);
end;
$$;

-- ----------------------------------------------------------------------------
-- host_vs_podcast (dificultad 2): solo cuando la nota del podcast difiere de la del
-- anfitrión.
-- ----------------------------------------------------------------------------
create or replace function public.daily_gen_host_vs_podcast(p_day date, p_used uuid[])
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  e record;
  v_host text;
  v_score numeric;
begin
  select e2.*, (u.dist is not null) as reused into e
  from public.podcast_episodes e2
  left join public.daily_episode_use(p_day) u on u.episode_id = e2.id
  where e2.id <> all (coalesce(p_used, '{}'::uuid[])) and e2.podcast_score is not null
    and ((e2.juan_score is not null and e2.juan_score <> e2.podcast_score)
         or (e2.diego_score is not null and e2.diego_score <> e2.podcast_score))
  order by (u.dist is not null), coalesce(u.dist, 0) desc, random()
  limit 1;
  if not found then
    return null;
  end if;
  v_host := case
    when e.juan_score is null or e.juan_score = e.podcast_score then 'Diego'
    when e.diego_score is null or e.diego_score = e.podcast_score then 'Juan'
    when random() < 0.5 then 'Juan'
    else 'Diego' end;
  v_score := case when v_host = 'Juan' then e.juan_score else e.diego_score end;
  return jsonb_build_object(
    'kind', 'host_vs_podcast',
    'difficulty', 2,
    'prompt', '¿' || v_host || ' le dio más o menos nota que la nota del podcast a ' || public.daily_work_label(e.id) || '?',
    'options', jsonb_build_array('Más', 'Menos'),
    'correct_index', case when v_score > e.podcast_score then 0 else 1 end,
    'fact', public.daily_episode_fact(e.id),
    'source', jsonb_build_object('episodes', jsonb_build_array(e.id), 'quotes', '[]'::jsonb),
    'has_quote', false,
    'reused', e.reused);
end;
$$;

-- ----------------------------------------------------------------------------
-- El despachador, ahora con los 14 tipos.
-- ----------------------------------------------------------------------------
create or replace function public.daily_generate(p_kind text, p_day date, p_used uuid[])
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  return case p_kind
    when 'true_false' then public.daily_gen_true_false(p_day, p_used)
    when 'who_said' then public.daily_gen_who_said(p_day, p_used)
    when 'who_scored_more' then public.daily_gen_who_scored(p_day, p_used, true)
    when 'who_scored_less' then public.daily_gen_who_scored(p_day, p_used, false)
    when 'score_threshold' then public.daily_gen_score_threshold(p_day, p_used)
    when 'season_of_work' then public.daily_gen_season_of_work(p_day, p_used)
    when 'season_of_quote' then public.daily_gen_season_of_quote(p_day, p_used)
    when 'compare_scores' then public.daily_gen_compare_scores(p_day, p_used)
    when 'which_first' then public.daily_gen_which_first(p_day, p_used)
    when 'quote_work' then public.daily_gen_quote_work(p_day, p_used)
    when 'date_threshold' then public.daily_gen_date_threshold(p_day, p_used)
    when 'genre_two' then public.daily_gen_genre_two(p_day, p_used)
    when 'hosts_agree' then public.daily_gen_hosts_agree(p_day, p_used)
    when 'host_vs_podcast' then public.daily_gen_host_vs_podcast(p_day, p_used)
    else null
  end;
end;
$$;

-- ----------------------------------------------------------------------------
-- Permisos: solo service_role.
-- ----------------------------------------------------------------------------
revoke execute on function
  public.daily_pair_fact(uuid, uuid), public.daily_gen_compare_scores(date, uuid[]),
  public.daily_gen_which_first(date, uuid[]), public.daily_gen_quote_work(date, uuid[]),
  public.daily_gen_date_threshold(date, uuid[]), public.daily_gen_genre_two(date, uuid[]),
  public.daily_gen_hosts_agree(date, uuid[]), public.daily_gen_host_vs_podcast(date, uuid[])
  from public, anon, authenticated;
grant execute on function
  public.daily_pair_fact(uuid, uuid), public.daily_gen_compare_scores(date, uuid[]),
  public.daily_gen_which_first(date, uuid[]), public.daily_gen_quote_work(date, uuid[]),
  public.daily_gen_date_threshold(date, uuid[]), public.daily_gen_genre_two(date, uuid[]),
  public.daily_gen_hosts_agree(date, uuid[]), public.daily_gen_host_vs_podcast(date, uuid[])
  to service_role;
revoke execute on function public.daily_generate(text, date, uuid[]) from public, anon, authenticated;
grant execute on function public.daily_generate(text, date, uuid[]) to service_role;

-- ----------------------------------------------------------------------------
-- Verificación: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  f text;
  k text;
  v_abierta text;
  v_res jsonb;
begin
  foreach f in array array[
    'public.daily_pair_fact(uuid, uuid)', 'public.daily_gen_compare_scores(date, uuid[])',
    'public.daily_gen_which_first(date, uuid[])', 'public.daily_gen_quote_work(date, uuid[])',
    'public.daily_gen_date_threshold(date, uuid[])', 'public.daily_gen_genre_two(date, uuid[])',
    'public.daily_gen_hosts_agree(date, uuid[])', 'public.daily_gen_host_vs_podcast(date, uuid[])',
    'public.daily_generate(text, date, uuid[])'] loop
    select p.oid::regprocedure::text into v_abierta
    from pg_proc p
    cross join lateral aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
    where p.oid = f::regprocedure and a.grantee = 0 and a.privilege_type = 'EXECUTE';
    if v_abierta is not null or has_function_privilege('anon', f, 'execute')
       or has_function_privilege('authenticated', f, 'execute')
       or not has_function_privilege('service_role', f, 'execute') then
      raise exception 'La función % tiene que ser ejecutable SOLO por service_role. Se deshace todo.', f;
    end if;
  end loop;

  -- Los 14 tipos corren sin errores (solo leen; con o sin datos, devuelven una
  -- pregunta o null).
  foreach k in array array['true_false', 'who_said', 'who_scored_more', 'who_scored_less', 'score_threshold',
    'season_of_work', 'season_of_quote', 'compare_scores', 'which_first', 'quote_work', 'date_threshold',
    'genre_two', 'hosts_agree', 'host_vs_podcast'] loop
    v_res := public.daily_generate(k, date '2099-01-01', '{}'::uuid[]);
    if v_res is not null and (v_res ->> 'kind' is distinct from k
        or jsonb_array_length(v_res -> 'options') <> 2
        or (v_res ->> 'correct_index')::integer not in (0, 1)) then
      raise exception 'El tipo % devolvió una pregunta mal armada. Se deshace todo.', k;
    end if;
  end loop;
  if public.daily_generate('tipo_que_no_existe', date '2099-01-01', '{}'::uuid[]) is not null then
    raise exception 'Un tipo desconocido tiene que dar null. Se deshace todo.';
  end if;
end
$verificar$;

-- Regla de CLAUDE.md: ninguna columna que apunte a usuarios sin ON DELETE
-- CASCADE ni SET NULL.
do $verificar_on_delete$
declare v_malas text;
begin
  select string_agg(c.conrelid::regclass::text || '.' || a.attname, ', ')
    into v_malas
  from pg_constraint c
  join pg_attribute a on a.attrelid = c.conrelid and a.attnum = any (c.conkey)
  where c.contype = 'f'
    and c.connamespace = 'public'::regnamespace
    and c.confrelid in ('auth.users'::regclass, 'public.profiles'::regclass)
    and c.confdeltype not in ('c', 'n');
  if v_malas is not null then
    raise exception 'Columnas que apuntan a usuarios sin ON DELETE CASCADE ni SET NULL: %. Decláralo en la migración (CASCADE si son datos del propio jugador, SET NULL si es historial compartido). Se deshace todo.', v_malas;
  end if;
end
$verificar_on_delete$;

commit;
