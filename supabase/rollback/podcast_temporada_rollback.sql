-- ============================================================================
-- ROLLBACK de 20261009000000_podcast_season_key.sql: vuelve el índice y las dos
-- funciones a como quedaron con 20261008000000_podcast_data (episode_number
-- único por sí solo; el cruce de episodios y de frases como antes). No borra
-- tablas ni datos.
--
-- Si ya hay dos episodios con el mismo número en temporadas distintas, el índice
-- viejo no se puede volver a crear: el rollback se detiene sin cambiar nada y lo
-- dice. Para quitarlos, cambia su número o bórralos desde /admin/podcast antes.
--
-- Para borrar TODO lo del podcast, usa supabase/rollback/datos_podcast_rollback.sql
-- (sirve igual con o sin este ajuste).
--
-- Es seguro correrlo más de una vez. No se ejecuta automáticamente.
-- ============================================================================

begin;

do $revisar$
declare v_repetidos text;
begin
  select string_agg(episode_number::text, ', ' order by episode_number) into v_repetidos
  from (
    select episode_number from public.podcast_episodes
    where episode_number is not null
    group by episode_number having count(*) > 1
  ) d;
  if v_repetidos is not null then
    raise exception 'Hay números de episodio repetidos en temporadas distintas (%). Cámbialos o bórralos y vuelve a correr este rollback. No se cambió nada.', v_repetidos;
  end if;
end
$revisar$;

drop index if exists public.podcast_episodes_season_number_key;

create unique index if not exists podcast_episodes_number_key
  on public.podcast_episodes (episode_number)
  where episode_number is not null;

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

revoke execute on function public.admin_import_podcast_episodes(jsonb, boolean) from public, anon, authenticated;
revoke execute on function public.admin_import_podcast_quotes(jsonb, boolean) from public, anon, authenticated;
grant execute on function public.admin_import_podcast_episodes(jsonb, boolean) to service_role;
grant execute on function public.admin_import_podcast_quotes(jsonb, boolean) to service_role;

commit;
