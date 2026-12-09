-- ============================================================================
-- DATOS DEL PODCAST para el juego de preguntas diarias. Todo es nuevo y se
-- suma: dos tablas y tres funciones. No renombra, elimina ni cambia nada
-- existente.
--
--   Tablas (RLS activado, SIN políticas; nadie las lee salvo service_role: tienen
--   las respuestas del juego, así que los jugadores jamás las ven directo):
--     podcast_episodes  un episodio: obra, fecha, notas de Juan, Diego y del
--                       podcast (0 a 10, un decimal), género y rasgo en texto, y
--                       la carta del catálogo con la que coincide (opcional).
--     podcast_quotes    frases de un episodio, dichas por Juan o por Diego
--                       (máximo 280 caracteres), que se pueden activar o apagar.
--
--   Funciones (EXECUTE solo service_role; se llaman desde Server Actions con
--   requireAdmin()):
--     admin_import_podcast_episodes(p_rows jsonb, p_dry_run boolean)
--     admin_import_podcast_quotes(p_rows jsonb, p_dry_run boolean)
--         Con p_dry_run = true (por defecto) solo simulan y cuentan: nada se
--         escribe. Con false aplican; una fila con error se omite y se lista,
--         las demás se guardan juntas en una transacción.
--     admin_podcast_stats()   conteos para la cabecera de /admin/podcast.
--
-- Decisiones (para que no sorprendan):
--   * Una obra se compara sin mayúsculas y sin espacios de más (ni al inicio, ni
--     al final, ni repetidos dentro).
--   * Una fila de episodios con número de episodio se identifica por ese número;
--     una sin número, por obra + fecha (y si no trae fecha, solo por obra; si hay
--     más de un episodio así, es un error y se pide el número o la fecha).
--   * Una celda vacía al actualizar CONSERVA el dato que ya estaba.
--   * Un episodio nuevo se vincula solo a una carta si su obra coincide con el
--     nombre de UNA sola carta. Una actualización nunca cambia card_id.
--   * Una frase idéntica (sin mayúsculas ni espacios de más) del mismo episodio no
--     se repite, ni siquiera si cambia quien la dice.
--   * updated_at lo pone la función al escribir (sin triggers).
--
-- Hora: usa game_now() (reloj de pruebas), nunca now().
--
-- Rollback: supabase/rollback/datos_podcast_rollback.sql
-- ============================================================================

begin;

create table public.podcast_episodes (
  id uuid primary key default gen_random_uuid(),
  episode_number integer check (episode_number > 0),
  work_title text not null check (btrim(work_title) <> ''),
  air_date date,
  season_label text,
  juan_score numeric(3,1) check (juan_score between 0 and 10),
  diego_score numeric(3,1) check (diego_score between 0 and 10),
  podcast_score numeric(3,1) check (podcast_score between 0 and 10),
  genre text,
  trait text,
  card_id uuid references public.cards (id) on delete set null,
  created_at timestamptz not null default public.game_now(),
  updated_at timestamptz not null default public.game_now()
);

comment on table public.podcast_episodes is
  'Episodios del podcast para el juego de preguntas. Solo service_role: tiene las respuestas del juego.';

-- Un número de episodio no se repite.
create unique index podcast_episodes_number_key
  on public.podcast_episodes (episode_number)
  where episode_number is not null;

-- Sin número de episodio, una obra no se repite en la misma fecha (una fecha
-- vacía cuenta como una fecha más, para que tampoco se dupliquen las sin fecha).
create unique index podcast_episodes_work_date_key
  on public.podcast_episodes (
    lower(regexp_replace(btrim(work_title), '\s+', ' ', 'g')),
    coalesce(air_date, date '0001-01-01')
  )
  where episode_number is null;

create index idx_podcast_episodes_card on public.podcast_episodes (card_id)
  where card_id is not null;

create table public.podcast_quotes (
  id uuid primary key default gen_random_uuid(),
  episode_id uuid not null references public.podcast_episodes (id) on delete cascade,
  speaker text not null check (speaker in ('juan', 'diego')),
  quote_text text not null check (btrim(quote_text) <> '' and char_length(quote_text) <= 280),
  active boolean not null default true,
  created_at timestamptz not null default public.game_now()
);

comment on table public.podcast_quotes is
  'Frases de un episodio, dichas por Juan o Diego. Solo service_role: son las respuestas del juego.';

-- Una frase idéntica del mismo episodio no se repite.
create unique index podcast_quotes_episode_text_key
  on public.podcast_quotes (
    episode_id,
    lower(regexp_replace(btrim(quote_text), '\s+', ' ', 'g'))
  );

-- ----------------------------------------------------------------------------
-- RLS + GRANTS: RLS activado y SIN políticas; service_role con todo; anon y
-- authenticated sin ningún permiso.
-- ----------------------------------------------------------------------------
alter table public.podcast_episodes enable row level security;
alter table public.podcast_quotes enable row level security;

revoke all on table public.podcast_episodes, public.podcast_quotes
  from public, anon, authenticated;
grant all on table public.podcast_episodes, public.podcast_quotes to service_role;

-- ----------------------------------------------------------------------------
-- Importar episodios. p_rows: arreglo de objetos con row (número de fila del
-- archivo), episode_number, work_title, air_date ('AAAA-MM-DD'), season_label,
-- juan_score, diego_score, podcast_score, genre, trait.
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
      v_season := nullif(btrim(coalesce(r->>'season_label', '')), '');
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

      -- ¿Ya existe? Con número, por número. Sin número, por obra + fecha (sin
      -- fecha, solo por obra).
      v_ex := null;
      if v_num is not null then
        select * into v_ex from public.podcast_episodes where episode_number = v_num;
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
        v_keys := v_keys || ('n:' || v_num::text);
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
        -- Actualizar: solo cambian las celdas que traen dato.
        -- El título solo se reescribe si el episodio se identificó por su número
        -- (si no, el título es justamente lo que lo identificó).
        if (v_num is not null and v_title is distinct from v_ex.work_title)
           or (v_date is not null and v_date is distinct from v_ex.air_date)
           or (v_season is not null and v_season is distinct from v_ex.season_label)
           or (v_juan is not null and v_juan is distinct from v_ex.juan_score)
           or (v_diego is not null and v_diego is distinct from v_ex.diego_score)
           or (v_pod is not null and v_pod is distinct from v_ex.podcast_score)
           or (v_genre is not null and v_genre is distinct from v_ex.genre)
           or (v_trait is not null and v_trait is distinct from v_ex.trait) then
          if not p_dry_run then
            update public.podcast_episodes
            set work_title = case when v_num is not null then v_title else work_title end,
                air_date = coalesce(v_date, air_date),
                season_label = coalesce(v_season, season_label),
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
-- Importar frases. p_rows: arreglo de objetos con row, work_title, speaker,
-- quote_text.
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

      select count(*), (array_agg(e.id))[1] into v_matches, v_episode
      from public.podcast_episodes e
      where lower(regexp_replace(btrim(e.work_title), '\s+', ' ', 'g')) = v_title;
      if v_matches = 0 then
        raise exception 'No hay un episodio cargado con esa obra.';
      end if;
      if v_matches > 1 then
        raise exception 'Esa obra está en % episodios y no se sabe a cuál va la frase.', v_matches;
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

-- ----------------------------------------------------------------------------
-- Conteos para la cabecera de /admin/podcast. Solo lee.
-- ----------------------------------------------------------------------------
create or replace function public.admin_podcast_stats()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'episodes', (select count(*) from public.podcast_episodes),
    'with_different_host_scores', (
      select count(*) from public.podcast_episodes
      where juan_score is not null and diego_score is not null and juan_score <> diego_score
    ),
    'with_genre', (select count(*) from public.podcast_episodes where genre is not null),
    'active_quotes_juan', (
      select count(*) from public.podcast_quotes where active and speaker = 'juan'
    ),
    'active_quotes_diego', (
      select count(*) from public.podcast_quotes where active and speaker = 'diego'
    )
  );
$$;

revoke execute on function public.admin_import_podcast_episodes(jsonb, boolean) from public, anon, authenticated;
revoke execute on function public.admin_import_podcast_quotes(jsonb, boolean) from public, anon, authenticated;
revoke execute on function public.admin_podcast_stats() from public, anon, authenticated;
grant execute on function public.admin_import_podcast_episodes(jsonb, boolean) to service_role;
grant execute on function public.admin_import_podcast_quotes(jsonb, boolean) to service_role;
grant execute on function public.admin_podcast_stats() to service_role;

-- ----------------------------------------------------------------------------
-- Verificación: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  t text;
  f text;
  v_abierta text;
begin
  foreach t in array array['podcast_episodes', 'podcast_quotes'] loop
    if not (select relrowsecurity from pg_class where oid = ('public.' || t)::regclass) then
      raise exception 'La tabla % no tiene RLS activado. Se deshace todo.', t;
    end if;
    if exists (select 1 from pg_policies where schemaname = 'public' and tablename = t) then
      raise exception 'La tabla % no debe tener políticas. Se deshace todo.', t;
    end if;
    if has_table_privilege('anon', 'public.' || t, 'select, insert, update, delete')
       or has_table_privilege('authenticated', 'public.' || t, 'select')
       or has_table_privilege('authenticated', 'public.' || t, 'insert')
       or has_table_privilege('authenticated', 'public.' || t, 'update')
       or has_table_privilege('authenticated', 'public.' || t, 'delete') then
      raise exception 'anon o authenticated tienen permisos sobre %. Se deshace todo.', t;
    end if;
    if not has_table_privilege('service_role', 'public.' || t, 'select, insert, update, delete') then
      raise exception 'service_role no tiene todos los permisos sobre %. Se deshace todo.', t;
    end if;
  end loop;

  foreach f in array array[
    'public.admin_import_podcast_episodes(jsonb, boolean)',
    'public.admin_import_podcast_quotes(jsonb, boolean)',
    'public.admin_podcast_stats()'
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

  if (select confdeltype from pg_constraint
      where conrelid = 'public.podcast_episodes'::regclass and contype = 'f') <> 'n' then
    raise exception 'podcast_episodes.card_id tiene que ser ON DELETE SET NULL. Se deshace todo.';
  end if;
  if (select confdeltype from pg_constraint
      where conrelid = 'public.podcast_quotes'::regclass and contype = 'f') <> 'c' then
    raise exception 'podcast_quotes.episode_id tiene que ser ON DELETE CASCADE. Se deshace todo.';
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
