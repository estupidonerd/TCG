-- ============================================================================
-- DATOS DEL PODCAST, corrección 2.6.B: un mismo episodio puede hablar de VARIAS OBRAS.
--
-- Cada fila de podcast_episodes es una OBRA COMENTADA EN UN EPISODIO, no el episodio
-- entero: el número de episodio puede repetirse en varias filas si las obras son
-- distintas (por ejemplo «Scott Pilgrim (cómic)» y «Scott Pilgrim (película)» en el
-- episodio 14 de la temporada 2), cada una con sus notas.
--
--   * Unicidad: el índice (temporada, episodio) pasa a ser (temporada, episodio, obra),
--     todo sin mayúsculas ni espacios de más (la temporada vacía cuenta como cadena
--     vacía). El otro índice (obra + fecha cuando NO hay número de episodio) no cambia.
--   * admin_import_podcast_episodes: con número, la fila existente se identifica por
--     temporada + número + obra; sin número, por obra + fecha (como antes). La misma
--     obra dos veces en el mismo episodio dentro del archivo sigue siendo error; dos
--     obras distintas con el mismo número ya NO lo son. Si comparten número pero sus
--     fechas difieren, sale una ADVERTENCIA (campo `warnings`, no error).
--   * admin_import_podcast_quotes: la obra puede ir vacía (o sin su paréntesis final, «Scott Pilgrim»
--     frente a «Scott Pilgrim (cómic)») si la fila trae el número de episodio: se enlaza sola si ese
--     episodio tiene una sola obra; si tiene VARIAS, se enlaza a la primera y la frase queda marcada como
--     OBRA SIN PRECISAR (columna nueva podcast_quotes.work_unspecified, false por defecto). «Obra
--     ambigua» solo sale cuando la obra coincide con filas de episodios DISTINTOS y la fila no trae
--     temporada y episodio. Con obra exacta, funciona como antes.
--   * Reto diario: «una sola pregunta por episodio» en una ronda cuenta por (temporada,
--     número) y no por fila (ensure_daily_round); which_first y quote_work nunca juntan
--     dos obras del mismo episodio; compare_scores SÍ puede compararlas. La regla de no
--     repetir en 60 días sigue por fila. quote_work no usa las frases con obra sin precisar; who_said y
--     season_of_quote dicen «Sobre {título sin el paréntesis final}, ...» en esas frases (season_of_quote
--     sin la temporada, porque es la respuesta). Nuevas internas: daily_same_episode,
--     daily_episode_siblings y podcast_work_base_title (solo service_role).
--
-- Aditiva: no renombra ni borra columnas ni toca datos (sí se reemplaza un índice por uno
-- más permisivo: lo que ya estaba cargado cumple el nuevo sin cambiar nada).
--
-- Rollback: supabase/rollback/podcast_varias_obras_rollback.sql
-- ============================================================================

begin;

drop index if exists public.podcast_episodes_season_number_key;

create unique index podcast_episodes_season_number_work_key
  on public.podcast_episodes (
    lower(regexp_replace(btrim(coalesce(season_label, '')), '\s+', ' ', 'g')),
    episode_number,
    lower(regexp_replace(btrim(work_title), '\s+', ' ', 'g'))
  )
  where episode_number is not null;

-- Frases cuya obra no se precisó (la fila traía la obra vacía o sin su paréntesis final y el
-- episodio tiene varias obras): quedan enlazadas a la primera y marcadas.
alter table public.podcast_quotes add column work_unspecified boolean not null default false;
comment on column public.podcast_quotes.work_unspecified is
  'true = la obra de la frase no se precisó (el episodio tiene varias): está enlazada a la primera. El reto no la usa en quote_work y no nombra la obra concreta.';

-- El título de una obra SIN su paréntesis final: «Scott Pilgrim (cómic)» -> «Scott Pilgrim».
create or replace function public.podcast_work_base_title(p_title text)
returns text
language sql
immutable
security definer
set search_path = public
as $$
  select coalesce(nullif(btrim(regexp_replace(coalesce(p_title, ''), '\s*\([^()]*\)\s*$', '')), ''), btrim(coalesce(p_title, '')));
$$;

-- ¿Dos filas son obras del MISMO episodio? (misma temporada y mismo número; sin número, nunca.)
create or replace function public.daily_same_episode(p_a uuid, p_b uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.podcast_episodes a
    join public.podcast_episodes b on b.id = p_b
    where a.id = p_a and a.episode_number is not null and a.episode_number = b.episode_number
      and lower(regexp_replace(btrim(coalesce(a.season_label, '')), '\s+', ' ', 'g'))
        = lower(regexp_replace(btrim(coalesce(b.season_label, '')), '\s+', ' ', 'g'))
  );
$$;

-- Las filas dadas más todas las demás obras de sus episodios (misma temporada y número).
create or replace function public.daily_episode_siblings(p_ids uuid[])
returns uuid[]
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(array_agg(distinct x.id), '{}'::uuid[])
  from public.podcast_episodes x
  where x.id = any (coalesce(p_ids, '{}'::uuid[]))
     or exists (
       select 1 from public.podcast_episodes o
       where o.id = any (coalesce(p_ids, '{}'::uuid[]))
         and o.episode_number is not null and o.episode_number = x.episode_number
         and lower(regexp_replace(btrim(coalesce(o.season_label, '')), '\s+', ' ', 'g'))
           = lower(regexp_replace(btrim(coalesce(x.season_label, '')), '\s+', ' ', 'g')));
$$;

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
  v_warnings jsonb := '[]'::jsonb;
  v_ot text;
  v_od date;
  v_file_dates text[] := '{}';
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
        -- Con número, por temporada + número + obra: un mismo episodio puede hablar de
        -- varias obras (una fila por obra) y la numeración puede reiniciarse en cada
        -- temporada (sin temporada, vale como una «temporada» vacía).
        select * into v_ex
        from public.podcast_episodes e
        where e.episode_number = v_num
          and lower(regexp_replace(btrim(coalesce(e.season_label, '')), '\s+', ' ', 'g')) = v_season_norm
          and lower(regexp_replace(btrim(e.work_title), '\s+', ' ', 'g')) = v_norm;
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
        v_keys := v_keys || ('n:' || v_season_norm || '|' || v_num::text || '|' || v_norm);
      else
        v_keys := v_keys || ('t:' || v_norm || '|' || coalesce(v_date::text, ''));
      end if;
      if v_ex.id is not null then
        v_keys := v_keys || ('id:' || v_ex.id::text);
      end if;
      if v_keys && v_seen then
        raise exception 'Esta fila repite un episodio que ya aparece antes en el archivo.';
      end if;

      -- Advertencia (no error): otra obra con el mismo número de episodio y otra fecha. Se
      -- compara con lo ya guardado y con las filas anteriores del archivo; una sola
      -- advertencia por fila, igual en el simulacro y al aplicar.
      if v_num is not null and v_date is not null then
        v_ot := null;
        v_od := null;
        select o.work_title, o.air_date into v_ot, v_od
        from public.podcast_episodes o
        where o.episode_number = v_num
          and lower(regexp_replace(btrim(coalesce(o.season_label, '')), '\s+', ' ', 'g')) = v_season_norm
          and lower(regexp_replace(btrim(o.work_title), '\s+', ' ', 'g')) <> v_norm
          and o.air_date is not null and o.air_date <> v_date
        order by o.air_date, o.work_title limit 1;
        if v_ot is null then
          select split_part(f, chr(31), 3), split_part(f, chr(31), 2)::date into v_ot, v_od
          from unnest(v_file_dates) f
          where split_part(f, chr(31), 1) = v_season_norm || '|' || v_num::text
            and split_part(f, chr(31), 2) <> v_date::text and split_part(f, chr(31), 4) <> v_norm
          limit 1;
        end if;
        if v_ot is not null then
          v_warnings := v_warnings || jsonb_build_array(jsonb_build_object('row', v_row, 'message',
            'Comparte el número de episodio ' || v_num || ' con «' || v_ot || '», pero las fechas no coinciden ('
            || to_char(v_date, 'DD/MM/YYYY') || ' y ' || to_char(v_od, 'DD/MM/YYYY')
            || '). Revisa que sea el mismo episodio.'));
        end if;
        v_file_dates := v_file_dates || (v_season_norm || '|' || v_num::text || chr(31) || v_date::text || chr(31) || v_title || chr(31) || v_norm);
      end if;

      if v_ex.id is not null then
        -- Actualizar: solo cambian las celdas que traen dato. Con número, la temporada
        -- es parte de lo que identifica al episodio y no se reescribe.
        -- Con número, el título es parte de lo que identifica la fila (solo puede cambiar
        -- en mayúsculas o espacios); sin número, es justamente lo que la identificó.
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
    'errors', v_errors,
    'warnings', v_warnings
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
  v_rows integer;
  v_eps integer;
  v_first uuid;
  v_all integer;
  v_base boolean;
  v_unspec boolean;
  v_episode uuid;
  v_key text;
  v_seen text[] := '{}';
  v_new integer := 0;
  v_dups integer := 0;
  v_unspecified integer := 0;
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
      -- La obra puede ir vacía si la fila trae el número de episodio.
      if v_title = '' and v_num is null then
        raise exception 'Falta la obra: escríbela, o pon la temporada y el episodio.';
      end if;

      -- 1) Obra exacta (o, con la obra vacía, cualquier obra), filtrada por temporada y episodio si vienen.
      v_base := false;
      select count(*), count(distinct c.ep_key), (array_agg(c.id order by c.created_at, c.work_title, c.id))[1]
        into v_rows, v_eps, v_first
      from (
        select e.id, e.created_at, e.work_title,
               case when e.episode_number is null then e.id::text
                    else lower(regexp_replace(btrim(coalesce(e.season_label, '')), '\s+', ' ', 'g')) || '|' || e.episode_number end as ep_key
        from public.podcast_episodes e
        where (v_title = '' or lower(regexp_replace(btrim(e.work_title), '\s+', ' ', 'g')) = v_title)
          and (v_season is null
               or lower(regexp_replace(btrim(coalesce(e.season_label, '')), '\s+', ' ', 'g')) = v_season)
          and (v_num is null or e.episode_number = v_num)
      ) c;

      -- 2) Obra sin su paréntesis final: «Scott Pilgrim» frente a «Scott Pilgrim (cómic)».
      if v_rows = 0 and v_title <> '' then
        select count(*), count(distinct c.ep_key), (array_agg(c.id order by c.created_at, c.work_title, c.id))[1]
          into v_rows, v_eps, v_first
        from (
          select e.id, e.created_at, e.work_title,
                 case when e.episode_number is null then e.id::text
                      else lower(regexp_replace(btrim(coalesce(e.season_label, '')), '\s+', ' ', 'g')) || '|' || e.episode_number end as ep_key
          from public.podcast_episodes e
          where lower(regexp_replace(btrim(public.podcast_work_base_title(e.work_title)), '\s+', ' ', 'g')) = v_title
            and (v_season is null
                 or lower(regexp_replace(btrim(coalesce(e.season_label, '')), '\s+', ' ', 'g')) = v_season)
            and (v_num is null or e.episode_number = v_num)
        ) c;
        v_base := v_rows > 0;
      end if;

      if v_rows = 0 then
        if v_title = '' then
          raise exception 'Sin coincidencia: no hay una obra cargada en ese episodio.';
        end if;
        raise exception 'Sin coincidencia: no hay un episodio cargado con esa obra%.',
          case when v_season is not null or v_num is not null then ' y esa temporada o ese episodio' else '' end;
      end if;

      -- «Obra ambigua» solo cuando las coincidencias son de episodios DISTINTOS.
      if v_eps > 1 then
        if v_season is null and v_num is null then
          raise exception 'Obra ambigua: está en % episodios; agrega temporada y episodio.', v_eps;
        end if;
        if v_title = '' then
          raise exception 'Obra ambigua: ese número de episodio existe en % temporadas; agrega la temporada.', v_eps;
        end if;
        raise exception 'Obra ambigua: con esa temporada o ese episodio sigue habiendo % episodios; agrega los dos.', v_eps;
      end if;

      -- Un solo episodio: la frase se enlaza a la primera fila (por orden de carga). Si la obra vino
      -- vacía o sin su paréntesis final y el episodio tiene VARIAS obras, queda marcada como obra
      -- sin precisar.
      v_episode := v_first;
      v_unspec := false;
      if v_title = '' or v_base then
        select count(*) into v_all
        from public.podcast_episodes e, public.podcast_episodes f
        where f.id = v_first
          and (e.id = f.id
               or (f.episode_number is not null and e.episode_number = f.episode_number
                   and lower(regexp_replace(btrim(coalesce(e.season_label, '')), '\s+', ' ', 'g'))
                     = lower(regexp_replace(btrim(coalesce(f.season_label, '')), '\s+', ' ', 'g'))));
        v_unspec := v_all > 1;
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
          insert into public.podcast_quotes (episode_id, speaker, quote_text, work_unspecified)
          values (v_episode, v_speaker, v_text, v_unspec);
        end if;
        v_new := v_new + 1;
        if v_unspec then
          v_unspecified := v_unspecified + 1;
        end if;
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
    'unspecified', v_unspecified,
    'errors', v_errors
  );
end;
$$;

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
    -- Una sola pregunta por EPISODIO: junto con las filas de la pregunta se cuentan como usadas las
    -- demás obras del mismo episodio (misma temporada y número). La regla de no repetir en 60 días
    -- sigue siendo por fila.
    v_used := v_used || public.daily_episode_siblings(
      array(select x::uuid from jsonb_array_elements_text(v_item -> 'source' -> 'episodes') x));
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
      and not public.daily_same_episode(a.id, e.id)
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
    where q.active and not q.work_unspecified and e.id <> all (coalesce(p_used, '{}'::uuid[]) || v_tried)
    order by (ue.dist is not null or uq.dist is not null), coalesce(least(ue.dist, uq.dist), 0) desc, random()
    limit 1;
    exit when not found;
    v_tried := v_tried || v_q.eid;

    select e.*, (u.dist is not null) as reused into b
    from public.podcast_episodes e
    left join public.daily_episode_use(p_day) u on u.episode_id = e.id
    where e.id <> v_q.eid and e.id <> all (coalesce(p_used, '{}'::uuid[]))
      and not public.daily_same_episode(v_q.eid, e.id)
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
  select q.id as qid, q.speaker, q.quote_text, q.work_unspecified, e.id as eid, e.work_title, e.episode_number, e.season_label,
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
  v_where := case when v_q.work_unspecified then public.podcast_work_base_title(v_q.work_title) else v_q.work_title end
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
  select q.id as qid, q.speaker, q.quote_text, q.work_unspecified, e.id as eid, e.work_title, e.episode_number, e.season_label,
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
      || 'Sobre ' || case when v_q.work_unspecified
           then public.podcast_work_base_title(v_q.work_title) || ', episodio ' || v_q.episode_number
           else public.daily_work_label(v_q.eid, false) end,
    'options', jsonb_build_array('Antes de la temporada ' || v_n, 'De la temporada ' || v_n || ' en adelante'),
    'correct_index', case when v_s < v_n then 0 else 1 end,
    'fact', concat_ws(' ', 'Lo dijo ' || initcap(v_q.speaker) || '.', nullif(public.daily_episode_fact(v_q.eid), '')),
    'source', jsonb_build_object('episodes', jsonb_build_array(v_q.eid), 'quotes', jsonb_build_array(v_q.qid)),
    'has_quote', true,
    'reused', v_q.reused);
end;
$$;

revoke execute on function
  public.admin_import_podcast_episodes(jsonb, boolean), public.admin_import_podcast_quotes(jsonb, boolean),
  public.daily_same_episode(uuid, uuid), public.daily_episode_siblings(uuid[]), public.podcast_work_base_title(text),
  public.ensure_daily_round(date), public.daily_gen_which_first(date, uuid[]), public.daily_gen_quote_work(date, uuid[]),
  public.daily_gen_who_said(date, uuid[]), public.daily_gen_season_of_quote(date, uuid[])
  from public, anon, authenticated;
grant execute on function
  public.admin_import_podcast_episodes(jsonb, boolean), public.admin_import_podcast_quotes(jsonb, boolean),
  public.daily_same_episode(uuid, uuid), public.daily_episode_siblings(uuid[]), public.podcast_work_base_title(text),
  public.ensure_daily_round(date), public.daily_gen_which_first(date, uuid[]), public.daily_gen_quote_work(date, uuid[]),
  public.daily_gen_who_said(date, uuid[]), public.daily_gen_season_of_quote(date, uuid[])
  to service_role;

-- ----------------------------------------------------------------------------
-- Verificación: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  f text;
  v_abierta text;
  v_def text;
begin
  if exists (select 1 from pg_indexes where schemaname = 'public' and indexname = 'podcast_episodes_season_number_key') then
    raise exception 'Sigue el índice viejo podcast_episodes_season_number_key. Se deshace todo.';
  end if;
  if not exists (
    select 1 from pg_indexes
    where schemaname = 'public' and indexname = 'podcast_episodes_season_number_work_key'
      and indexdef ilike 'create unique index%' and indexdef ilike '%episode_number%'
      and indexdef ilike '%season_label%' and indexdef ilike '%work_title%'
      and indexdef ilike '%where%episode_number is not null%'
  ) then
    raise exception 'No quedó el índice único (temporada, episodio, obra). Se deshace todo.';
  end if;
  if not exists (select 1 from pg_indexes where schemaname = 'public' and indexname = 'podcast_episodes_work_date_key') then
    raise exception 'Falta el índice (obra, fecha) de los episodios sin número. Se deshace todo.';
  end if;

  foreach f in array array[
    'public.admin_import_podcast_episodes(jsonb, boolean)',
    'public.admin_import_podcast_quotes(jsonb, boolean)',
    'public.daily_same_episode(uuid, uuid)',
    'public.daily_episode_siblings(uuid[])',
    'public.ensure_daily_round(date)',
    'public.daily_gen_which_first(date, uuid[])',
    'public.daily_gen_quote_work(date, uuid[])',
    'public.daily_gen_who_said(date, uuid[])',
    'public.daily_gen_season_of_quote(date, uuid[])',
    'public.podcast_work_base_title(text)'
  ] loop
    select p.oid::regprocedure::text into v_abierta
    from pg_proc p
    cross join lateral aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
    where p.oid = f::regprocedure and a.grantee = 0 and a.privilege_type = 'EXECUTE';
    if v_abierta is not null
       or has_function_privilege('anon', f, 'execute')
       or has_function_privilege('authenticated', f, 'execute')
       or not has_function_privilege('service_role', f, 'execute') then
      raise exception 'La función % tiene que ser ejecutable SOLO por service_role. Se deshace todo.', f;
    end if;
    if not (select prosecdef from pg_proc where oid = f::regprocedure) then
      raise exception 'La función % tiene que ser SECURITY DEFINER. Se deshace todo.', f;
    end if;
  end loop;

  select pg_get_functiondef('public.admin_import_podcast_episodes(jsonb, boolean)'::regprocedure) into v_def;
  if position('v_warnings' in v_def) = 0 then
    raise exception 'admin_import_podcast_episodes no quedó con la versión nueva. Se deshace todo.';
  end if;
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'podcast_quotes'
                 and column_name = 'work_unspecified' and data_type = 'boolean' and is_nullable = 'NO' and column_default = 'false') then
    raise exception 'Falta podcast_quotes.work_unspecified (boolean, not null, false). Se deshace todo.';
  end if;
  if public.podcast_work_base_title('Scott Pilgrim (cómic)') <> 'Scott Pilgrim' or public.podcast_work_base_title('Matrix') <> 'Matrix'
     or public.podcast_work_base_title('(Solo paréntesis)') <> '(Solo paréntesis)' then
    raise exception 'podcast_work_base_title no devuelve lo esperado. Se deshace todo.';
  end if;
  select pg_get_functiondef('public.admin_import_podcast_quotes(jsonb, boolean)'::regprocedure) into v_def;
  if position('work_unspecified' in v_def) = 0 then
    raise exception 'admin_import_podcast_quotes no quedó con la versión nueva. Se deshace todo.';
  end if;
  if position('daily_episode_siblings' in pg_get_functiondef('public.ensure_daily_round(date)'::regprocedure)) = 0
     or position('daily_same_episode' in pg_get_functiondef('public.daily_gen_which_first(date, uuid[])'::regprocedure)) = 0
     or position('daily_same_episode' in pg_get_functiondef('public.daily_gen_quote_work(date, uuid[])'::regprocedure)) = 0 then
    raise exception 'El reto diario no quedó con la regla de un episodio por pregunta. Se deshace todo.';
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
