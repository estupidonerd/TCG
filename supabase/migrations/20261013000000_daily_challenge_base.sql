-- ============================================================================
-- RETO DIARIO (2.6), PARTE 1: base de datos, reloj por pregunta, entrega de
-- preguntas una a una, funciones del jugador y del admin, y los 7 primeros tipos
-- de pregunta. Todo es nuevo y se suma: cuatro tablas, seis columnas en
-- game_settings y las funciones de abajo. No renombra, elimina ni cambia el tipo
-- de nada existente, y NO toca redeem_code, open_pack_for_user ni
-- grant_cards_to_user.
--
-- Depende de 2.3 (grant_coins, game_now, game_day, next_game_day_start y los
-- motivos daily_correct y daily_perfect), de 2.4 (podcast_episodes y
-- podcast_quotes) y de 2.5 (la subpestaña Diario).
--
--   Tablas (RLS activado en todas):
--     daily_rounds           la ronda de un día: cuántas preguntas tiene.
--     daily_questions        las preguntas de cada día CON su respuesta correcta:
--                            sin acceso para jugadores.
--     daily_attempts         el intento de cada jugador en cada día. Cada jugador
--                            lee solo los suyos (no lleva respuestas correctas).
--     daily_question_reports preguntas reportadas por los jugadores (el sistema de
--                            feedback no cuadraba: ver más abajo). Solo service_role.
--
--   Para el jugador (EXECUTE a authenticated; usan auth.uid(), game_now() y
--   game_day(); nunca reciben el usuario ni el día como dato):
--     get_daily_round()                       estado del reto de hoy (sin texto de
--                                             preguntas no respondidas).
--     start_daily_question()                  entrega la pregunta actual y arranca su
--                                             reloj; recargar no lo reinicia.
--     answer_daily_question(p_position, p_choice)
--     get_my_daily_history(p_days)
--     report_daily_question(p_day, p_position, p_note)
--
--   Para el admin (EXECUTE solo service_role; se llaman desde Server Actions con
--   requireAdmin()):
--     admin_preview_daily_round(p_day), admin_regenerate_round(p_day),
--     admin_daily_stats(p_days), admin_list_question_reports()
--
--   Internas (EXECUTE solo service_role):
--     ensure_daily_round(p_day)  crea la ronda de un día (una sola, aunque entren
--                                dos jugadores a la vez).
--     daily_generate(...), daily_gen_* (un generador por tipo de pregunta),
--     daily_settle_attempt, daily_state_json y ayudas de formato y de historial.
--
-- Cambios respecto de lo pedido (para que no sorprendan):
--   * report_daily_question NO reutiliza la tabla feedback: su columna type solo
--     admite falla, sugerencia u otro (habría que cambiar una restricción
--     existente), su mensaje no puede ir vacío (la nota del reporte es opcional) y
--     no guarda día ni posición ni evita repetidos. Se crea daily_question_reports.
--   * Una pregunta vence a los seconds_limit segundos; el servidor acepta la
--     respuesta hasta 2 segundos después (margen por la conexión). Cerrar «por
--     tiempo» una pregunta también espera esos 2 segundos.
--   * answer_daily_question con p_choice = null solo vale cuando el tiempo ya se
--     acabó (así el navegador avisa «se acabó el tiempo»); si no, da error.
--   * current_position cuenta las preguntas ya resueltas: la actual es la
--     posición current_position + 1.
--   * true_false elige el anfitrión (Juan o Diego) al azar en las afirmaciones de
--     nota, y equilibra verdaderas y falsas mirando las últimas 30.
--   * Cuando una obra aparece en más de un episodio, los textos añaden la
--     temporada y el episodio para que no se confundan (sin dar la respuesta en
--     las preguntas que justamente preguntan la temporada).
--
-- Hora: usa game_now() (reloj de pruebas), nunca now().
--
-- Rollback: supabase/rollback/reto_diario_rollback.sql
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- Ajustes del reto en game_settings (ya tiene sus GRANT y su política de lectura).
-- ----------------------------------------------------------------------------
alter table public.game_settings
  add column daily_question_count integer not null default 3
    constraint game_settings_daily_question_count check (daily_question_count between 1 and 5),
  add column daily_coins_per_correct integer not null default 10
    constraint game_settings_daily_coins_per_correct check (daily_coins_per_correct between 0 and 10000),
  add column daily_perfect_bonus integer not null default 20
    constraint game_settings_daily_perfect_bonus check (daily_perfect_bonus between 0 and 10000),
  add column daily_seconds_per_question integer not null default 15
    constraint game_settings_daily_seconds_per_question check (daily_seconds_per_question between 0 and 300),
  add column daily_seconds_extra_long integer not null default 5
    constraint game_settings_daily_seconds_extra_long check (daily_seconds_extra_long between 0 and 120),
  add column daily_kind_weights jsonb not null
    default '{"true_false": 5, "who_said": 5, "who_scored_more": 5, "who_scored_less": 5, "score_threshold": 5, "season_of_work": 5, "season_of_quote": 5, "compare_scores": 5, "which_first": 5, "quote_work": 5, "date_threshold": 5, "genre_two": 5, "hosts_agree": 5, "host_vs_podcast": 5}'::jsonb
    constraint game_settings_daily_kind_weights
    check (
      jsonb_typeof(daily_kind_weights) = 'object'
      -- Las 14 claves, ninguna más (si faltara una, lo de abajo daría NULL y un CHECK
      -- deja pasar el NULL).
      and daily_kind_weights ?& array['true_false', 'who_said', 'who_scored_more', 'who_scored_less',
        'score_threshold', 'season_of_work', 'season_of_quote', 'compare_scores', 'which_first',
        'quote_work', 'date_threshold', 'genre_two', 'hosts_agree', 'host_vs_podcast']
      and jsonb_array_length(jsonb_path_query_array(daily_kind_weights, '$.keyvalue()')) = 14
      -- Cada peso es un entero de 0 a 10.
      and not jsonb_path_exists(
        daily_kind_weights,
        '$.* ? (@.type() != "number" || @ < 0 || @ > 10 || @ != @.floor())'
      )
    );

comment on column public.game_settings.daily_question_count is 'Preguntas del reto diario (1 a 5).';
comment on column public.game_settings.daily_coins_per_correct is 'Monedas por cada acierto del reto diario.';
comment on column public.game_settings.daily_perfect_bonus is 'Bono por acertar todas las preguntas del reto diario.';
comment on column public.game_settings.daily_seconds_per_question is 'Segundos por pregunta del reto diario (0 = sin límite).';
comment on column public.game_settings.daily_seconds_extra_long is 'Segundos extra para las preguntas largas (las que llevan una frase).';
comment on column public.game_settings.daily_kind_weights is
  'Peso de 0 a 10 de cada tipo de pregunta del reto diario (0 = apagado).';

-- ----------------------------------------------------------------------------
-- Tablas.
-- ----------------------------------------------------------------------------
create table public.daily_rounds (
  day date primary key,
  question_count integer not null check (question_count between 1 and 5),
  created_at timestamptz not null default public.game_now()
);

comment on table public.daily_rounds is 'La ronda del reto diario de un día. Sin acceso para jugadores.';

create table public.daily_questions (
  id uuid primary key default gen_random_uuid(),
  day date not null references public.daily_rounds (day) on delete cascade,
  position integer not null check (position >= 1),
  kind text not null check (kind in (
    'true_false', 'who_said', 'who_scored_more', 'who_scored_less', 'score_threshold',
    'season_of_work', 'season_of_quote', 'compare_scores', 'which_first', 'quote_work',
    'date_threshold', 'genre_two', 'hosts_agree', 'host_vs_podcast')),
  difficulty integer not null check (difficulty between 1 and 3),
  prompt text not null check (btrim(prompt) <> ''),
  options jsonb not null check (jsonb_typeof(options) = 'array' and jsonb_array_length(options) >= 2),
  correct_index integer not null check (correct_index >= 0),
  fact text not null default '',
  source jsonb not null default '{}'::jsonb,
  seconds_limit integer not null default 0 check (seconds_limit >= 0),
  unique (day, position),
  check (correct_index < jsonb_array_length(options))
);

comment on table public.daily_questions is
  'Preguntas del reto diario CON su respuesta correcta (correct_index). Sin acceso para jugadores: se entregan una a una por funciones. source = ids de episodio y de frase usados.';

create index idx_daily_questions_day on public.daily_questions (day);

create table public.daily_attempts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  day date not null references public.daily_rounds (day) on delete cascade,
  started_at timestamptz not null default public.game_now(),
  completed_at timestamptz,
  -- Preguntas ya resueltas (respondidas o falladas por tiempo): la actual es la
  -- posición current_position + 1.
  current_position integer not null default 0 check (current_position >= 0),
  -- Cuándo empezó el reloj de la pregunta actual (null = todavía no la empieza).
  question_started_at timestamptz,
  correct_count integer not null default 0 check (correct_count >= 0),
  coins_awarded integer not null default 0 check (coins_awarded >= 0),
  -- Una entrada por pregunta resuelta: position, choice (null si se acabó el
  -- tiempo), is_correct, timed_out, ms.
  answers jsonb not null default '[]'::jsonb check (jsonb_typeof(answers) = 'array'),
  unique (user_id, day)
);

comment on table public.daily_attempts is
  'Intento de cada jugador en el reto de cada día. Cada jugador lee solo los suyos.';

create index idx_daily_attempts_day on public.daily_attempts (day);

create table public.daily_question_reports (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  day date not null,
  position integer not null,
  note text check (note is null or char_length(note) <= 300),
  created_at timestamptz not null default public.game_now(),
  unique (user_id, day, position),
  foreign key (day, position) references public.daily_questions (day, position) on delete cascade
);

comment on table public.daily_question_reports is
  'Preguntas del reto diario reportadas por jugadores (solo las que ya respondieron). Solo service_role.';

-- ----------------------------------------------------------------------------
-- RLS + GRANTS. Los jugadores solo leen SUS intentos; daily_rounds y
-- daily_questions (con las respuestas) y los reportes no se leen directo.
-- ----------------------------------------------------------------------------
alter table public.daily_rounds enable row level security;
alter table public.daily_questions enable row level security;
alter table public.daily_attempts enable row level security;
alter table public.daily_question_reports enable row level security;

create policy daily_attempts_select_own
  on public.daily_attempts for select to authenticated using (user_id = auth.uid());

revoke all on table public.daily_rounds, public.daily_questions, public.daily_attempts,
  public.daily_question_reports from public, anon, authenticated;
grant all on table public.daily_rounds, public.daily_questions, public.daily_attempts,
  public.daily_question_reports to service_role;
grant select on table public.daily_attempts to authenticated;

-- ============================================================================
-- AYUDAS INTERNAS (formato e historial). Solo service_role.
-- ============================================================================

-- «Temporada 2» -> 2. Sin número (o menor que 1), null: esa obra se salta en los
-- tipos que necesitan temporada.
create or replace function public.daily_season_number(p_label text)
returns integer
language sql
immutable
set search_path = public
as $$
  select case when v >= 1 then v end
  from (select (regexp_match(coalesce(p_label, ''), '\d{1,4}'))[1]::integer as v) s;
$$;

-- 8.5 -> «8,5»; 7.0 -> «7».
create or replace function public.daily_fmt_score(p_score numeric)
returns text
language sql
immutable
set search_path = public
as $$
  select replace(trim_scale(p_score)::text, '.', ',');
$$;

-- 2024-05-01 -> «mayo de 2024».
create or replace function public.daily_month_year(p_date date)
returns text
language sql
immutable
set search_path = public
as $$
  select (array['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto',
                'septiembre', 'octubre', 'noviembre', 'diciembre'])[extract(month from p_date)::integer]
         || ' de ' || extract(year from p_date)::integer::text;
$$;

-- El nombre de la obra; si hay otro episodio con la misma obra, le añade la
-- temporada y el episodio (o la fecha) para que no se confunda. p_with_season =
-- false no pone la temporada (para las preguntas que justamente la preguntan).
create or replace function public.daily_work_label(p_episode_id uuid, p_with_season boolean default true)
returns text
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  e public.podcast_episodes;
  v_s integer;
  v_extra text;
begin
  select * into e from public.podcast_episodes where id = p_episode_id;
  if not found then
    return '';
  end if;
  if not exists (
    select 1 from public.podcast_episodes o
    where o.id <> e.id
      and lower(regexp_replace(btrim(o.work_title), '\s+', ' ', 'g')) = lower(regexp_replace(btrim(e.work_title), '\s+', ' ', 'g'))
  ) then
    return e.work_title;
  end if;
  v_s := public.daily_season_number(e.season_label);
  v_extra := concat_ws(', ',
    case when p_with_season and v_s is not null then 'temporada ' || v_s end,
    case when e.episode_number is not null then 'episodio ' || e.episode_number end);
  if v_extra = '' and e.air_date is not null then
    v_extra := 'de ' || public.daily_month_year(e.air_date);
  end if;
  return case when v_extra = '' then e.work_title else e.work_title || ' (' || v_extra || ')' end;
end;
$$;

-- El dato curioso con lo que exista: «Fue en el episodio 12, temporada 2, de mayo
-- de 2024. Juan le dio 8,5 y Diego 7. La nota del podcast fue 7,5.»
create or replace function public.daily_episode_fact(p_episode_id uuid)
returns text
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  e public.podcast_episodes;
  v_s integer;
  v_loc text;
  v_scores text;
  v_pod text;
begin
  select * into e from public.podcast_episodes where id = p_episode_id;
  if not found then
    return '';
  end if;
  v_s := public.daily_season_number(e.season_label);
  if e.episode_number is not null or v_s is not null then
    v_loc := 'Fue en ' || concat_ws(', ',
      case when e.episode_number is not null then 'el episodio ' || e.episode_number end,
      case when v_s is not null then 'temporada ' || v_s end,
      case when e.air_date is not null then 'de ' || public.daily_month_year(e.air_date) end) || '.';
  elsif e.air_date is not null then
    v_loc := 'Fue en ' || public.daily_month_year(e.air_date) || '.';
  end if;
  if e.juan_score is not null and e.diego_score is not null then
    v_scores := 'Juan le dio ' || public.daily_fmt_score(e.juan_score) || ' y Diego ' || public.daily_fmt_score(e.diego_score) || '.';
  elsif e.juan_score is not null then
    v_scores := 'Juan le dio ' || public.daily_fmt_score(e.juan_score) || '.';
  elsif e.diego_score is not null then
    v_scores := 'Diego le dio ' || public.daily_fmt_score(e.diego_score) || '.';
  end if;
  if e.podcast_score is not null then
    v_pod := 'La nota del podcast fue ' || public.daily_fmt_score(e.podcast_score) || '.';
  end if;
  return coalesce(concat_ws(' ', v_loc, v_scores, v_pod), '');
end;
$$;

-- Qué episodios se usaron cerca de p_day (60 días antes o después, sin contar el
-- propio día) y a cuántos días del más cercano. Sirve para no repetir.
create or replace function public.daily_episode_use(p_day date)
returns table (episode_id uuid, dist integer)
language sql
stable
security definer
set search_path = public
as $$
  select x.v::uuid, min(abs(q.day - p_day))::integer
  from public.daily_questions q,
       lateral jsonb_array_elements_text(coalesce(q.source -> 'episodes', '[]'::jsonb)) as x(v)
  where q.day between p_day - 60 and p_day + 60 and q.day <> p_day
  group by x.v;
$$;

create or replace function public.daily_quote_use(p_day date)
returns table (quote_id uuid, dist integer)
language sql
stable
security definer
set search_path = public
as $$
  select x.v::uuid, min(abs(q.day - p_day))::integer
  from public.daily_questions q,
       lateral jsonb_array_elements_text(coalesce(q.source -> 'quotes', '[]'::jsonb)) as x(v)
  where q.day between p_day - 60 and p_day + 60 and q.day <> p_day
  group by x.v;
$$;

-- ============================================================================
-- GENERADORES (uno por tipo). Cada uno recibe el día y los episodios que ya se
-- usaron en la ronda, y devuelve un jsonb con la pregunta (kind, difficulty,
-- prompt, options, correct_index, fact, source, has_quote), o null si no hay
-- datos suficientes. Eligen primero lo que no se ha usado en 60 días y, si no
-- queda, lo menos reciente. Solo service_role.
-- ============================================================================

-- who_scored_more / who_scored_less (dificultad 1).
create or replace function public.daily_gen_who_scored(p_day date, p_used uuid[], p_more boolean)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  e record;
begin
  select e2.*, (u.dist is not null) as reused into e
  from public.podcast_episodes e2
  left join public.daily_episode_use(p_day) u on u.episode_id = e2.id
  where e2.id <> all (coalesce(p_used, '{}'::uuid[]))
    and e2.juan_score is not null and e2.diego_score is not null
    and abs(e2.juan_score - e2.diego_score) >= 1
  order by (u.dist is not null), coalesce(u.dist, 0) desc, random()
  limit 1;
  if not found then
    return null;
  end if;
  return jsonb_build_object(
    'kind', case when p_more then 'who_scored_more' else 'who_scored_less' end,
    'difficulty', 1,
    'prompt', '¿Quién le dio ' || case when p_more then 'más' else 'menos' end || ' nota a ' || public.daily_work_label(e.id) || '?',
    'options', jsonb_build_array('Juan', 'Diego'),
    'correct_index', case when (e.juan_score > e.diego_score) = p_more then 0 else 1 end,
    'fact', public.daily_episode_fact(e.id),
    'source', jsonb_build_object('episodes', jsonb_build_array(e.id), 'quotes', '[]'::jsonb),
    'has_quote', false,
    'reused', e.reused);
end;
$$;

-- who_said (dificultad 2): una frase activa; «¿Quién dijo esto?».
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

-- score_threshold (dificultad 3): «Menos de X» o «Más de X», con X entero distinto
-- de la nota real y a entre 0,5 y 2 puntos de ella, por arriba o por abajo.
create or replace function public.daily_gen_score_threshold(p_day date, p_used uuid[])
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  e record;
  v_host text;
  v_score numeric;
  v_above integer[];
  v_below integer[];
  v_pool integer[];
  v_x integer;
begin
  select e2.*, (u.dist is not null) as reused into e
  from public.podcast_episodes e2
  left join public.daily_episode_use(p_day) u on u.episode_id = e2.id
  where e2.id <> all (coalesce(p_used, '{}'::uuid[]))
    and (e2.juan_score is not null or e2.diego_score is not null)
  order by (u.dist is not null), coalesce(u.dist, 0) desc, random()
  limit 1;
  if not found then
    return null;
  end if;
  v_host := case
    when e.juan_score is null then 'Diego'
    when e.diego_score is null then 'Juan'
    when random() < 0.5 then 'Juan'
    else 'Diego' end;
  v_score := case when v_host = 'Juan' then e.juan_score else e.diego_score end;

  v_above := array(select g from generate_series(0, 10) g where g - v_score between 0.5 and 2);
  v_below := array(select g from generate_series(0, 10) g where v_score - g between 0.5 and 2);
  -- A veces por arriba y a veces por abajo de la nota real.
  if cardinality(v_above) > 0 and (cardinality(v_below) = 0 or random() < 0.5) then
    v_pool := v_above;
  else
    v_pool := v_below;
  end if;
  if cardinality(v_pool) = 0 then
    return null;
  end if;
  v_x := v_pool[1 + floor(random() * cardinality(v_pool))::integer];

  return jsonb_build_object(
    'kind', 'score_threshold',
    'difficulty', 3,
    'prompt', '¿Qué nota le dio ' || v_host || ' a ' || public.daily_work_label(e.id) || '?',
    'options', jsonb_build_array('Menos de ' || v_x, 'Más de ' || v_x),
    'correct_index', case when v_score < v_x then 0 else 1 end,
    'fact', public.daily_episode_fact(e.id),
    'source', jsonb_build_object('episodes', jsonb_build_array(e.id), 'quotes', '[]'::jsonb),
    'has_quote', false,
    'reused', e.reused);
end;
$$;

-- season_of_work (dificultad 2): «Antes de la temporada N» o «De la temporada N en
-- adelante», con N cerca de la real (hasta 3 de distancia).
create or replace function public.daily_gen_season_of_work(p_day date, p_used uuid[])
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  e record;
  v_s integer;
  v_ds integer[];
  v_n integer;
begin
  select e2.*, (u.dist is not null) as reused into e
  from public.podcast_episodes e2
  left join public.daily_episode_use(p_day) u on u.episode_id = e2.id
  where e2.id <> all (coalesce(p_used, '{}'::uuid[]))
    and public.daily_season_number(e2.season_label) is not null
  order by (u.dist is not null), coalesce(u.dist, 0) desc, random()
  limit 1;
  if not found then
    return null;
  end if;
  v_s := public.daily_season_number(e.season_label);
  v_ds := array(select d from generate_series(-3, 3) d where v_s + d >= 1);
  v_n := v_s + v_ds[1 + floor(random() * cardinality(v_ds))::integer];
  return jsonb_build_object(
    'kind', 'season_of_work',
    'difficulty', 2,
    'prompt', '¿De qué temporada es ' || public.daily_work_label(e.id, false) || '?',
    'options', jsonb_build_array('Antes de la temporada ' || v_n, 'De la temporada ' || v_n || ' en adelante'),
    'correct_index', case when v_s < v_n then 0 else 1 end,
    'fact', public.daily_episode_fact(e.id),
    'source', jsonb_build_object('episodes', jsonb_build_array(e.id), 'quotes', '[]'::jsonb),
    'has_quote', false,
    'reused', e.reused);
end;
$$;

-- season_of_quote (dificultad 3): igual, sobre una frase, con N a 1 de distancia
-- como mucho.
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

-- true_false (dificultad 1): afirmaciones con datos reales, la mitad verdaderas y
-- la mitad falsas (equilibra mirando las últimas 30).
create or replace function public.daily_gen_true_false(p_day date, p_used uuid[])
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  e record;
  v_s integer;
  v_trues integer;
  v_falses integer;
  v_want_true boolean;
  v_templates text[];
  v_t text;
  v_try integer;
  v_host text;
  v_score numeric;
  v_shown numeric;
  v_genre text;
  v_season integer;
  v_prompt text;
  v_fact text;
begin
  select e2.*, (u.dist is not null) as reused into e
  from public.podcast_episodes e2
  left join public.daily_episode_use(p_day) u on u.episode_id = e2.id
  where e2.id <> all (coalesce(p_used, '{}'::uuid[]))
    and (e2.juan_score is not null or e2.diego_score is not null or e2.genre is not null
         or public.daily_season_number(e2.season_label) is not null)
  order by (u.dist is not null), coalesce(u.dist, 0) desc, random()
  limit 1;
  if not found then
    return null;
  end if;
  v_s := public.daily_season_number(e.season_label);

  select count(*) filter (where correct_index = 0), count(*) filter (where correct_index = 1)
    into v_trues, v_falses
  from (select correct_index from public.daily_questions where kind = 'true_false' order by day desc, position desc limit 30) s;
  v_want_true := case when v_trues < v_falses then true when v_trues > v_falses then false else random() < 0.5 end;

  -- Plantillas que tienen datos para lo que se quiere (verdadera o falsa); una
  -- falsa de género necesita que exista otro género.
  for v_try in 1..2 loop
    v_templates := '{}';
    if e.juan_score is not null or e.diego_score is not null then
      v_templates := array_append(v_templates, 'score');
    end if;
    if e.genre is not null and (
         v_want_true
         or exists (select 1 from public.podcast_episodes o where o.genre is not null and o.genre <> e.genre)) then
      v_templates := array_append(v_templates, 'genre');
    end if;
    if v_s is not null then
      v_templates := array_append(v_templates, 'season');
    end if;
    exit when cardinality(v_templates) > 0;
    v_want_true := not v_want_true;
  end loop;
  if cardinality(v_templates) = 0 then
    return null;
  end if;
  v_t := v_templates[1 + floor(random() * cardinality(v_templates))::integer];

  if v_t = 'score' then
    v_host := case
      when e.juan_score is null then 'Diego'
      when e.diego_score is null then 'Juan'
      when random() < 0.5 then 'Juan'
      else 'Diego' end;
    v_score := case when v_host = 'Juan' then e.juan_score else e.diego_score end;
    if v_want_true then
      v_shown := v_score;
    else
      -- Otro valor entre 0 y 10, a 1,5 puntos o más del real.
      select x.v into v_shown
      from (select g.i / 2.0 as v from generate_series(0, 20) g(i)) x
      where abs(x.v - v_score) >= 1.5
      order by random() limit 1;
    end if;
    v_prompt := v_host || ' le dio a ' || public.daily_work_label(e.id) || ' un ' || public.daily_fmt_score(v_shown) || '.';
    v_fact := public.daily_episode_fact(e.id);
  elsif v_t = 'genre' then
    if v_want_true then
      v_genre := e.genre;
    else
      select o.genre into v_genre
      from (select distinct genre from public.podcast_episodes where genre is not null and genre <> e.genre) o
      order by random() limit 1;
    end if;
    v_prompt := public.daily_work_label(e.id) || ' es de género ' || v_genre || '.';
    v_fact := concat_ws(' ', nullif(public.daily_episode_fact(e.id), ''), 'Es de género ' || e.genre || '.');
  else
    if v_want_true then
      v_season := v_s;
    else
      select x.n into v_season
      from (select v_s + d as n from unnest(array[-2, -1, 1, 2]) d) x
      where x.n >= 1
      order by random() limit 1;
    end if;
    v_prompt := public.daily_work_label(e.id, false) || ' se comentó en la temporada ' || v_season || '.';
    v_fact := public.daily_episode_fact(e.id);
  end if;

  return jsonb_build_object(
    'kind', 'true_false',
    'difficulty', 1,
    'prompt', v_prompt,
    'options', jsonb_build_array('Verdadero', 'Falso'),
    'correct_index', case when v_want_true then 0 else 1 end,
    'fact', coalesce(v_fact, ''),
    'source', jsonb_build_object('episodes', jsonb_build_array(e.id), 'quotes', '[]'::jsonb),
    'has_quote', false,
    'reused', e.reused);
end;
$$;

-- El despachador: un tipo -> su generador. La parte 2 le suma los otros 7 tipos;
-- mientras no existan, un tipo desconocido devuelve null («sin datos»).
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
    else null
  end;
end;
$$;

-- ============================================================================
-- ensure_daily_round(p_day): crea la ronda de ese día si no existe. Con un
-- candado por día, dos jugadores que entran a la vez no generan dos rondas. Si no
-- se puede armar ninguna pregunta, no falla: devuelve exists = false.
-- ============================================================================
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

-- ============================================================================
-- INTERNAS DEL INTENTO: cerrar por tiempo y armar el estado. Solo service_role.
-- ============================================================================

-- Si la pregunta actual ya empezó y su plazo venció (seconds_limit + 2 segundos de
-- margen), la registra como fallada por tiempo, sin monedas. Devuelve lo que cerró
-- (o null si no había nada que cerrar). Bloquea la fila del intento.
create or replace function public.daily_settle_attempt(p_user uuid, p_day date)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  a public.daily_attempts;
  q public.daily_questions;
  v_now timestamptz := public.game_now();
  v_total integer;
  v_done boolean;
begin
  select * into a from public.daily_attempts where user_id = p_user and day = p_day for update;
  if not found or a.completed_at is not null or a.question_started_at is null then
    return null;
  end if;
  select * into q from public.daily_questions where day = p_day and position = a.current_position + 1;
  if not found or q.seconds_limit = 0
     or v_now <= a.question_started_at + make_interval(secs => q.seconds_limit + 2) then
    return null;
  end if;

  select question_count into v_total from public.daily_rounds where day = p_day;
  v_done := a.current_position + 1 >= v_total;
  update public.daily_attempts
  set answers = answers || jsonb_build_array(jsonb_build_object(
        'position', q.position, 'choice', null, 'is_correct', false, 'timed_out', true,
        'ms', q.seconds_limit * 1000)),
      current_position = current_position + 1,
      question_started_at = null,
      completed_at = case when v_done then v_now end
  where id = a.id;

  return jsonb_build_object(
    'position', q.position, 'prompt', q.prompt, 'options', q.options,
    'correct_index', q.correct_index, 'fact', q.fact,
    'timed_out', true, 'completed', v_done);
end;
$$;

-- El estado del reto de un jugador en un día (solo lee). Para las preguntas ya
-- resueltas trae todo (texto, opciones, elección, correcta y dato curioso); de las
-- demás, NADA: ni texto ni respuesta.
create or replace function public.daily_state_json(p_user uuid, p_day date)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_total integer;
  a public.daily_attempts;
  v_answered jsonb;
  v_completed boolean;
  v_limit integer;
  v_next timestamptz := public.next_game_day_start(public.game_now());
begin
  select question_count into v_total from public.daily_rounds where day = p_day;
  if not found then
    return jsonb_build_object('status', 'no_round', 'day', p_day, 'next_day_at', v_next);
  end if;
  select * into a from public.daily_attempts where user_id = p_user and day = p_day;
  if not found then
    return jsonb_build_object(
      'status', 'not_started', 'day', p_day, 'question_count', v_total,
      'current_position', 1, 'current_started', false, 'seconds_left', null,
      'answered', '[]'::jsonb, 'correct_count', 0, 'coins_awarded', 0, 'perfect', false,
      'next_day_at', v_next);
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
      'position', q.position, 'prompt', q.prompt, 'options', q.options,
      'choice', ans -> 'choice', 'correct_index', q.correct_index,
      'is_correct', (ans ->> 'is_correct')::boolean, 'timed_out', (ans ->> 'timed_out')::boolean,
      'fact', q.fact, 'ms', ans -> 'ms') order by q.position), '[]'::jsonb)
    into v_answered
  from jsonb_array_elements(a.answers) ans
  join public.daily_questions q on q.day = a.day and q.position = (ans ->> 'position')::integer;

  v_completed := a.completed_at is not null;
  if not v_completed and a.question_started_at is not null then
    select seconds_limit into v_limit from public.daily_questions
    where day = p_day and position = a.current_position + 1;
  end if;

  return jsonb_build_object(
    'status', case when v_completed then 'completed' else 'in_progress' end,
    'day', p_day,
    'question_count', v_total,
    'current_position', case when v_completed then null else a.current_position + 1 end,
    'current_started', (not v_completed and a.question_started_at is not null),
    'seconds_left', case when not v_completed and a.question_started_at is not null and coalesce(v_limit, 0) > 0
      then round(greatest(0, v_limit - extract(epoch from (public.game_now() - a.question_started_at)))::numeric, 2) end,
    'answered', v_answered,
    'correct_count', a.correct_count,
    'coins_awarded', a.coins_awarded,
    'perfect', (v_completed and a.correct_count = v_total),
    'next_day_at', v_next);
end;
$$;

-- ============================================================================
-- FUNCIONES DEL JUGADOR
-- ============================================================================

-- El estado del reto de hoy. Crea la ronda si falta y cierra por tiempo la
-- pregunta empezada cuyo plazo venció. NUNCA trae el texto de una pregunta no
-- respondida ni su respuesta.
create or replace function public.get_daily_round()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_today date := public.game_day(public.game_now());
begin
  if v_user is null then
    raise exception 'sin_sesion';
  end if;
  perform public.ensure_daily_round(v_today);
  perform public.daily_settle_attempt(v_user, v_today);
  return public.daily_state_json(v_user, v_today);
end;
$$;

-- Entrega la pregunta actual y arranca su reloj. Idempotente: si ya había
-- empezado, devuelve la misma con los segundos que quedan (recargar no reinicia el
-- reloj). Si su plazo ya venció, la registra como fallada por tiempo y devuelve
-- status = expired (con lo que cerró y el estado siguiente).
create or replace function public.start_daily_question()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_now timestamptz := public.game_now();
  v_today date := public.game_day(public.game_now());
  v_ens jsonb;
  v_closed jsonb;
  a public.daily_attempts;
  q public.daily_questions;
  v_total integer;
begin
  if v_user is null then
    raise exception 'sin_sesion';
  end if;
  v_ens := public.ensure_daily_round(v_today);
  if not (v_ens ->> 'exists')::boolean then
    return public.daily_state_json(v_user, v_today);
  end if;

  insert into public.daily_attempts (user_id, day) values (v_user, v_today)
  on conflict (user_id, day) do nothing;
  v_closed := public.daily_settle_attempt(v_user, v_today);
  select * into a from public.daily_attempts where user_id = v_user and day = v_today for update;

  if v_closed is not null then
    return jsonb_build_object('status', 'expired', 'closed', v_closed,
      'state', public.daily_state_json(v_user, v_today));
  end if;
  if a.completed_at is not null then
    return jsonb_build_object('status', 'completed', 'state', public.daily_state_json(v_user, v_today));
  end if;

  select question_count into v_total from public.daily_rounds where day = v_today;
  select * into q from public.daily_questions where day = v_today and position = a.current_position + 1;
  if a.question_started_at is null then
    update public.daily_attempts set question_started_at = v_now where id = a.id
    returning * into a;
  end if;

  return jsonb_build_object(
    'status', 'question',
    'day', v_today,
    'position', q.position,
    'total', v_total,
    'prompt', q.prompt,
    'options', q.options,
    'seconds_total', q.seconds_limit,
    'seconds_left', case when q.seconds_limit > 0
      then round(greatest(0, q.seconds_limit - extract(epoch from (v_now - a.question_started_at)))::numeric, 2) end);
end;
$$;

-- Responde la pregunta actual. Errores: sin_sesion, sin_intento, ronda_completada,
-- pregunta_no_actual (ya respondida o no es la actual), pregunta_no_empezada,
-- opcion_invalida, tiempo_no_vencido (p_choice null antes de que se acabe el tiempo).
create or replace function public.answer_daily_question(p_position integer, p_choice integer)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_now timestamptz := public.game_now();
  v_today date := public.game_day(public.game_now());
  a public.daily_attempts;
  q public.daily_questions;
  v_total integer;
  v_elapsed numeric;
  v_timed_out boolean := false;
  v_correct boolean := false;
  v_coins integer := 0;
  v_per integer;
  v_bonus integer;
  v_done boolean;
  v_new_correct integer;
  v_perfect boolean := false;
  v_ms integer;
begin
  if v_user is null then
    raise exception 'sin_sesion';
  end if;
  select * into a from public.daily_attempts where user_id = v_user and day = v_today for update;
  if not found then
    raise exception 'sin_intento';
  end if;
  if a.completed_at is not null then
    raise exception 'ronda_completada';
  end if;
  if p_position is null or p_position <> a.current_position + 1 then
    raise exception 'pregunta_no_actual';
  end if;
  if a.question_started_at is null then
    raise exception 'pregunta_no_empezada';
  end if;
  select * into q from public.daily_questions where day = v_today and position = p_position;
  select question_count into v_total from public.daily_rounds where day = v_today;
  if p_choice is not null and (p_choice < 0 or p_choice >= jsonb_array_length(q.options)) then
    raise exception 'opcion_invalida';
  end if;

  v_elapsed := extract(epoch from (v_now - a.question_started_at));
  if q.seconds_limit > 0 and v_elapsed > q.seconds_limit + 2 then
    v_timed_out := true;
  elsif p_choice is null then
    -- «Se acabó el tiempo» solo vale cuando de verdad se acabó.
    if q.seconds_limit > 0 and v_elapsed >= q.seconds_limit then
      v_timed_out := true;
    elsif q.seconds_limit > 0 then
      raise exception 'tiempo_no_vencido';
    else
      raise exception 'opcion_invalida';
    end if;
  end if;
  v_correct := (not v_timed_out) and p_choice = q.correct_index;
  v_ms := case when v_timed_out then q.seconds_limit * 1000 else round(v_elapsed * 1000)::integer end;

  select daily_coins_per_correct, daily_perfect_bonus into v_per, v_bonus
  from public.game_settings where id = true;
  if v_correct and v_per > 0 then
    perform public.grant_coins(v_user, v_per, 'daily_correct', 'daily', v_today::text || ':' || p_position,
      'daily:' || v_today::text || ':' || p_position);
    v_coins := v_per;
  end if;

  v_done := p_position >= v_total;
  v_new_correct := a.correct_count + case when v_correct then 1 else 0 end;
  if v_done and v_new_correct = v_total then
    v_perfect := true;
    if v_bonus > 0 then
      perform public.grant_coins(v_user, v_bonus, 'daily_perfect', 'daily', v_today::text,
        'daily_perfect:' || v_today::text);
      v_coins := v_coins + v_bonus;
    end if;
  end if;

  update public.daily_attempts
  set answers = answers || jsonb_build_array(jsonb_build_object(
        'position', p_position, 'choice', case when v_timed_out then null else p_choice end,
        'is_correct', v_correct, 'timed_out', v_timed_out, 'ms', v_ms)),
      current_position = current_position + 1,
      question_started_at = null,
      correct_count = v_new_correct,
      coins_awarded = coins_awarded + v_coins,
      completed_at = case when v_done then v_now end
  where id = a.id;

  return jsonb_build_object(
    'is_correct', v_correct,
    'timed_out', v_timed_out,
    'correct_index', q.correct_index,
    'fact', q.fact,
    'coins_earned', v_coins,
    'completed', v_done,
    'perfect', v_perfect,
    'correct_count', v_new_correct,
    'question_count', v_total,
    'coins_total', a.coins_awarded + v_coins);
end;
$$;

-- Los días recientes del jugador: si completó y cuántos aciertos hizo.
create or replace function public.get_my_daily_history(p_days integer default 60)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_today date := public.game_day(public.game_now());
  v_days integer := least(greatest(coalesce(p_days, 60), 1), 365);
begin
  if v_user is null then
    raise exception 'sin_sesion';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'day', a.day, 'completed', a.completed_at is not null, 'correct_count', a.correct_count,
      'question_count', r.question_count, 'coins_awarded', a.coins_awarded) order by a.day desc)
    from public.daily_attempts a
    join public.daily_rounds r on r.day = a.day
    where a.user_id = v_user and a.day > v_today - v_days and a.day <= v_today
  ), '[]'::jsonb);
end;
$$;

-- Reporta una pregunta que el jugador YA respondió. Errores: sin_sesion,
-- nota_muy_larga, pregunta_no_respondida. Repetir el mismo reporte no hace nada.
create or replace function public.report_daily_question(p_day date, p_position integer, p_note text default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  v_rows integer;
begin
  if v_user is null then
    raise exception 'sin_sesion';
  end if;
  if v_note is not null and char_length(v_note) > 300 then
    raise exception 'nota_muy_larga';
  end if;
  if p_day is null or p_position is null or not exists (
    select 1 from public.daily_attempts a, jsonb_array_elements(a.answers) x
    where a.user_id = v_user and a.day = p_day and (x ->> 'position')::integer = p_position
  ) then
    raise exception 'pregunta_no_respondida';
  end if;
  insert into public.daily_question_reports (user_id, day, position, note)
  values (v_user, p_day, p_position, v_note)
  on conflict (user_id, day, position) do nothing;
  get diagnostics v_rows = row_count;
  return jsonb_build_object('ok', true, 'already', v_rows = 0);
end;
$$;

-- ============================================================================
-- FUNCIONES DEL ADMIN (solo service_role; se llaman desde Server Actions con
-- requireAdmin())
-- ============================================================================

-- Las preguntas de un día CON sus respuestas, tipo y dificultad. Solo lee: si el
-- día no tiene ronda, devuelve exists = false (se genera con admin_regenerate_round
-- o cuando entre el primer jugador).
create or replace function public.admin_preview_daily_round(p_day date)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_count integer;
begin
  select question_count into v_count from public.daily_rounds where day = p_day;
  if not found then
    return jsonb_build_object('exists', false, 'day', p_day);
  end if;
  return jsonb_build_object(
    'exists', true,
    'day', p_day,
    'question_count', v_count,
    'attempts', (select count(*) from public.daily_attempts where day = p_day),
    'questions', coalesce((
      select jsonb_agg(jsonb_build_object(
        'position', q.position, 'kind', q.kind, 'difficulty', q.difficulty, 'prompt', q.prompt,
        'options', q.options, 'correct_index', q.correct_index, 'fact', q.fact, 'source', q.source,
        'seconds_limit', q.seconds_limit) order by q.position)
      from public.daily_questions q where q.day = p_day), '[]'::jsonb));
end;
$$;

-- Vuelve a armar la ronda de hoy (o de uno de los próximos 30 días), pero solo si
-- nadie la ha empezado. Errores: dia_no_permitido, ronda_ya_empezada.
create or replace function public.admin_regenerate_round(p_day date)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_today date := public.game_day(public.game_now());
begin
  if p_day is null or p_day < v_today or p_day > v_today + 30 then
    raise exception 'dia_no_permitido';
  end if;
  -- El mismo candado que usa ensure_daily_round: nadie genera ni empieza a la vez.
  perform pg_advisory_xact_lock(hashtextextended('daily_round:' || p_day::text, 0));
  if exists (select 1 from public.daily_attempts where day = p_day) then
    raise exception 'ronda_ya_empezada';
  end if;
  delete from public.daily_rounds where day = p_day;
  return public.ensure_daily_round(p_day);
end;
$$;

-- Números de los últimos p_days días: por día (empezados, completados, promedio de
-- aciertos de los completados y preguntas falladas por tiempo) y por tipo (cuántas
-- se respondieron, aciertos, tiempos y tasa de acierto).
create or replace function public.admin_daily_stats(p_days integer default 14)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_today date := public.game_day(public.game_now());
  v_days integer := least(greatest(coalesce(p_days, 14), 1), 365);
  v_from date;
begin
  v_from := v_today - (v_days - 1);
  return jsonb_build_object(
    'days', coalesce((
      select jsonb_agg(jsonb_build_object(
        'day', d.day,
        'started', coalesce(s.started, 0),
        'completed', coalesce(s.completed, 0),
        'avg_correct', s.avg_correct,
        'timed_out', coalesce(s.timed_out, 0)) order by d.day desc)
      from (select g::date as day from generate_series(v_from::timestamp, v_today::timestamp, interval '1 day') g) d
      left join (
        select a.day,
               count(*) as started,
               count(*) filter (where a.completed_at is not null) as completed,
               round(avg(a.correct_count) filter (where a.completed_at is not null), 2) as avg_correct,
               coalesce(sum((select count(*) from jsonb_array_elements(a.answers) x
                             where (x ->> 'timed_out')::boolean)), 0) as timed_out
        from public.daily_attempts a
        where a.day between v_from and v_today
        group by a.day
      ) s on s.day = d.day), '[]'::jsonb),
    'by_kind', coalesce((
      select jsonb_agg(jsonb_build_object(
        'kind', k.kind, 'answered', k.answered, 'correct', k.correct, 'timed_out', k.timed_out,
        'rate', case when k.answered > 0 then round(k.correct::numeric / k.answered, 3) end) order by k.kind)
      from (
        select q.kind,
               count(*) as answered,
               count(*) filter (where (x ->> 'is_correct')::boolean) as correct,
               count(*) filter (where (x ->> 'timed_out')::boolean) as timed_out
        from public.daily_attempts a
        cross join lateral jsonb_array_elements(a.answers) x
        join public.daily_questions q on q.day = a.day and q.position = (x ->> 'position')::integer
        where a.day between v_from and v_today
        group by q.kind
      ) k), '[]'::jsonb));
end;
$$;

-- Las preguntas reportadas (las 200 más recientes), con la pregunta y su respuesta.
create or replace function public.admin_list_question_reports()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', r.id, 'day', r.day, 'position', r.position, 'note', r.note, 'created_at', r.created_at,
    'user_id', r.user_id, 'player', p.display_name, 'kind', q.kind, 'prompt', q.prompt,
    'options', q.options, 'correct_index', q.correct_index, 'fact', q.fact, 'source', q.source)
    order by r.created_at desc), '[]'::jsonb)
  from (select * from public.daily_question_reports order by created_at desc limit 200) r
  join public.daily_questions q on q.day = r.day and q.position = r.position
  left join public.profiles p on p.id = r.user_id;
$$;

-- ============================================================================
-- PERMISOS DE LAS FUNCIONES: nada para PUBLIC ni anon; las del jugador a
-- authenticated (y service_role); todas las demás solo a service_role.
-- ============================================================================
revoke execute on function
  public.daily_season_number(text), public.daily_fmt_score(numeric), public.daily_month_year(date),
  public.daily_work_label(uuid, boolean), public.daily_episode_fact(uuid),
  public.daily_episode_use(date), public.daily_quote_use(date),
  public.daily_gen_who_scored(date, uuid[], boolean), public.daily_gen_who_said(date, uuid[]),
  public.daily_gen_score_threshold(date, uuid[]), public.daily_gen_season_of_work(date, uuid[]),
  public.daily_gen_season_of_quote(date, uuid[]), public.daily_gen_true_false(date, uuid[]),
  public.daily_generate(text, date, uuid[]), public.ensure_daily_round(date),
  public.daily_settle_attempt(uuid, date), public.daily_state_json(uuid, date),
  public.admin_preview_daily_round(date), public.admin_regenerate_round(date),
  public.admin_daily_stats(integer), public.admin_list_question_reports(),
  public.get_daily_round(), public.start_daily_question(), public.answer_daily_question(integer, integer),
  public.get_my_daily_history(integer), public.report_daily_question(date, integer, text)
  from public, anon, authenticated;
grant execute on function
  public.daily_season_number(text), public.daily_fmt_score(numeric), public.daily_month_year(date),
  public.daily_work_label(uuid, boolean), public.daily_episode_fact(uuid),
  public.daily_episode_use(date), public.daily_quote_use(date),
  public.daily_gen_who_scored(date, uuid[], boolean), public.daily_gen_who_said(date, uuid[]),
  public.daily_gen_score_threshold(date, uuid[]), public.daily_gen_season_of_work(date, uuid[]),
  public.daily_gen_season_of_quote(date, uuid[]), public.daily_gen_true_false(date, uuid[]),
  public.daily_generate(text, date, uuid[]), public.ensure_daily_round(date),
  public.daily_settle_attempt(uuid, date), public.daily_state_json(uuid, date),
  public.admin_preview_daily_round(date), public.admin_regenerate_round(date),
  public.admin_daily_stats(integer), public.admin_list_question_reports()
  to service_role;
grant execute on function
  public.get_daily_round(), public.start_daily_question(), public.answer_daily_question(integer, integer),
  public.get_my_daily_history(integer), public.report_daily_question(date, integer, text)
  to authenticated, service_role;

-- ----------------------------------------------------------------------------
-- Verificación: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  t text;
  f text;
  v_abierta text;
  v_politicas integer;
  v_internas text[] := array[
    'public.daily_season_number(text)', 'public.daily_fmt_score(numeric)', 'public.daily_month_year(date)',
    'public.daily_work_label(uuid, boolean)', 'public.daily_episode_fact(uuid)',
    'public.daily_episode_use(date)', 'public.daily_quote_use(date)',
    'public.daily_gen_who_scored(date, uuid[], boolean)', 'public.daily_gen_who_said(date, uuid[])',
    'public.daily_gen_score_threshold(date, uuid[])', 'public.daily_gen_season_of_work(date, uuid[])',
    'public.daily_gen_season_of_quote(date, uuid[])', 'public.daily_gen_true_false(date, uuid[])',
    'public.daily_generate(text, date, uuid[])', 'public.ensure_daily_round(date)',
    'public.daily_settle_attempt(uuid, date)', 'public.daily_state_json(uuid, date)',
    'public.admin_preview_daily_round(date)', 'public.admin_regenerate_round(date)',
    'public.admin_daily_stats(integer)', 'public.admin_list_question_reports()'];
  v_jugador text[] := array[
    'public.get_daily_round()', 'public.start_daily_question()',
    'public.answer_daily_question(integer, integer)', 'public.get_my_daily_history(integer)',
    'public.report_daily_question(date, integer, text)'];
begin
  foreach t in array array['daily_rounds', 'daily_questions', 'daily_attempts', 'daily_question_reports'] loop
    if not (select relrowsecurity from pg_class where oid = ('public.' || t)::regclass) then
      raise exception 'La tabla % no tiene RLS activado. Se deshace todo.', t;
    end if;
    if has_table_privilege('anon', 'public.' || t, 'select, insert, update, delete') then
      raise exception 'anon tiene permisos sobre %. Se deshace todo.', t;
    end if;
    if not has_table_privilege('service_role', 'public.' || t, 'select, insert, update, delete') then
      raise exception 'service_role no tiene todos los permisos sobre %. Se deshace todo.', t;
    end if;
    if t <> 'daily_attempts' and (
         has_table_privilege('authenticated', 'public.' || t, 'select')
         or has_table_privilege('authenticated', 'public.' || t, 'insert')
         or has_table_privilege('authenticated', 'public.' || t, 'update')
         or has_table_privilege('authenticated', 'public.' || t, 'delete')) then
      raise exception 'authenticated no debe tocar % directo (tiene las respuestas o los reportes). Se deshace todo.', t;
    end if;
    v_politicas := (select count(*) from pg_policies where schemaname = 'public' and tablename = t);
    if v_politicas <> (case when t = 'daily_attempts' then 1 else 0 end) then
      raise exception 'La tabla % tiene un número de políticas distinto del esperado. Se deshace todo.', t;
    end if;
  end loop;
  if not has_table_privilege('authenticated', 'public.daily_attempts', 'select')
     or has_table_privilege('authenticated', 'public.daily_attempts', 'insert')
     or has_table_privilege('authenticated', 'public.daily_attempts', 'update')
     or has_table_privilege('authenticated', 'public.daily_attempts', 'delete') then
    raise exception 'authenticated debe poder SOLO leer daily_attempts. Se deshace todo.';
  end if;
  if not exists (
    select 1 from pg_policies where schemaname = 'public' and tablename = 'daily_attempts'
      and cmd = 'SELECT' and roles = '{authenticated}' and qual ilike '%user_id%auth.uid()%'
  ) then
    raise exception 'daily_attempts debe limitar la lectura a las filas propias (auth.uid()). Se deshace todo.';
  end if;

  foreach f in array v_internas || v_jugador loop
    select p.oid::regprocedure::text into v_abierta
    from pg_proc p
    cross join lateral aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
    where p.oid = f::regprocedure and a.grantee = 0 and a.privilege_type = 'EXECUTE';
    if v_abierta is not null or has_function_privilege('anon', f, 'execute')
       or not has_function_privilege('service_role', f, 'execute') then
      raise exception 'La función % no quedó cerrada para PUBLIC y anon y abierta a service_role. Se deshace todo.', f;
    end if;
  end loop;
  foreach f in array v_internas loop
    if has_function_privilege('authenticated', f, 'execute') then
      raise exception 'La función interna % la puede ejecutar authenticated. Se deshace todo.', f;
    end if;
  end loop;
  foreach f in array v_jugador loop
    if not has_function_privilege('authenticated', f, 'execute') then
      raise exception 'La función % debe poder ejecutarla authenticated. Se deshace todo.', f;
    end if;
    if not (select prosecdef from pg_proc where oid = f::regprocedure) then
      raise exception 'La función % tiene que ser SECURITY DEFINER. Se deshace todo.', f;
    end if;
  end loop;

  -- Los ajustes nuevos nacen con sus valores y las restricciones rechazan lo que no sirve.
  if (select (daily_question_count, daily_coins_per_correct, daily_perfect_bonus,
              daily_seconds_per_question, daily_seconds_extra_long)::text
      from public.game_settings where id = true) <> '(3,10,20,15,5)' then
    raise exception 'Los ajustes del reto no quedaron con sus valores por defecto. Se deshace todo.';
  end if;
  if (select count(*) from jsonb_each(
        (select daily_kind_weights from public.game_settings where id = true)) w
      where w.value = '5'::jsonb) <> 14 then
    raise exception 'Los 14 pesos por defecto no quedaron en 5. Se deshace todo.';
  end if;
  foreach f in array array[
    'update public.game_settings set daily_question_count = 0',
    'update public.game_settings set daily_question_count = 6',
    'update public.game_settings set daily_coins_per_correct = -1',
    'update public.game_settings set daily_seconds_per_question = 301',
    'update public.game_settings set daily_kind_weights = ''{"true_false": 5}''::jsonb',
    'update public.game_settings set daily_kind_weights = daily_kind_weights || ''{"otro": 1}''::jsonb',
    'update public.game_settings set daily_kind_weights = daily_kind_weights || ''{"who_said": 11}''::jsonb',
    'update public.game_settings set daily_kind_weights = daily_kind_weights || ''{"who_said": 2.5}''::jsonb',
    'update public.game_settings set daily_kind_weights = daily_kind_weights || ''{"who_said": "5"}''::jsonb',
    'update public.game_settings set daily_kind_weights = ''[]''::jsonb'
  ] loop
    begin
      execute f;
      raise exception 'Se aceptó un ajuste inválido (%). Se deshace todo.', f;
    exception when check_violation then
      null;
    end;
  end loop;
  update public.game_settings
  set daily_kind_weights = daily_kind_weights || '{"who_said": 0, "true_false": 10}'::jsonb
  where id = true;
  update public.game_settings
  set daily_kind_weights = daily_kind_weights || '{"who_said": 5, "true_false": 5}'::jsonb
  where id = true;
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
