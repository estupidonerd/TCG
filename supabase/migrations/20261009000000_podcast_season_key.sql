-- ============================================================================
-- DATOS DEL PODCAST, ajuste 2: temporada + episodio. Solo cambia un índice y el
-- cuerpo de dos funciones; no crea ni borra tablas ni columnas.
--
--   * La numeración de episodios puede reiniciarse en cada temporada, así que
--     episode_number deja de ser único solo: la unicidad pasa a ser
--     (season_label, episode_number) cuando hay número. Sin temporada vale como
--     una temporada vacía (dos episodios 5 sin temporada siguen sin poder
--     convivir). La temporada se compara sin mayúsculas ni espacios de más.
--   * admin_import_podcast_episodes: con número, el episodio existente se
--     identifica por temporada + número; sin número, por obra + fecha (igual que
--     antes).
--   * admin_import_podcast_quotes: acepta dos datos OPCIONALES por fila,
--     season_label y episode_number. El episodio se busca por obra y, si la fila
--     trae temporada y/o episodio, también tienen que coincidir. Una sola
--     coincidencia = se guarda; ninguna = «Sin coincidencia»; varias = «Obra
--     ambigua: agrega temporada y episodio».
--
-- Las firmas y los permisos son los mismos (solo service_role).
--
-- Rollback: supabase/rollback/podcast_temporada_rollback.sql (deja todo como
-- quedó con 20261008000000_podcast_data).
-- ============================================================================

begin;

drop index if exists public.podcast_episodes_number_key;

create unique index podcast_episodes_season_number_key
  on public.podcast_episodes (
    lower(regexp_replace(btrim(coalesce(season_label, '')), '\s+', ' ', 'g')),
    episode_number
  )
  where episode_number is not null;

-- ----------------------------------------------------------------------------
-- Importar episodios (identifica por temporada + número).
-- ----------------------------------------------------------------------------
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

-- ----------------------------------------------------------------------------
-- Importar frases (temporada y episodio opcionales).
-- ----------------------------------------------------------------------------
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

revoke execute on function public.admin_import_podcast_episodes(jsonb, boolean) from public, anon, authenticated;
revoke execute on function public.admin_import_podcast_quotes(jsonb, boolean) from public, anon, authenticated;
grant execute on function public.admin_import_podcast_episodes(jsonb, boolean) to service_role;
grant execute on function public.admin_import_podcast_quotes(jsonb, boolean) to service_role;

-- ----------------------------------------------------------------------------
-- Verificación: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  f text;
  v_abierta text;
  v_def text;
begin
  if exists (select 1 from pg_indexes where schemaname = 'public' and indexname = 'podcast_episodes_number_key') then
    raise exception 'Sigue el índice viejo podcast_episodes_number_key. Se deshace todo.';
  end if;
  if not exists (
    select 1 from pg_indexes
    where schemaname = 'public' and indexname = 'podcast_episodes_season_number_key'
      and indexdef ilike 'create unique index%' and indexdef ilike '%episode_number%'
      and indexdef ilike '%season_label%' and indexdef ilike '%where%episode_number is not null%'
  ) then
    raise exception 'No quedó el índice único (temporada, episodio). Se deshace todo.';
  end if;

  foreach f in array array[
    'public.admin_import_podcast_episodes(jsonb, boolean)',
    'public.admin_import_podcast_quotes(jsonb, boolean)'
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
  if position('v_season_norm' in v_def) = 0 then
    raise exception 'admin_import_podcast_episodes no quedó con la versión nueva. Se deshace todo.';
  end if;
  select pg_get_functiondef('public.admin_import_podcast_quotes(jsonb, boolean)'::regprocedure) into v_def;
  if position('Obra ambigua' in v_def) = 0 then
    raise exception 'admin_import_podcast_quotes no quedó con la versión nueva. Se deshace todo.';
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
