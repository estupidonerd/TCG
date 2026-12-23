-- ============================================================================
-- MEDALLAS POR FAMILIAS (1.3.C): niveles, títulos con marca y color, y nombre automático.
--
-- Cada nivel SIGUE siendo una fila de medals: la evaluación, la entrega, la animación, la destacada y la carta de
-- recompensa de 1.3 no cambian. Encima va una capa:
--   medal_families   la familia (Coleccionista, Beta...): nombre, ícono base (un archivo por familia), tipo de regla,
--                    parámetros fijos y cuál es el campo que varía por nivel (threshold hoy; rank más adelante). Sin campo
--                    que varíe, la familia tiene un solo nivel.
--   medal_titles     la lista global de títulos (Gran, Experto, Maestro, Estúpido): nombre, marca (una imagen), color
--                    (un token de la paleta, o hex solo si es personalizado) e intensidad. Incluye la fila «Sin título».
--   medals           suma family_id, level_value, level_order, starts_title_id, manual_name, level_active (el
--                    interruptor del nivel) y los calculados title_id y group_number. medals.name sigue siendo el nombre
--                    mostrado; medals.is_active = nivel activo Y familia activa.
--
-- Nombre automático (medal_family_recompute): «[título] [familia] [número]». Dentro de cada grupo (desde un nivel que
-- empieza un título hasta el siguiente que empieza otro) el primero va sin número y los demás con II, III... Un nombre
-- manual reemplaza solo el texto. Un nivel desactivado conserva su número.
--
-- Funciones: las del admin (solo service_role) admin_save_medal_family, admin_reevaluate_medal_family,
-- admin_save_medal_title y admin_delete_medal_title. admin_save_medal se CONSERVA (misma firma y mensajes): una medalla
-- nueva queda en su propia familia de un nivel, y una de una familia de varios niveles se rechaza. Las del jugador
-- (get_my_medals, get_my_medal_status, get_featured_medals) devuelven además familia, nivel, número, marca y color;
-- get_featured_medals se borra y se vuelve a crear porque cambia sus columnas (las de antes siguen iguales y primero).
--
-- Lo que ya existía: Coleccionista I, II y III pasan a ser una familia («Coleccionista», «Coleccionista II»,
-- «Coleccionista III») y cada una de las demás, una familia de un nivel. Se conservan los id, las medallas otorgadas, la
-- destacada, las cartas de recompensa y lo desactivado. No se evalúa nada: nadie gana ni pierde una medalla.
--
-- Lectura: las tablas nuevas NO se leen desde el navegador (RLS, sin política y sin GRANT para anon ni authenticated).
-- Rollback: supabase/rollback/medallas_familias_rollback.sql.
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase (primero en el proyecto de pruebas).
-- ============================================================================

begin;

-- Foto de lo que la migración NO puede cambiar.
create temp table _familias_otorgadas on commit drop as select * from public.user_medals;
create temp table _familias_destacadas on commit drop as select id, featured_medal_id from public.profiles;
create temp table _familias_medallas on commit drop as
  select id, slug, description, is_automatic, auto_rule, reward_card_id, is_active, sort_order from public.medals;

-- ----------------------------------------------------------------------------
-- TABLAS
-- ----------------------------------------------------------------------------
create table public.medal_titles (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  is_base boolean not null default false,
  mark_url text,
  color_token text not null default 'auto',
  color_hex text,
  intensity integer not null default 100,
  sort_order integer not null default 0,
  created_at timestamptz not null default public.game_now(),
  updated_at timestamptz not null default public.game_now(),
  constraint medal_titles_name_len check (char_length(btrim(name)) between 1 and 30),
  constraint medal_titles_color check (color_token in ('sin_tinte', 'auto', 'noche', 'violeta', 'rojo', 'amarillo', 'acierto', 'custom')),
  constraint medal_titles_color_hex check (
    (color_token = 'custom' and color_hex is not null and color_hex ~ '^#[0-9a-fA-F]{6}$')
    or (color_token <> 'custom' and color_hex is null)
  ),
  constraint medal_titles_intensity check (intensity between 0 and 100),
  constraint medal_titles_base check (mark_url is null or not is_base),
  constraint medal_titles_sin_tinte check (color_token <> 'sin_tinte' or is_base),
  constraint medal_titles_mark_url check (
    mark_url is null or (char_length(mark_url) <= 500 and (
      mark_url ~ '^/marcas-titulos/[a-z0-9-]+\.(png|webp)$'
      or mark_url ~ '^https?://[^[:space:]]+/storage/v1/object/public/card-images/medals/[0-9a-f-]{36}\.(png|webp)$'))
  )
);
create unique index medal_titles_one_base on public.medal_titles (is_base) where is_base;

comment on table public.medal_titles is
  'Títulos de las medallas (lista global, se edita desde /admin/medallas). La fila is_base es «Sin título»: no suma nombre ni marca.';

create table public.medal_families (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique,
  name text not null,
  icon_url text,
  rule_type text,
  rule_params jsonb not null default '{}'::jsonb,
  level_field text,
  is_active boolean not null default true,
  sort_order integer not null default 0,
  created_at timestamptz not null default public.game_now(),
  updated_at timestamptz not null default public.game_now(),
  constraint medal_families_name_len check (char_length(btrim(name)) between 1 and 60),
  constraint medal_families_slug_format check (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
  constraint medal_families_params check (jsonb_typeof(rule_params) = 'object'),
  constraint medal_families_level_field check (level_field is null or level_field in ('threshold', 'rank'))
);

comment on table public.medal_families is
  'Familias de medallas: el ícono base y la regla que comparten sus niveles (filas de medals). rule_type nulo = manual.';

alter table public.medals
  add column family_id uuid references public.medal_families (id) on delete restrict,
  add column level_value integer,
  add column level_order integer not null default 1,
  add column group_number integer not null default 1,
  add column starts_title_id uuid references public.medal_titles (id) on delete restrict,
  add column title_id uuid references public.medal_titles (id) on delete restrict,
  add column manual_name text,
  add column level_active boolean not null default true,
  add column before_name text,
  add column before_icon_url text,
  add constraint medals_level_value check (level_value is null or level_value >= 1),
  add constraint medals_manual_name_len check (manual_name is null or char_length(btrim(manual_name)) between 1 and 60);

create index medals_family_idx on public.medals (family_id);

comment on column public.medals.level_value is 'El valor del nivel dentro de su familia (por ejemplo, el umbral de cartas).';
comment on column public.medals.starts_title_id is 'Desde este nivel empieza un título (hasta el siguiente nivel que empiece otro).';
comment on column public.medals.title_id is 'Calculado: el título que le toca a este nivel.';
comment on column public.medals.group_number is 'Calculado: su posición dentro del grupo del título (1 no muestra número).';
comment on column public.medals.level_active is 'El interruptor del nivel. is_active = level_active y familia activa.';
comment on column public.medals.before_name is 'El nombre que tenía antes de las familias (para el rollback).';
comment on column public.medals.before_icon_url is 'El ícono que tenía antes de las familias (para el rollback).';

alter table public.medal_titles enable row level security;
alter table public.medal_families enable row level security;
revoke all on table public.medal_titles from public, anon, authenticated;
revoke all on table public.medal_families from public, anon, authenticated;
grant all on table public.medal_titles to service_role;
grant all on table public.medal_families to service_role;

-- Los títulos de fábrica. Las marcas son archivos del proyecto (public/marcas-titulos) hasta que se suban otras.
insert into public.medal_titles (name, is_base, mark_url, color_token, sort_order) values
  ('Sin título', true, null, 'sin_tinte', 10),
  ('Gran', false, '/marcas-titulos/gran.webp', 'acierto', 20),
  ('Experto', false, '/marcas-titulos/experto.webp', 'rojo', 30),
  ('Maestro', false, '/marcas-titulos/maestro.webp', 'violeta', 40),
  ('Estúpido', false, '/marcas-titulos/estupido.webp', 'amarillo', 50);

-- ----------------------------------------------------------------------------
-- NOMBRE, ÍCONO Y REGLA DE CADA NIVEL
-- ----------------------------------------------------------------------------

-- El campo de la regla que cambia de un nivel a otro. Nulo: la familia tiene un solo nivel.
create or replace function public.medal_rule_level_field(p_type text)
returns text
language sql
immutable
security definer
set search_path = public
as $$
  select case p_type when 'card_count' then 'threshold' else null end;
$$;

-- Recalcula TODOS los niveles de una familia: orden, número, título, nombre mostrado, ícono, regla y si están activos.
-- Se llama al guardar cualquier cambio de la familia o de un título.
create or replace function public.medal_family_recompute(p_family_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_family public.medal_families%rowtype;
  v_base uuid;
  v_long text;
begin
  select * into v_family from public.medal_families where id = p_family_id;
  if not found then
    return;
  end if;
  select id into v_base from public.medal_titles where is_base;

  with ordered as (
    select m.id, m.starts_title_id,
           row_number() over (
             order by case when v_family.level_field = 'rank' then -m.level_value else m.level_value end nulls first,
                      m.created_at, m.id) as ord
    from public.medals m
    where m.family_id = p_family_id
  ), grouped as (
    select o.*, count(o.starts_title_id) over (order by o.ord) as grp from ordered o
  ), numbered as (
    select g.id, g.ord,
           row_number() over (partition by g.grp order by g.ord) as num,
           first_value(g.starts_title_id) over (partition by g.grp order by g.ord) as title
    from grouped g
  )
  update public.medals m
  set level_order = n.ord,
      group_number = n.num,
      title_id = coalesce(n.title, v_base)
  from numbered n
  where m.id = n.id;

  select string_agg(x.nombre, ', ') into v_long
  from (
    select coalesce(m.manual_name, concat_ws(' ', case when t.is_base then null else t.name end, v_family.name,
                    case when m.group_number > 1 then to_char(m.group_number, 'FMRN') end)) as nombre
    from public.medals m
    join public.medal_titles t on t.id = m.title_id
    where m.family_id = p_family_id
  ) x
  where char_length(x.nombre) > 60;
  if v_long is not null then
    raise exception 'Hay un nombre de medalla que pasa de 60 letras: %', v_long;
  end if;

  update public.medals m
  set name = coalesce(m.manual_name, concat_ws(' ', case when t.is_base then null else t.name end, v_family.name,
                      case when m.group_number > 1 then to_char(m.group_number, 'FMRN') end)),
      icon_url = v_family.icon_url,
      is_automatic = v_family.rule_type is not null,
      auto_rule = case
        when v_family.rule_type is null then null
        else v_family.rule_params
             || jsonb_build_object('type', v_family.rule_type)
             || case when v_family.level_field is null then '{}'::jsonb
                     else jsonb_build_object(v_family.level_field, m.level_value) end
      end,
      is_active = v_family.is_active and m.level_active,
      updated_at = public.game_now()
  from public.medal_titles t
  where m.family_id = p_family_id and t.id = m.title_id;
end;
$$;

-- Para una medalla guardada con admin_save_medal (o una de antes de las familias): le crea su familia de un nivel, o
-- actualiza la que ya tiene. Una familia de varios niveles no se puede editar así.
create or replace function public.medal_family_sync_from_level(p_medal_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_medal public.medals%rowtype;
  v_type text;
  v_field text;
  v_params jsonb;
  v_family uuid;
  v_slug text;
begin
  select * into v_medal from public.medals where id = p_medal_id for update;
  if not found then
    return;
  end if;
  v_type := case when v_medal.is_automatic then v_medal.auto_rule ->> 'type' end;
  v_field := public.medal_rule_level_field(v_type);
  v_params := case when v_type is null then '{}'::jsonb else (v_medal.auto_rule - 'type') - coalesce(v_field, 'type') end;

  if v_medal.family_id is null then
    v_slug := v_medal.slug;
    if exists (select 1 from public.medal_families where slug = v_slug) then
      v_slug := v_slug || '-' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 6);
    end if;
    insert into public.medal_families (slug, name, icon_url, rule_type, rule_params, level_field, sort_order)
    values (v_slug, v_medal.name, v_medal.icon_url, v_type, v_params, v_field, v_medal.sort_order)
    returning id into v_family;
  else
    v_family := v_medal.family_id;
    if (select count(*) from public.medals where family_id = v_family) > 1 then
      raise exception 'Esa medalla es un nivel de una familia: edítala desde su familia.';
    end if;
    update public.medal_families
    set name = v_medal.name, icon_url = v_medal.icon_url, rule_type = v_type, rule_params = v_params, level_field = v_field,
        is_active = true, sort_order = v_medal.sort_order, updated_at = public.game_now()
    where id = v_family;
  end if;

  update public.medals
  set family_id = v_family,
      level_value = case when v_field is null then null else (v_medal.auto_rule ->> v_field)::integer end,
      level_order = 1,
      group_number = 1,
      starts_title_id = null,
      title_id = (select id from public.medal_titles where is_base),
      manual_name = null,
      level_active = v_medal.is_active
  where id = p_medal_id;
end;
$$;

-- admin_save_medal: la de 1.3, con la misma firma y los mismos mensajes. Al final deja la medalla en su familia.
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

  perform public.medal_family_sync_from_level(v_id);

  -- La marca de la carta refleja si alguna medalla la tiene de recompensa (la nueva y la anterior).
  update public.cards c
  set is_medal_reward = exists (select 1 from public.medals m where m.reward_card_id = c.id)
  where c.id in (v_reward, v_old.reward_card_id)
    and c.is_medal_reward is distinct from exists (select 1 from public.medals m where m.reward_card_id = c.id);

  return v_id;
end;
$$;

-- ----------------------------------------------------------------------------
-- ADMIN DE FAMILIAS Y TÍTULOS (solo service_role)
-- ----------------------------------------------------------------------------

-- Crea (p_id nulo) o edita una familia con TODOS sus niveles. p_data: name, icon_url, rule_type (nulo = manual),
-- rule_params, is_active, sort_order, levels: [{id?, value?, starts_title_id?, manual_name?, description?,
-- reward_card_id?, is_active?}]. Los niveles no se borran: la lista tiene que traer todos los que ya existen.
create or replace function public.admin_save_medal_family(p_id uuid, p_data jsonb)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_name text := btrim(coalesce(p_data ->> 'name', ''));
  v_icon text := nullif(btrim(coalesce(p_data ->> 'icon_url', '')), '');
  v_type text := nullif(btrim(coalesce(p_data ->> 'rule_type', '')), '');
  v_params jsonb := case when jsonb_typeof(p_data -> 'rule_params') = 'object' then p_data -> 'rule_params' else '{}'::jsonb end;
  v_levels jsonb := p_data -> 'levels';
  v_field text;
  v_active boolean;
  v_sort integer;
  v_id uuid;
  v_base text;
  v_slug text;
  v_level jsonb;
  v_level_id uuid;
  v_value integer;
  v_title uuid;
  v_manual text;
  v_desc text;
  v_reward uuid;
  v_old_reward uuid;
  v_rewards uuid[] := '{}';
  v_values integer[] := '{}';
  v_titles uuid[] := '{}';
  v_ids uuid[] := '{}';
  v_rule jsonb;
begin
  if p_data is null or jsonb_typeof(p_data) <> 'object' then
    raise exception 'Faltan los datos de la familia.';
  end if;
  if char_length(v_name) < 1 or char_length(v_name) > 60 then
    raise exception 'El nombre es obligatorio y puede tener hasta 60 letras.';
  end if;
  if v_icon is not null and (char_length(v_icon) > 500
     or v_icon !~ '^https?://[^[:space:]]+/storage/v1/object/public/card-images/medals/[0-9a-f-]{36}\.(png|jpg|webp)$') then
    raise exception 'El ícono tiene que ser un archivo subido a la carpeta de medallas.';
  end if;
  if v_type is not null and public.medal_rule_trigger(v_type) = 'none' then
    raise exception 'Ese tipo de regla no existe.';
  end if;
  v_field := public.medal_rule_level_field(v_type);
  if v_type is null then v_params := '{}'::jsonb; end if;
  v_params := (v_params - 'type') - coalesce(v_field, 'type');
  v_active := case when jsonb_typeof(p_data -> 'is_active') = 'boolean' then (p_data ->> 'is_active')::boolean else true end;
  v_sort := case when jsonb_typeof(p_data -> 'sort_order') = 'number' then (p_data ->> 'sort_order')::numeric::integer else 0 end;
  if v_sort < 0 or v_sort > 10000 then
    raise exception 'El orden tiene que ser un número entre 0 y 10000.';
  end if;
  if jsonb_typeof(v_levels) is distinct from 'array' or jsonb_array_length(v_levels) < 1 then
    raise exception 'Agrega al menos un nivel.';
  end if;
  if jsonb_array_length(v_levels) > 100 then
    raise exception 'Una familia puede tener hasta 100 niveles.';
  end if;
  if v_field is null and jsonb_array_length(v_levels) > 1 then
    raise exception 'Con ese tipo de regla la familia tiene un solo nivel.';
  end if;

  if p_id is null then
    v_base := btrim(regexp_replace(translate(lower(v_name), 'áéíóúüñ', 'aeiouun'), '[^a-z0-9]+', '-', 'g'), '-');
    if v_base = '' then v_base := 'familia'; end if;
    v_slug := v_base;
    if exists (select 1 from public.medal_families where slug = v_slug) then
      v_slug := v_base || '-' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 6);
    end if;
    insert into public.medal_families (slug, name, icon_url, rule_type, rule_params, level_field, is_active, sort_order)
    values (v_slug, v_name, v_icon, v_type, v_params, v_field, v_active, v_sort)
    returning id into v_id;
  else
    select slug into v_slug from public.medal_families where id = p_id for update;
    if not found then
      raise exception 'Esa familia no existe.';
    end if;
    v_id := p_id;
    update public.medal_families
    set name = v_name, icon_url = v_icon, rule_type = v_type, rule_params = v_params, level_field = v_field,
        is_active = v_active, sort_order = v_sort, updated_at = public.game_now()
    where id = v_id;
  end if;

  for v_level in select e from jsonb_array_elements(v_levels) e loop
    if jsonb_typeof(v_level) <> 'object' then
      raise exception 'Faltan los datos de un nivel.';
    end if;
    v_level_id := nullif(v_level ->> 'id', '')::uuid;
    v_old_reward := null;
    if v_level_id is not null then
      select reward_card_id into v_old_reward from public.medals where id = v_level_id and family_id = v_id for update;
      if not found or v_level_id = any (v_ids) then
        raise exception 'Ese nivel no es de esta familia.';
      end if;
    end if;

    v_value := null;
    if v_field is not null then
      if (v_level ->> 'value') is null or (v_level ->> 'value') !~ '^[0-9]{1,6}$' or (v_level ->> 'value')::integer < 1 then
        raise exception 'Cada nivel necesita un número entero mayor que cero.';
      end if;
      v_value := (v_level ->> 'value')::integer;
      if v_value = any (v_values) then
        raise exception 'Hay dos niveles con el mismo valor.';
      end if;
      v_values := v_values || v_value;
    end if;

    v_title := nullif(v_level ->> 'starts_title_id', '')::uuid;
    if v_title is not null then
      if not exists (select 1 from public.medal_titles where id = v_title and not is_base) then
        raise exception 'Ese título no existe.';
      end if;
      if v_title = any (v_titles) then
        raise exception 'Un título solo puede empezar una vez en la familia.';
      end if;
      v_titles := v_titles || v_title;
    end if;

    v_manual := nullif(btrim(coalesce(v_level ->> 'manual_name', '')), '');
    if v_manual is not null and char_length(v_manual) > 60 then
      raise exception 'El nombre es obligatorio y puede tener hasta 60 letras.';
    end if;
    v_desc := nullif(btrim(coalesce(v_level ->> 'description', '')), '');
    if v_desc is not null and char_length(v_desc) > 300 then
      raise exception 'La descripción puede tener hasta 300 letras.';
    end if;
    v_reward := nullif(v_level ->> 'reward_card_id', '')::uuid;
    if v_reward is not null and not exists (select 1 from public.cards where id = v_reward) then
      raise exception 'La carta de recompensa no existe.';
    end if;

    v_rule := case when v_type is null then null
                   else v_params || jsonb_build_object('type', v_type)
                        || case when v_field is null then '{}'::jsonb else jsonb_build_object(v_field, v_value) end end;
    if v_type is not null then
      if not public.medal_rule_valid(v_rule) then
        raise exception 'La regla de la medalla no es válida.';
      end if;
      if v_type = 'specific_cards' and exists (
        select 1 from jsonb_array_elements_text(v_rule -> 'card_ids') e (card_id)
        where not exists (select 1 from public.cards c where c.id = e.card_id::uuid)
      ) then
        raise exception 'Una de las cartas de la regla no existe.';
      end if;
    end if;

    if v_level_id is null then
      insert into public.medals (slug, name, description, is_automatic, auto_rule, reward_card_id, sort_order, family_id,
                                 level_value, starts_title_id, manual_name, level_active)
      values (v_slug || '-' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 8), v_name, v_desc, v_type is not null, v_rule,
              v_reward, v_sort, v_id, v_value, v_title, v_manual,
              case when jsonb_typeof(v_level -> 'is_active') = 'boolean' then (v_level ->> 'is_active')::boolean else true end)
      returning id into v_level_id;
    else
      update public.medals
      set description = v_desc, reward_card_id = v_reward, sort_order = v_sort, level_value = v_value,
          starts_title_id = v_title, manual_name = v_manual,
          level_active = case when jsonb_typeof(v_level -> 'is_active') = 'boolean' then (v_level ->> 'is_active')::boolean else true end
      where id = v_level_id;
    end if;
    v_ids := v_ids || v_level_id;
    v_rewards := v_rewards || array[v_reward, v_old_reward];
  end loop;

  if exists (select 1 from public.medals where family_id = v_id and not (id = any (v_ids))) then
    raise exception 'Los niveles no se borran: desactívalos.';
  end if;

  perform public.medal_family_recompute(v_id);

  update public.cards c
  set is_medal_reward = exists (select 1 from public.medals m where m.reward_card_id = c.id)
  where c.id = any (v_rewards)
    and c.is_medal_reward is distinct from exists (select 1 from public.medals m where m.reward_card_id = c.id);

  return v_id;
end;
$$;

-- «Volver a evaluar ahora» de una familia: revisa a todos los jugadores contra cada nivel activo (sea de colección o por
-- fechas) y otorga lo que ya cumplen y no tienen. Una falla con un jugador no detiene a los demás.
create or replace function public.admin_reevaluate_medal_family(p_family_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_family public.medal_families%rowtype;
  v_medal record;
  v_player record;
  v_checked integer := 0;
  v_awarded integer := 0;
  v_failed integer := 0;
begin
  select * into v_family from public.medal_families where id = p_family_id;
  if not found then
    raise exception 'Esa familia no existe.';
  end if;
  if not v_family.is_active then
    raise exception 'Esa familia está desactivada.';
  end if;
  if v_family.rule_type is null then
    raise exception 'Las medallas manuales no se revisan: se otorgan a mano.';
  end if;

  select count(*) into v_checked from public.profiles;
  for v_medal in
    select id, auto_rule from public.medals where family_id = p_family_id and is_active order by level_order, id
  loop
    for v_player in
      select p.id from public.profiles p
      where not exists (select 1 from public.user_medals um where um.user_id = p.id and um.medal_id = v_medal.id)
      order by p.created_at, p.id
    loop
      begin
        if public.medal_rule_met(v_player.id, v_medal.auto_rule) and public.award_medal(v_player.id, v_medal.id, null) then
          v_awarded := v_awarded + 1;
        end if;
      exception when others then
        v_failed := v_failed + 1;
      end;
    end loop;
  end loop;

  return jsonb_build_object('checked', v_checked, 'awarded', v_awarded, 'failed', v_failed);
end;
$$;

-- Crea (p_id nulo) o edita un título. p_data: name, mark_url, color_token, color_hex, intensity, sort_order. En «Sin
-- título» solo cambian el color y la intensidad. Al guardar se recalculan las familias.
create or replace function public.admin_save_medal_title(p_id uuid, p_data jsonb)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_old public.medal_titles%rowtype;
  v_name text := btrim(coalesce(p_data ->> 'name', ''));
  v_mark text := nullif(btrim(coalesce(p_data ->> 'mark_url', '')), '');
  v_token text := coalesce(nullif(p_data ->> 'color_token', ''), 'auto');
  v_hex text := nullif(btrim(coalesce(p_data ->> 'color_hex', '')), '');
  v_intensity integer;
  v_sort integer;
  v_base boolean := false;
  v_id uuid;
  v_family record;
begin
  if p_data is null or jsonb_typeof(p_data) <> 'object' then
    raise exception 'Faltan los datos del título.';
  end if;
  if p_id is not null then
    select * into v_old from public.medal_titles where id = p_id for update;
    if not found then
      raise exception 'Ese título no existe.';
    end if;
    v_base := v_old.is_base;
  end if;
  if v_base then
    v_name := v_old.name;
    v_mark := null;
  else
    if char_length(v_name) < 1 or char_length(v_name) > 30 then
      raise exception 'El nombre del título es obligatorio y puede tener hasta 30 letras.';
    end if;
    if exists (select 1 from public.medal_titles where not is_base and lower(name) = lower(v_name) and id is distinct from p_id) then
      raise exception 'Ya hay un título con ese nombre.';
    end if;
  end if;
  if v_mark is not null and not (char_length(v_mark) <= 500 and (
       v_mark ~ '^/marcas-titulos/[a-z0-9-]+\.(png|webp)$'
       or v_mark ~ '^https?://[^[:space:]]+/storage/v1/object/public/card-images/medals/[0-9a-f-]{36}\.(png|webp)$')) then
    raise exception 'La marca tiene que ser un archivo subido a la carpeta de medallas.';
  end if;
  if v_token not in ('sin_tinte', 'auto', 'noche', 'violeta', 'rojo', 'amarillo', 'acierto', 'custom')
     or (v_token = 'sin_tinte' and not v_base) then
    raise exception 'Elige un color de la lista.';
  end if;
  if v_token = 'custom' then
    if v_hex is null or v_hex !~ '^#[0-9a-fA-F]{6}$' then
      raise exception 'El color personalizado va como #RRGGBB.';
    end if;
  else
    v_hex := null;
  end if;
  v_intensity := case when jsonb_typeof(p_data -> 'intensity') = 'number' then (p_data ->> 'intensity')::numeric::integer else 100 end;
  if v_intensity < 0 or v_intensity > 100 then
    raise exception 'La intensidad va de 0 a 100.';
  end if;
  v_sort := case when jsonb_typeof(p_data -> 'sort_order') = 'number' then (p_data ->> 'sort_order')::numeric::integer
                 else coalesce(v_old.sort_order, 0) end;
  if v_sort < 0 or v_sort > 10000 then
    raise exception 'El orden tiene que ser un número entre 0 y 10000.';
  end if;

  if p_id is null then
    insert into public.medal_titles (name, mark_url, color_token, color_hex, intensity, sort_order)
    values (v_name, v_mark, v_token, v_hex, v_intensity, v_sort)
    returning id into v_id;
  else
    v_id := p_id;
    update public.medal_titles
    set name = v_name, mark_url = v_mark, color_token = v_token, color_hex = v_hex, intensity = v_intensity,
        sort_order = v_sort, updated_at = public.game_now()
    where id = v_id;
  end if;

  for v_family in select id from public.medal_families order by id loop
    perform public.medal_family_recompute(v_family.id);
  end loop;
  return v_id;
end;
$$;

-- Borra un título que ningún nivel usa. «Sin título» no se borra.
create or replace function public.admin_delete_medal_title(p_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_title public.medal_titles%rowtype;
begin
  select * into v_title from public.medal_titles where id = p_id for update;
  if not found then
    raise exception 'Ese título no existe.';
  end if;
  if v_title.is_base then
    raise exception '«Sin título» no se puede borrar.';
  end if;
  if exists (select 1 from public.medals where starts_title_id = p_id or title_id = p_id) then
    raise exception 'Ese título lo usa una familia: quítalo de sus niveles primero.';
  end if;
  delete from public.medal_titles where id = p_id;
end;
$$;

-- ----------------------------------------------------------------------------
-- LO QUE VE EL JUGADOR: lo de 1.3 más familia, nivel, número, marca y color.
-- ----------------------------------------------------------------------------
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
           'is_featured', (v_featured is not null and v_featured = m.id),
           'family_id', m.family_id,
           'family_name', f.name,
           'level_order', m.level_order,
           'group_number', m.group_number,
           'mark_url', t.mark_url,
           'color_token', coalesce(t.color_token, 'sin_tinte'),
           'color_hex', t.color_hex,
           'intensity', coalesce(t.intensity, 100))
         order by um.awarded_at desc, m.sort_order, m.level_order desc, m.id), '[]'::jsonb)
    into v_medals
  from public.user_medals um
  join public.medals m on m.id = um.medal_id
  left join public.medal_families f on f.id = m.family_id
  left join public.medal_titles t on t.id = m.title_id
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

  select jsonb_build_object('id', m.id, 'name', m.name, 'icon_url', m.icon_url,
                            'is_featured', coalesce(p.featured_medal_id = m.id, false),
                            'color_token', coalesce(t.color_token, 'sin_tinte'),
                            'color_hex', t.color_hex,
                            'intensity', coalesce(t.intensity, 100))
    into v_header
  from public.user_medals um
  join public.medals m on m.id = um.medal_id
  join public.profiles p on p.id = um.user_id
  left join public.medal_titles t on t.id = m.title_id
  where um.user_id = v_uid
  order by coalesce(p.featured_medal_id = m.id, false) desc, um.awarded_at desc, m.sort_order, m.level_order desc, m.id
  limit 1;

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', m.id,
           'name', m.name,
           'description', m.description,
           'icon_url', m.icon_url,
           'reward_card', case when m.reward_card_id is null then null
                               else public.medal_reward_card_json(v_uid, m.reward_card_id) end,
           'group_number', m.group_number,
           'mark_url', t.mark_url,
           'color_token', coalesce(t.color_token, 'sin_tinte'),
           'color_hex', t.color_hex,
           'intensity', coalesce(t.intensity, 100))
         order by um.awarded_at, m.sort_order, m.level_order, m.id), '[]'::jsonb)
    into v_unseen
  from public.user_medals um
  join public.medals m on m.id = um.medal_id
  left join public.medal_titles t on t.id = m.title_id
  where um.user_id = v_uid and um.seen_at is null;

  return jsonb_build_object('header', v_header, 'unseen', v_unseen);
end;
$$;

drop function public.get_featured_medals(uuid[]);
create function public.get_featured_medals(p_user_ids uuid[])
returns table (user_id uuid, medal_id uuid, name text, icon_url text, family_id uuid, level_order integer,
               group_number integer, mark_url text, color_token text, color_hex text, intensity integer)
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
    select p.id, m.id, m.name, m.icon_url, m.family_id, m.level_order, m.group_number, t.mark_url,
           coalesce(t.color_token, 'sin_tinte'), t.color_hex, coalesce(t.intensity, 100)
    from public.profiles p
    join public.medals m on m.id = p.featured_medal_id
    left join public.medal_titles t on t.id = m.title_id
    where p.id = any (coalesce(p_user_ids, '{}'::uuid[]))
      and exists (select 1 from public.user_medals um where um.user_id = p.id and um.medal_id = m.id);
end;
$$;

-- ----------------------------------------------------------------------------
-- PERMISOS DE LAS FUNCIONES NUEVAS (y de la que se volvió a crear)
-- ----------------------------------------------------------------------------
revoke execute on function public.medal_rule_level_field(text) from public, anon, authenticated;
revoke execute on function public.medal_family_recompute(uuid) from public, anon, authenticated;
revoke execute on function public.medal_family_sync_from_level(uuid) from public, anon, authenticated;
revoke execute on function public.admin_save_medal_family(uuid, jsonb) from public, anon, authenticated;
revoke execute on function public.admin_reevaluate_medal_family(uuid) from public, anon, authenticated;
revoke execute on function public.admin_save_medal_title(uuid, jsonb) from public, anon, authenticated;
revoke execute on function public.admin_delete_medal_title(uuid) from public, anon, authenticated;
revoke execute on function public.get_featured_medals(uuid[]) from public, anon, authenticated;

grant execute on function public.medal_rule_level_field(text) to service_role;
grant execute on function public.medal_family_recompute(uuid) to service_role;
grant execute on function public.medal_family_sync_from_level(uuid) to service_role;
grant execute on function public.admin_save_medal_family(uuid, jsonb) to service_role;
grant execute on function public.admin_reevaluate_medal_family(uuid) to service_role;
grant execute on function public.admin_save_medal_title(uuid, jsonb) to service_role;
grant execute on function public.admin_delete_medal_title(uuid) to service_role;
grant execute on function public.get_featured_medals(uuid[]) to authenticated, service_role;

-- ----------------------------------------------------------------------------
-- LO QUE YA EXISTÍA
-- ----------------------------------------------------------------------------
update public.medals set before_name = name, before_icon_url = icon_url, level_active = is_active;

do $migrar$
declare
  v_base uuid;
  v_family uuid;
  v_medal record;
begin
  select id into v_base from public.medal_titles where is_base;

  -- Coleccionista I, II y III: una sola familia. El ícono es el primero que haya, empezando por el nivel I.
  if exists (select 1 from public.medals
             where slug in ('coleccionista-i', 'coleccionista-ii', 'coleccionista-iii') and auto_rule ->> 'type' = 'card_count') then
    insert into public.medal_families (slug, name, icon_url, rule_type, level_field, sort_order)
    select 'coleccionista', 'Coleccionista',
           (select icon_url from public.medals
            where slug in ('coleccionista-i', 'coleccionista-ii', 'coleccionista-iii') and auto_rule ->> 'type' = 'card_count'
              and icon_url is not null
            order by (auto_rule ->> 'threshold')::integer limit 1),
           'card_count', 'threshold',
           (select min(sort_order) from public.medals
            where slug in ('coleccionista-i', 'coleccionista-ii', 'coleccionista-iii') and auto_rule ->> 'type' = 'card_count')
    returning id into v_family;

    -- Si alguno se había renombrado a mano, ese nombre se conserva como nombre manual.
    update public.medals
    set family_id = v_family,
        level_value = (auto_rule ->> 'threshold')::integer,
        manual_name = case
          when name = case slug when 'coleccionista-i' then 'Coleccionista I'
                                when 'coleccionista-ii' then 'Coleccionista II'
                                else 'Coleccionista III' end then null
          else name end
    where slug in ('coleccionista-i', 'coleccionista-ii', 'coleccionista-iii') and auto_rule ->> 'type' = 'card_count';

    perform public.medal_family_recompute(v_family);
  end if;

  -- Las demás: cada una, su familia de un nivel (mismo nombre, ícono, regla y estado).
  for v_medal in select id from public.medals where family_id is null order by sort_order, created_at, id loop
    perform public.medal_family_sync_from_level(v_medal.id);
  end loop;
end
$migrar$;

-- ----------------------------------------------------------------------------
-- AUTOVERIFICACIÓN: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  f text;
  v_internas text[] := array[
    'public.medal_rule_level_field(text)', 'public.medal_family_recompute(uuid)', 'public.medal_family_sync_from_level(uuid)',
    'public.admin_save_medal(uuid, jsonb)', 'public.admin_save_medal_family(uuid, jsonb)',
    'public.admin_reevaluate_medal_family(uuid)', 'public.admin_save_medal_title(uuid, jsonb)',
    'public.admin_delete_medal_title(uuid)'
  ];
  v_jugador text[] := array['public.get_my_medals()', 'public.get_my_medal_status()', 'public.get_featured_medals(uuid[])'];
begin
  foreach f in array v_internas loop
    if has_function_privilege('anon', f, 'execute') or has_function_privilege('authenticated', f, 'execute')
       or not has_function_privilege('service_role', f, 'execute') then
      raise exception '% tiene que ser solo de service_role. Se deshace todo.', f;
    end if;
  end loop;
  foreach f in array v_jugador loop
    if has_function_privilege('anon', f, 'execute') or not has_function_privilege('authenticated', f, 'execute')
       or not has_function_privilege('service_role', f, 'execute') then
      raise exception '% tiene que ser de authenticated y service_role (nunca anon). Se deshace todo.', f;
    end if;
  end loop;
  if exists (
    select 1 from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
    where p.oid = any (select unnest(v_internas || v_jugador)::regprocedure::oid) and x.grantee = 0 and x.privilege_type = 'EXECUTE'
  ) then
    raise exception 'Una función de medallas tiene EXECUTE para PUBLIC. Se deshace todo.';
  end if;
  if exists (
    select 1 from pg_proc p
    where p.oid = any (select unnest(v_internas || v_jugador)::regprocedure::oid)
      and (not p.prosecdef or p.proconfig is distinct from array['search_path=public'])
  ) then
    raise exception 'Una función de medallas no es SECURITY DEFINER con search_path fijo. Se deshace todo.';
  end if;

  if (select count(*) from pg_class c where c.oid in ('public.medal_titles'::regclass, 'public.medal_families'::regclass) and c.relrowsecurity) <> 2 then
    raise exception 'Las tablas nuevas no tienen RLS. Se deshace todo.';
  end if;
  if has_table_privilege('anon', 'public.medal_titles', 'select, insert, update, delete')
     or has_table_privilege('authenticated', 'public.medal_titles', 'select, insert, update, delete')
     or has_table_privilege('anon', 'public.medal_families', 'select, insert, update, delete')
     or has_table_privilege('authenticated', 'public.medal_families', 'select, insert, update, delete')
     or has_any_column_privilege('anon', 'public.medals', 'select') or has_any_column_privilege('authenticated', 'public.medals', 'select')
     or exists (select 1 from pg_policy where polrelid in ('public.medal_titles'::regclass, 'public.medal_families'::regclass)) then
    raise exception 'Alguna tabla de medallas se puede usar desde el navegador. Se deshace todo.';
  end if;
  if not has_table_privilege('service_role', 'public.medal_titles', 'insert')
     or not has_table_privilege('service_role', 'public.medal_families', 'insert') then
    raise exception 'Faltan permisos de service_role en las tablas nuevas. Se deshace todo.';
  end if;

  -- Nadie pierde ni gana nada.
  if exists (select * from _familias_otorgadas except select * from public.user_medals)
     or exists (select * from public.user_medals except select * from _familias_otorgadas) then
    raise exception 'Cambiaron las medallas otorgadas. Se deshace todo.';
  end if;
  if exists (select id, featured_medal_id from _familias_destacadas except select id, featured_medal_id from public.profiles) then
    raise exception 'Cambió la medalla destacada de alguien. Se deshace todo.';
  end if;
  if exists (
    select id, slug, description, is_automatic, auto_rule, reward_card_id, is_active, sort_order from _familias_medallas
    except
    select id, slug, description, is_automatic, auto_rule, reward_card_id, is_active, sort_order from public.medals
  ) or (select count(*) from public.medals) <> (select count(*) from _familias_medallas) then
    raise exception 'Cambió una medalla en algo más que su nombre o su ícono. Se deshace todo.';
  end if;
  if exists (select 1 from public.medals where family_id is null or title_id is null) then
    raise exception 'Quedó una medalla sin familia. Se deshace todo.';
  end if;
  if (select count(*) from public.medal_titles) <> 5 then
    raise exception 'Los títulos de fábrica no quedaron como deben. Se deshace todo.';
  end if;
end
$verificar$;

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

notify pgrst, 'reload schema';
