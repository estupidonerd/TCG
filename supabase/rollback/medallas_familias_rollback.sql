-- ============================================================================
-- ROLLBACK de las medallas por familias (20261115000000_medal_families.sql). Devuelve admin_save_medal,
-- get_my_medals, get_my_medal_status y get_featured_medals a como quedaron en 20261108000000_medals, borra las funciones
-- nuevas, las tablas medal_families y medal_titles y las columnas que sumó medals. NO borra ninguna medalla ni ninguna
-- medalla otorgada: cada nivel es una medalla completa y sigue existiendo como tal (los niveles creados después quedan
-- como medallas sueltas, con su nombre). Las que ya existían vuelven a su nombre y su ícono de antes. Se pierden las
-- familias y los títulos. La huella vuelve a TOTAL 2201 a89086ce1c05f7df2d906752aff40da4. Es seguro correrlo más de una
-- vez. No se ejecuta automáticamente.
-- OJO: antes hay que volver al código anterior (rama sin esta pieza), o las pantallas fallarán.
-- ============================================================================

begin;

do $restaurar$
begin
  if exists (select 1 from information_schema.columns
             where table_schema = 'public' and table_name = 'medals' and column_name = 'before_name') then
    execute 'update public.medals set name = before_name, icon_url = before_icon_url where before_name is not null';
  end if;
end
$restaurar$;

-- admin_save_medal: definición de 20261108000000_medals
create or replace function public.admin_save_medal(p_id uuid, p_data jsonb)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_name text := btrim(coalesce(p_data ->> 'name', ''));
  v_desc text := nullif(btrim(coalesce(p_data ->> 'description', '')), '');
  v_icon text := nullif(btrim(coalesce(p_data ->> 'icon_url', '')), '');
  v_auto boolean;
  v_rule jsonb := case when jsonb_typeof(p_data -> 'auto_rule') = 'object' then p_data -> 'auto_rule' else null end;
  v_reward uuid;
  v_active boolean;
  v_sort integer;
  v_old public.medals%rowtype;
  v_id uuid;
  v_slug text;
  v_base text;
begin
  if p_data is null or jsonb_typeof(p_data) <> 'object' then
    raise exception 'Faltan los datos de la medalla.';
  end if;
  if char_length(v_name) < 1 or char_length(v_name) > 60 then
    raise exception 'El nombre es obligatorio y puede tener hasta 60 letras.';
  end if;
  if v_desc is not null and char_length(v_desc) > 300 then
    raise exception 'La descripción puede tener hasta 300 letras.';
  end if;
  if v_icon is not null and (char_length(v_icon) > 500
     or v_icon !~ '^https?://[^[:space:]]+/storage/v1/object/public/card-images/medals/[0-9a-f-]{36}\.(png|jpg|webp)$') then
    raise exception 'El ícono tiene que ser un archivo subido a la carpeta de medallas.';
  end if;

  if jsonb_typeof(p_data -> 'is_automatic') is distinct from 'boolean' then
    raise exception 'Elige si la medalla es automática o manual.';
  end if;
  v_auto := (p_data ->> 'is_automatic')::boolean;
  if v_auto then
    if not public.medal_rule_valid(v_rule) then
      raise exception 'La regla de la medalla no es válida.';
    end if;
    if v_rule ->> 'type' = 'specific_cards' and exists (
      select 1 from jsonb_array_elements_text(v_rule -> 'card_ids') e (card_id)
      where not exists (select 1 from public.cards c where c.id = e.card_id::uuid)
    ) then
      raise exception 'Una de las cartas de la regla no existe.';
    end if;
  else
    v_rule := null;
  end if;

  v_reward := case when jsonb_typeof(p_data -> 'reward_card_id') = 'string' then (p_data ->> 'reward_card_id')::uuid else null end;
  if v_reward is not null and not exists (select 1 from public.cards where id = v_reward) then
    raise exception 'La carta de recompensa no existe.';
  end if;

  v_active := case when jsonb_typeof(p_data -> 'is_active') = 'boolean' then (p_data ->> 'is_active')::boolean else true end;
  v_sort := case when jsonb_typeof(p_data -> 'sort_order') = 'number' then (p_data ->> 'sort_order')::numeric::integer else 0 end;
  if v_sort < 0 or v_sort > 10000 then
    raise exception 'El orden tiene que ser un número entre 0 y 10000.';
  end if;

  if p_id is null then
    -- El slug sale del nombre (sin tildes) y no se vuelve a cambiar.
    v_base := regexp_replace(translate(lower(v_name), 'áéíóúüñ', 'aeiouun'), '[^a-z0-9]+', '-', 'g');
    v_base := btrim(v_base, '-');
    if v_base = '' then v_base := 'medalla'; end if;
    v_slug := v_base;
    if exists (select 1 from public.medals where slug = v_slug) then
      v_slug := v_base || '-' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 6);
    end if;
    insert into public.medals (slug, name, description, icon_url, is_automatic, auto_rule, reward_card_id, is_active, sort_order)
    values (v_slug, v_name, v_desc, v_icon, v_auto, v_rule, v_reward, v_active, v_sort)
    returning id into v_id;
  else
    select * into v_old from public.medals where id = p_id for update;
    if not found then
      raise exception 'Esa medalla no existe.';
    end if;
    v_id := p_id;
    update public.medals
    set name = v_name, description = v_desc, icon_url = v_icon, is_automatic = v_auto, auto_rule = v_rule,
        reward_card_id = v_reward, is_active = v_active, sort_order = v_sort, updated_at = public.game_now()
    where id = p_id;
  end if;

  -- La marca de la carta refleja si alguna medalla la tiene de recompensa (la nueva y la anterior).
  update public.cards c
  set is_medal_reward = exists (select 1 from public.medals m where m.reward_card_id = c.id)
  where c.id in (v_reward, v_old.reward_card_id)
    and c.is_medal_reward is distinct from exists (select 1 from public.medals m where m.reward_card_id = c.id);

  return v_id;
end;
$$;

-- get_my_medals: definición de 20261108000000_medals
create or replace function public.get_my_medals()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_featured uuid;
  v_medals jsonb;
begin
  if v_uid is null then
    raise exception 'Necesitas iniciar sesión.';
  end if;
  select featured_medal_id into v_featured from public.profiles where id = v_uid;

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', m.id,
           'slug', m.slug,
           'name', m.name,
           'description', m.description,
           'icon_url', m.icon_url,
           'awarded_at', um.awarded_at,
           'is_featured', (v_featured is not null and v_featured = m.id))
         order by um.awarded_at desc, m.sort_order, m.id), '[]'::jsonb)
    into v_medals
  from public.user_medals um
  join public.medals m on m.id = um.medal_id
  where um.user_id = v_uid;

  return jsonb_build_object(
    'medals', v_medals,
    'featured_medal_id', v_featured,
    'has_more', exists (
      select 1 from public.medals m
      where m.is_active
        and not exists (select 1 from public.user_medals um where um.user_id = v_uid and um.medal_id = m.id))
  );
end;
$$;

-- get_my_medal_status: definición de 20261108000000_medals
create or replace function public.get_my_medal_status()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_header jsonb;
  v_unseen jsonb;
begin
  if v_uid is null then
    raise exception 'Necesitas iniciar sesión.';
  end if;

  select jsonb_build_object('id', m.id, 'name', m.name, 'icon_url', m.icon_url, 'is_featured', coalesce(p.featured_medal_id = m.id, false))
    into v_header
  from public.user_medals um
  join public.medals m on m.id = um.medal_id
  join public.profiles p on p.id = um.user_id
  where um.user_id = v_uid
  order by coalesce(p.featured_medal_id = m.id, false) desc, um.awarded_at desc, m.sort_order, m.id
  limit 1;

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', m.id,
           'name', m.name,
           'description', m.description,
           'icon_url', m.icon_url,
           'reward_card', case when m.reward_card_id is null then null
                               else public.medal_reward_card_json(v_uid, m.reward_card_id) end)
         order by um.awarded_at, m.sort_order, m.id), '[]'::jsonb)
    into v_unseen
  from public.user_medals um
  join public.medals m on m.id = um.medal_id
  where um.user_id = v_uid and um.seen_at is null;

  return jsonb_build_object('header', v_header, 'unseen', v_unseen);
end;
$$;

-- get_featured_medals: definición de 20261108000000_medals, con sus permisos
drop function if exists public.get_featured_medals(uuid[]);
create or replace function public.get_featured_medals(p_user_ids uuid[])
returns table (user_id uuid, medal_id uuid, name text, icon_url text)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'Necesitas iniciar sesión.';
  end if;
  if coalesce(cardinality(p_user_ids), 0) > 300 then
    raise exception 'Son demasiados jugadores en una sola consulta.';
  end if;
  return query
    select p.id, m.id, m.name, m.icon_url
    from public.profiles p
    join public.medals m on m.id = p.featured_medal_id
    where p.id = any (coalesce(p_user_ids, '{}'::uuid[]))
      and exists (select 1 from public.user_medals um where um.user_id = p.id and um.medal_id = m.id);
end;
$$;
revoke execute on function public.get_featured_medals(uuid[]) from public, anon, authenticated;
grant execute on function public.get_featured_medals(uuid[]) to authenticated, service_role;

drop function if exists public.admin_delete_medal_title(uuid);
drop function if exists public.admin_save_medal_title(uuid, jsonb);
drop function if exists public.admin_reevaluate_medal_family(uuid);
drop function if exists public.admin_save_medal_family(uuid, jsonb);
drop function if exists public.medal_family_sync_from_level(uuid);
drop function if exists public.medal_family_recompute(uuid);
drop function if exists public.medal_rule_level_field(text);

drop index if exists public.medals_family_idx;
alter table public.medals
  drop constraint if exists medals_level_value,
  drop constraint if exists medals_manual_name_len,
  drop column if exists family_id,
  drop column if exists level_value,
  drop column if exists level_order,
  drop column if exists group_number,
  drop column if exists starts_title_id,
  drop column if exists title_id,
  drop column if exists manual_name,
  drop column if exists level_active,
  drop column if exists before_name,
  drop column if exists before_icon_url;

drop table if exists public.medal_families;
drop table if exists public.medal_titles;

commit;

notify pgrst, 'reload schema';
