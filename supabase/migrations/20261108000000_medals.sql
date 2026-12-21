-- ============================================================================
-- MEDALLAS (1.3), PARTE 1: tablas, reglas, funciones y semilla. SOLO ADITIVA: no reemplaza ninguna función que ya
-- existía (eso lo hace 20261109000000_medals_hooks.sql, que va después).
--
-- Nuevo:
--   medals           el catálogo (editable desde /admin/medallas). Una medalla es manual o automática; la automática
--                    lleva su regla en auto_rule (jsonb con "type" y el resto de campos). reward_card_id: la carta que
--                    se entrega junto con la medalla (puede ser una carta inactiva). is_active: una medalla
--                    desactivada no se entrega por ningún camino, y quien ya la tiene la conserva. NO se borran medallas.
--   user_medals      las medallas de cada jugador (clave user_id + medal_id). seen_at queda vacío al otorgarla y se
--                    llena después de mostrar la animación. note: texto opcional de las manuales.
--   cards.is_medal_reward       la carta es la recompensa de alguna medalla: nunca sale en sobres ni en el premio por
--                               defecto de las temporadas y cuenta como secreta (la segunda migración lo cablea).
--                               Se marca sola al elegirla como recompensa en /admin/medallas.
--   profiles.featured_medal_id  la medalla destacada del jugador (la ven los demás junto a su nombre). Solo se puede
--                               poner con set_featured_medal, que valida que el jugador la tenga: authenticated no
--                               tiene UPDATE sobre esta columna.
--
-- Reglas automáticas (despachador por "type"; sumar un tipo es una rama en medal_rule_valid, medal_rule_met y
-- medal_rule_trigger, más una entrada en lib/medals/rules.ts):
--   card_count      {"type": "card_count", "threshold": N}: N cartas DISTINTAS (cantidad mayor que 0, incluidas
--                   secretas, variantes e inactivas). Se revisa sola cuando cambia la colección.
--   specific_cards  {"type": "specific_cards", "card_ids": [...]}: el jugador tiene TODAS las cartas de la lista. Se
--                   revisa sola cuando cambia la colección.
--   time_window     {"type": "time_window", "start": "AAAA-MM-DD" o null, "end": "AAAA-MM-DD" o null}: se cumple si
--                   profiles.created_at cae en el rango; el día final cuenta completo (hasta las 23:59:59 de
--                   America/Bogota). NO se revisa sola: solo con admin_reevaluate_medal (el botón «Volver a evaluar
--                   ahora»).
--   Un tipo desconocido nunca se cumple y no se puede guardar.
--
-- Funciones internas (solo service_role):
--   medal_rule_trigger, medal_rule_valid, medal_rule_met, medal_reward_card_json, award_medal,
--   evaluate_collection_medals (el evaluador: nunca propaga un error, y una variable de sesión local a la
--   transacción evita la recursión cuando entregar la carta de una medalla vuelve a pasar por grant_cards_to_user;
--   repite la revisión hasta que no haya medallas nuevas, porque la carta de una medalla puede completar otra).
-- Funciones del admin (solo service_role, las llaman las acciones del servidor tras requireAdmin):
--   admin_save_medal, admin_give_medal, admin_revoke_medal, admin_reevaluate_medal.
-- Funciones del jugador (authenticated): get_my_medals, get_my_medal_status, mark_medal_seen, set_featured_medal,
--   get_featured_medals (la medalla destacada de otros jugadores, la única forma de verla).
--
-- Lectura: NINGUNA de las dos tablas se lee desde el navegador (ni anon ni authenticated, ni una sola columna): tienen RLS
-- activado, sin política y sin GRANT para ellos. Así ningún jugador, ni con la clave pública, ve el catálogo (nombres,
-- descripciones, íconos y reglas de medallas que no ganó) ni la nota que el admin deja al otorgar una medalla. Todo lo que el
-- jugador ve sale de funciones SECURITY DEFINER que devuelven solo lo suyo (get_my_medals, get_my_medal_status) o la
-- destacada de otro jugador ya validada (get_featured_medals). Solo service_role lee y escribe las tablas (el admin).
--
-- Semilla: Coleccionista I, II y III (25, 50 y 100 cartas), Beta (22 de octubre al 30 de noviembre de 2026),
-- Artista, Gran artista y Patreon (manuales). Sin ícono ni carta: se completan desde /admin/medallas.
-- Hora: game_now() (reloj de pruebas), nunca now(). No cambia ninguna función existente.
--
-- Rollback: supabase/rollback/medallas_rollback.sql (la segunda migración tiene el suyo:
-- medallas_hooks_rollback.sql, que se corre primero si ya está puesta).
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase (primero en el proyecto de pruebas).
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- TABLAS
-- ----------------------------------------------------------------------------
create table public.medals (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique,
  name text not null,
  description text,
  icon_url text,
  is_automatic boolean not null default false,
  auto_rule jsonb,
  reward_card_id uuid references public.cards (id) on delete set null,
  is_active boolean not null default true,
  sort_order integer not null default 0,
  created_at timestamptz not null default public.game_now(),
  updated_at timestamptz not null default public.game_now(),
  constraint medals_name_len check (char_length(btrim(name)) between 1 and 60),
  constraint medals_description_len check (description is null or char_length(description) <= 300),
  constraint medals_slug_format check (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
  constraint medals_rule_matches_kind check (
    (is_automatic and auto_rule is not null and jsonb_typeof(auto_rule) = 'object' and auto_rule ? 'type')
    or (not is_automatic and auto_rule is null)
  )
);

comment on table public.medals is
  'Catálogo de medallas (logros). Automáticas (auto_rule) o manuales. Nunca se borran: se desactivan (is_active). Se editan desde /admin/medallas.';
comment on column public.medals.auto_rule is
  'Regla de una medalla automática: jsonb con "type" y el resto de campos (card_count, specific_cards, time_window). Nulo en las manuales.';
comment on column public.medals.reward_card_id is
  'Carta que se entrega junto con la medalla (una copia). Puede ser una carta inactiva. La carta queda marcada is_medal_reward.';
comment on column public.medals.is_active is
  'Una medalla desactivada no se entrega por ningún camino; quien ya la tiene la conserva (con su carta) y puede seguir destacándola.';

create table public.user_medals (
  user_id uuid not null references auth.users (id) on delete cascade,
  medal_id uuid not null references public.medals (id) on delete restrict,
  awarded_at timestamptz not null default public.game_now(),
  note text,
  seen_at timestamptz,
  primary key (user_id, medal_id),
  constraint user_medals_note_len check (note is null or char_length(note) <= 300)
);

create index user_medals_medal_idx on public.user_medals (medal_id);

comment on table public.user_medals is
  'Las medallas de cada jugador. seen_at queda vacío al otorgarla y se llena cuando el jugador vio la animación de entrega.';
comment on column public.user_medals.note is
  'Nota opcional del admin en las medallas manuales (un enlace o un comentario). No se muestra al jugador.';

alter table public.cards add column is_medal_reward boolean not null default false;
comment on column public.cards.is_medal_reward is
  'La carta es la recompensa de alguna medalla: nunca sale en sobres ni en el premio por defecto de las temporadas, y cuenta como secreta (is_card_secret). Se marca sola al elegirla como recompensa en /admin/medallas.';

alter table public.profiles
  add column featured_medal_id uuid references public.medals (id) on delete set null;
comment on column public.profiles.featured_medal_id is
  'La medalla destacada del jugador, visible para los demás junto a su nombre. Solo se cambia con set_featured_medal (valida que la tenga).';

-- ----------------------------------------------------------------------------
-- RLS + GRANTS. Escribir solo por funciones o con service_role.
-- ----------------------------------------------------------------------------
alter table public.medals enable row level security;
alter table public.user_medals enable row level security;

-- Sin políticas a propósito: RLS activado y sin política deja las filas cerradas a anon y authenticated aunque algún día
-- alguien les diera un GRANT por error (la misma defensa doble de la tabla codes).
revoke all on table public.medals from public, anon, authenticated;
revoke all on table public.user_medals from public, anon, authenticated;
grant all on table public.medals to service_role;
grant all on table public.user_medals to service_role;

-- ----------------------------------------------------------------------------
-- REGLAS: validar, decir cuándo se revisa y comprobar si un jugador la cumple.
-- ----------------------------------------------------------------------------

-- Cuándo se revisa cada tipo: 'collection' = sola, cada vez que cambia la colección; 'on_demand' = solo con el botón
-- del admin; 'none' = tipo desconocido.
create or replace function public.medal_rule_trigger(p_type text)
returns text
language sql
immutable
security definer
set search_path = public
as $$
  select case p_type
           when 'card_count' then 'collection'
           when 'specific_cards' then 'collection'
           when 'time_window' then 'on_demand'
           else 'none'
         end;
$$;

-- La forma de una regla (no mira si las cartas existen: eso lo valida admin_save_medal).
create or replace function public.medal_rule_valid(p_rule jsonb)
returns boolean
language plpgsql
immutable
security definer
set search_path = public
as $$
declare
  v_type text;
  v_start text;
  v_end text;
  v_d1 date;
  v_d2 date;
  v_ids jsonb;
  v_n integer;
begin
  if p_rule is null or jsonb_typeof(p_rule) <> 'object' then
    return false;
  end if;
  v_type := p_rule ->> 'type';

  if v_type = 'card_count' then
    -- coalesce: con el umbral ausente las comparaciones dan nulo, y un nulo nunca debe pasar por una regla válida.
    return coalesce(
      jsonb_typeof(p_rule -> 'threshold') = 'number'
      and (p_rule ->> 'threshold') ~ '^[0-9]{1,6}$'
      and (p_rule ->> 'threshold')::integer >= 1,
      false);

  elsif v_type = 'time_window' then
    v_start := case when jsonb_typeof(p_rule -> 'start') = 'string' then p_rule ->> 'start' else null end;
    v_end := case when jsonb_typeof(p_rule -> 'end') = 'string' then p_rule ->> 'end' else null end;
    -- Un extremo ausente o nulo no tiene límite; si viene, tiene que ser una fecha AAAA-MM-DD válida.
    if p_rule ? 'start' and jsonb_typeof(p_rule -> 'start') not in ('string', 'null') then return false; end if;
    if p_rule ? 'end' and jsonb_typeof(p_rule -> 'end') not in ('string', 'null') then return false; end if;
    if v_start is not null then
      if v_start !~ '^\d{4}-\d{2}-\d{2}$' then return false; end if;
      v_d1 := v_start::date;
    end if;
    if v_end is not null then
      if v_end !~ '^\d{4}-\d{2}-\d{2}$' then return false; end if;
      v_d2 := v_end::date;
    end if;
    return v_d1 is null or v_d2 is null or v_d1 <= v_d2;

  elsif v_type = 'specific_cards' then
    v_ids := p_rule -> 'card_ids';
    if jsonb_typeof(v_ids) is distinct from 'array' then return false; end if;
    v_n := jsonb_array_length(v_ids);
    if v_n < 1 or v_n > 200 then return false; end if;
    -- Todos son textos con forma de uuid y no se repiten.
    if exists (select 1 from jsonb_array_elements(v_ids) e where jsonb_typeof(e) <> 'string') then return false; end if;
    if (select count(distinct (e #>> '{}')::uuid) from jsonb_array_elements(v_ids) e) <> v_n then return false; end if;
    return true;
  end if;

  return false;
exception when others then
  return false;
end;
$$;

-- ¿El jugador cumple la regla ahora mismo? Una regla inválida o de un tipo desconocido nunca se cumple.
create or replace function public.medal_rule_met(p_user_id uuid, p_rule jsonb)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_type text;
  v_start text;
  v_end text;
  v_created timestamptz;
begin
  if p_user_id is null or not public.medal_rule_valid(p_rule) then
    return false;
  end if;
  v_type := p_rule ->> 'type';

  if v_type = 'card_count' then
    return (select count(*) from public.user_cards uc where uc.user_id = p_user_id and uc.quantity > 0)
           >= (p_rule ->> 'threshold')::integer;

  elsif v_type = 'specific_cards' then
    return not exists (
      select 1
      from jsonb_array_elements_text(p_rule -> 'card_ids') e (card_id)
      where not exists (
        select 1 from public.user_cards uc
        where uc.user_id = p_user_id and uc.card_id = e.card_id::uuid and uc.quantity > 0
      )
    );

  elsif v_type = 'time_window' then
    select p.created_at into v_created from public.profiles p where p.id = p_user_id;
    if v_created is null then return false; end if;
    v_start := case when jsonb_typeof(p_rule -> 'start') = 'string' then p_rule ->> 'start' else null end;
    v_end := case when jsonb_typeof(p_rule -> 'end') = 'string' then p_rule ->> 'end' else null end;
    -- Inicio: desde las 00:00 de Colombia de ese día. Fin: el día completo, hasta las 23:59:59 de Colombia.
    if v_start is not null and v_created < (v_start::date::timestamp at time zone 'America/Bogota') then
      return false;
    end if;
    if v_end is not null and v_created >= ((v_end::date + 1)::timestamp at time zone 'America/Bogota') then
      return false;
    end if;
    return true;
  end if;

  return false;
end;
$$;

-- ----------------------------------------------------------------------------
-- ENTREGA DE UNA MEDALLA y EVALUADOR
-- ----------------------------------------------------------------------------

-- La carta de recompensa en el formato de la animación de cartas (el mismo de open_pack_for_user), con la cantidad
-- actual del jugador. Solo la llaman funciones que ya comprobaron que el jugador ganó esa medalla.
create or replace function public.medal_reward_card_json(p_user_id uuid, p_card_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'card_id', c.id,
    'slug', c.slug,
    'name', c.name,
    'rarity', c.rarity,
    'image_front_url', c.image_front_url,
    'is_new', coalesce((select uc.quantity from public.user_cards uc where uc.user_id = p_user_id and uc.card_id = c.id), 0) <= 1,
    'quantity', coalesce((select uc.quantity from public.user_cards uc where uc.user_id = p_user_id and uc.card_id = c.id), 0),
    'genre_id', c.genre_id,
    'trait_id', c.trait_id,
    'power', c.power,
    'score', c.score,
    'use_card_name_as_display', c.use_card_name_as_display,
    'display_line_1', c.display_line_1,
    'display_line_2', c.display_line_2,
    'display_line_3', c.display_line_3,
    'apply_art_template', c.apply_art_template,
    'name_shadow_intensity', c.name_shadow_intensity,
    'name_font_size', c.name_font_size,
    'name_line_height', c.name_line_height,
    'variant_of', c.variant_of
  )
  from public.cards c
  where c.id = p_card_id;
$$;

-- Otorga una medalla. Devuelve true si era nueva para el jugador (y entonces entrega la carta de recompensa, en la
-- misma operación y con grant_cards_to_user, también si la carta está inactiva) y false si ya la tenía, si no existe
-- o si está desactivada. Si la entrega de la carta falla, no queda ni la medalla.
create or replace function public.award_medal(p_user_id uuid, p_medal_id uuid, p_note text default null)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_medal public.medals%rowtype;
  v_n integer;
begin
  select * into v_medal from public.medals where id = p_medal_id;
  if not found or not v_medal.is_active then
    return false;
  end if;

  insert into public.user_medals (user_id, medal_id, note)
  values (p_user_id, p_medal_id, nullif(btrim(coalesce(p_note, '')), ''))
  on conflict (user_id, medal_id) do nothing;
  get diagnostics v_n = row_count;
  if v_n = 0 then
    return false;
  end if;

  if v_medal.reward_card_id is not null then
    perform public.grant_cards_to_user(
      p_user_id,
      jsonb_build_array(jsonb_build_object('card_id', v_medal.reward_card_id, 'quantity', 1))
    );
  end if;
  return true;
end;
$$;

-- El evaluador de las medallas automáticas de colección (card_count y specific_cards). Se llama cada vez que la
-- colección de un jugador cambia. NUNCA propaga un error ni puede deshacer lo que lo disparó: si algo falla, deja un
-- aviso (WARNING) y sigue. Devuelve cuántas medallas otorgó.
--
-- Recursión: entregar la carta de una medalla pasa por grant_cards_to_user, que vuelve a llamar a este evaluador. La
-- variable de sesión app.medal_evaluating (local a la transacción) lo corta: la llamada anidada no hace nada. Como la
-- carta recién entregada puede completar otra medalla, el evaluador repite la revisión hasta que no haya novedades.
create or replace function public.evaluate_collection_medals(p_user_id uuid)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_total integer := 0;
  v_new integer;
  v_pass integer := 0;
  v_medal record;
begin
  if p_user_id is null then
    return 0;
  end if;
  if coalesce(current_setting('app.medal_evaluating', true), '') = 'on' then
    return 0;
  end if;

  perform set_config('app.medal_evaluating', 'on', true);
  begin
    loop
      v_pass := v_pass + 1;
      v_new := 0;
      for v_medal in
        select m.id, m.auto_rule
        from public.medals m
        where m.is_active and m.is_automatic
          and public.medal_rule_trigger(m.auto_rule ->> 'type') = 'collection'
          and not exists (select 1 from public.user_medals um where um.user_id = p_user_id and um.medal_id = m.id)
        order by m.sort_order, m.created_at, m.id
      loop
        if public.medal_rule_met(p_user_id, v_medal.auto_rule) and public.award_medal(p_user_id, v_medal.id, null) then
          v_new := v_new + 1;
        end if;
      end loop;
      v_total := v_total + v_new;
      exit when v_new = 0 or v_pass >= 10;
    end loop;
  exception when others then
    raise warning 'evaluate_collection_medals: no se pudieron revisar las medallas de %: %', p_user_id, sqlerrm;
    v_total := 0;
  end;
  perform set_config('app.medal_evaluating', 'off', true);
  return v_total;
end;
$$;

-- ----------------------------------------------------------------------------
-- ADMIN (solo service_role; las acciones del servidor llaman a requireAdmin antes)
-- ----------------------------------------------------------------------------

-- Crea (p_id nulo) o edita una medalla con TODOS sus datos. p_data: name, description, icon_url, is_automatic,
-- auto_rule, reward_card_id, is_active, sort_order. La carta de recompensa queda marcada is_medal_reward (y se
-- desmarca la anterior si ninguna otra medalla la usa).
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

-- Otorga una medalla MANUAL y activa a un jugador, con una nota opcional. Entrega su carta en el mismo momento.
create or replace function public.admin_give_medal(p_user_id uuid, p_medal_id uuid, p_note text default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_medal public.medals%rowtype;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
begin
  if p_user_id is null or not exists (select 1 from public.profiles where id = p_user_id) then
    raise exception 'Ese jugador no existe.';
  end if;
  select * into v_medal from public.medals where id = p_medal_id for share;
  if not found then
    raise exception 'Esa medalla no existe.';
  end if;
  if not v_medal.is_active then
    raise exception 'Esa medalla está desactivada.';
  end if;
  if v_medal.is_automatic then
    raise exception 'Esa medalla es automática: no se otorga a mano.';
  end if;
  if v_note is not null and char_length(v_note) > 300 then
    raise exception 'La nota puede tener hasta 300 letras.';
  end if;
  if exists (select 1 from public.user_medals where user_id = p_user_id and medal_id = p_medal_id) then
    raise exception 'Ese jugador ya tiene esa medalla.';
  end if;

  if not public.award_medal(p_user_id, p_medal_id, v_note) then
    raise exception 'No se pudo otorgar la medalla.';
  end if;
  return jsonb_build_object('medal_id', p_medal_id, 'reward_card_id', v_medal.reward_card_id);
end;
$$;

-- Quita una medalla MANUAL a un jugador (también si está desactivada). La carta que dio se queda; si era su medalla
-- destacada, la destacada queda vacía.
create or replace function public.admin_revoke_medal(p_user_id uuid, p_medal_id uuid)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_medal public.medals%rowtype;
  v_n integer;
begin
  select * into v_medal from public.medals where id = p_medal_id;
  if not found then
    raise exception 'Esa medalla no existe.';
  end if;
  if v_medal.is_automatic then
    raise exception 'Esa medalla es automática: no se quita a mano.';
  end if;

  delete from public.user_medals where user_id = p_user_id and medal_id = p_medal_id;
  get diagnostics v_n = row_count;
  if v_n = 0 then
    raise exception 'Ese jugador no tiene esa medalla.';
  end if;
  update public.profiles set featured_medal_id = null where id = p_user_id and featured_medal_id = p_medal_id;
  return true;
end;
$$;

-- «Volver a evaluar ahora»: revisa a TODOS los jugadores contra una regla que NO se revisa sola (hoy, time_window) y
-- otorga la medalla a quien la cumple y todavía no la tiene. Una falla con un jugador no detiene a los demás.
create or replace function public.admin_reevaluate_medal(p_medal_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_medal public.medals%rowtype;
  v_player record;
  v_checked integer := 0;
  v_awarded integer := 0;
  v_failed integer := 0;
begin
  select * into v_medal from public.medals where id = p_medal_id;
  if not found then
    raise exception 'Esa medalla no existe.';
  end if;
  if not v_medal.is_active then
    raise exception 'Esa medalla está desactivada.';
  end if;
  if not v_medal.is_automatic or public.medal_rule_trigger(v_medal.auto_rule ->> 'type') <> 'on_demand' then
    raise exception 'Esa medalla se revisa sola: no hace falta volver a evaluarla.';
  end if;

  for v_player in
    select p.id from public.profiles p
    where not exists (select 1 from public.user_medals um where um.user_id = p.id and um.medal_id = p_medal_id)
    order by p.created_at, p.id
  loop
    v_checked := v_checked + 1;
    begin
      if public.medal_rule_met(v_player.id, v_medal.auto_rule) and public.award_medal(v_player.id, p_medal_id, null) then
        v_awarded := v_awarded + 1;
      end if;
    exception when others then
      v_failed := v_failed + 1;
    end;
  end loop;

  return jsonb_build_object('checked', v_checked, 'awarded', v_awarded, 'failed', v_failed);
end;
$$;

-- ----------------------------------------------------------------------------
-- JUGADOR (authenticated)
-- ----------------------------------------------------------------------------

-- La pantalla de Medallas: SOLO las que el jugador tiene, más un indicador genérico de si quedan por descubrir (sin
-- decir cuántas ni cuáles). Nunca devuelve reglas, cartas ni notas.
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

-- Lo que necesita cualquier pantalla (el chip del encabezado y la animación de entrega) en UNA sola consulta:
-- 'header' = la medalla destacada si el jugador tiene una elegida, si no la última conseguida (o nulo si no tiene
-- ninguna); 'unseen' = las medallas con seen_at vacío (la más antigua primero), con su carta de recompensa.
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

-- Marca una medalla propia como vista (se llama después de mostrar la animación).
create or replace function public.mark_medal_seen(p_medal_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'Necesitas iniciar sesión.';
  end if;
  update public.user_medals
  set seen_at = public.game_now()
  where user_id = v_uid and medal_id = p_medal_id and seen_at is null;
end;
$$;

-- Elige la medalla destacada (nulo la quita). Solo una que el jugador ya tiene, también si hoy está desactivada.
create or replace function public.set_featured_medal(p_medal_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'Necesitas iniciar sesión.';
  end if;
  if p_medal_id is not null
     and not exists (select 1 from public.user_medals where user_id = v_uid and medal_id = p_medal_id) then
    raise exception 'Solo puedes destacar una medalla que ya tienes.';
  end if;
  update public.profiles set featured_medal_id = p_medal_id where id = v_uid;
end;
$$;

-- La medalla destacada de otros jugadores (la única forma de verla): solo de quienes eligieron una y todavía la
-- tienen. Es lo que se muestra junto al nombre en Amigos e Intercambios. Hasta 300 jugadores por llamada.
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

-- ----------------------------------------------------------------------------
-- PERMISOS DE LAS FUNCIONES NUEVAS
-- ----------------------------------------------------------------------------
revoke execute on function public.medal_rule_trigger(text) from public, anon, authenticated;
revoke execute on function public.medal_rule_valid(jsonb) from public, anon, authenticated;
revoke execute on function public.medal_rule_met(uuid, jsonb) from public, anon, authenticated;
revoke execute on function public.medal_reward_card_json(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.award_medal(uuid, uuid, text) from public, anon, authenticated;
revoke execute on function public.evaluate_collection_medals(uuid) from public, anon, authenticated;
revoke execute on function public.admin_save_medal(uuid, jsonb) from public, anon, authenticated;
revoke execute on function public.admin_give_medal(uuid, uuid, text) from public, anon, authenticated;
revoke execute on function public.admin_revoke_medal(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.admin_reevaluate_medal(uuid) from public, anon, authenticated;
revoke execute on function public.get_my_medals() from public, anon, authenticated;
revoke execute on function public.get_my_medal_status() from public, anon, authenticated;
revoke execute on function public.mark_medal_seen(uuid) from public, anon, authenticated;
revoke execute on function public.set_featured_medal(uuid) from public, anon, authenticated;
revoke execute on function public.get_featured_medals(uuid[]) from public, anon, authenticated;

grant execute on function public.medal_rule_trigger(text) to service_role;
grant execute on function public.medal_rule_valid(jsonb) to service_role;
grant execute on function public.medal_rule_met(uuid, jsonb) to service_role;
grant execute on function public.medal_reward_card_json(uuid, uuid) to service_role;
grant execute on function public.award_medal(uuid, uuid, text) to service_role;
grant execute on function public.evaluate_collection_medals(uuid) to service_role;
grant execute on function public.admin_save_medal(uuid, jsonb) to service_role;
grant execute on function public.admin_give_medal(uuid, uuid, text) to service_role;
grant execute on function public.admin_revoke_medal(uuid, uuid) to service_role;
grant execute on function public.admin_reevaluate_medal(uuid) to service_role;
grant execute on function public.get_my_medals() to authenticated, service_role;
grant execute on function public.get_my_medal_status() to authenticated, service_role;
grant execute on function public.mark_medal_seen(uuid) to authenticated, service_role;
grant execute on function public.set_featured_medal(uuid) to authenticated, service_role;
grant execute on function public.get_featured_medals(uuid[]) to authenticated, service_role;

-- ----------------------------------------------------------------------------
-- SEMILLA (los nombres se editan después desde /admin/medallas)
-- ----------------------------------------------------------------------------
insert into public.medals (slug, name, description, is_automatic, auto_rule, sort_order) values
  ('coleccionista-i', 'Coleccionista I', 'Conseguiste 25 cartas distintas.', true, '{"type": "card_count", "threshold": 25}', 10),
  ('coleccionista-ii', 'Coleccionista II', 'Conseguiste 50 cartas distintas.', true, '{"type": "card_count", "threshold": 50}', 20),
  ('coleccionista-iii', 'Coleccionista III', 'Conseguiste 100 cartas distintas.', true, '{"type": "card_count", "threshold": 100}', 30),
  ('beta', 'Beta', 'Estuviste desde la beta del juego.', true, '{"type": "time_window", "start": "2026-10-22", "end": "2026-11-30"}', 40),
  ('artista', 'Artista', 'Pusiste tu arte en el juego.', false, null, 50),
  ('gran-artista', 'Gran artista', 'Pusiste mucho arte en el juego.', false, null, 60),
  ('patreon', 'Patreon', 'Apoyas al podcast en Patreon.', false, null, 70)
on conflict (slug) do nothing;

-- ----------------------------------------------------------------------------
-- AUTOVERIFICACIÓN: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  f text;
  v_malas text;
  v_internas text[] := array[
    'public.medal_rule_trigger(text)', 'public.medal_rule_valid(jsonb)', 'public.medal_rule_met(uuid, jsonb)',
    'public.medal_reward_card_json(uuid, uuid)', 'public.award_medal(uuid, uuid, text)',
    'public.evaluate_collection_medals(uuid)', 'public.admin_save_medal(uuid, jsonb)',
    'public.admin_give_medal(uuid, uuid, text)', 'public.admin_revoke_medal(uuid, uuid)',
    'public.admin_reevaluate_medal(uuid)'
  ];
  v_jugador text[] := array[
    'public.get_my_medals()', 'public.get_my_medal_status()', 'public.mark_medal_seen(uuid)',
    'public.set_featured_medal(uuid)', 'public.get_featured_medals(uuid[])'
  ];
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
  -- Ninguna con EXECUTE para PUBLIC, todas SECURITY DEFINER con search_path fijo.
  if exists (
    select 1 from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
    where p.oid = any (select unnest(v_internas || v_jugador)::regprocedure::oid)
      and x.grantee = 0 and x.privilege_type = 'EXECUTE'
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

  -- Tablas: RLS activo; anon no lee user_medals ni escribe nada; authenticated no escribe.
  if (select count(*) from pg_class c where c.oid in ('public.medals'::regclass, 'public.user_medals'::regclass) and c.relrowsecurity) <> 2 then
    raise exception 'Las tablas de medallas no tienen RLS. Se deshace todo.';
  end if;
  if has_table_privilege('anon', 'public.user_medals', 'select')
     or has_table_privilege('anon', 'public.medals', 'insert') or has_table_privilege('anon', 'public.medals', 'update')
     or has_table_privilege('anon', 'public.medals', 'delete')
     or has_table_privilege('authenticated', 'public.medals', 'insert') or has_table_privilege('authenticated', 'public.medals', 'update')
     or has_table_privilege('authenticated', 'public.medals', 'delete')
     or has_table_privilege('authenticated', 'public.user_medals', 'insert') or has_table_privilege('authenticated', 'public.user_medals', 'update')
     or has_table_privilege('authenticated', 'public.user_medals', 'delete') then
    raise exception 'Los permisos de las tablas de medallas son más abiertos de lo debido. Se deshace todo.';
  end if;
  if not has_table_privilege('service_role', 'public.medals', 'insert')
     or not has_table_privilege('service_role', 'public.user_medals', 'insert') then
    raise exception 'Faltan permisos de las tablas de medallas. Se deshace todo.';
  end if;
  -- Nadie del navegador puede cambiar la medalla destacada ni la marca de carta de medalla directamente.
  if has_column_privilege('authenticated', 'public.profiles', 'featured_medal_id', 'update')
     or has_column_privilege('authenticated', 'public.cards', 'is_medal_reward', 'update')
     or has_column_privilege('anon', 'public.cards', 'is_medal_reward', 'update') then
    raise exception 'Una columna de medallas se puede escribir desde el navegador. Se deshace todo.';
  end if;
  -- Ninguna de las dos tablas se lee desde el navegador: ni la tabla entera ni una sola columna, y sin políticas.
  if has_table_privilege('anon', 'public.medals', 'select') or has_table_privilege('authenticated', 'public.medals', 'select')
     or has_table_privilege('anon', 'public.user_medals', 'select') or has_table_privilege('authenticated', 'public.user_medals', 'select')
     or has_any_column_privilege('anon', 'public.medals', 'select') or has_any_column_privilege('authenticated', 'public.medals', 'select')
     or has_any_column_privilege('anon', 'public.user_medals', 'select') or has_any_column_privilege('authenticated', 'public.user_medals', 'select') then
    raise exception 'Alguna tabla de medallas se puede leer desde el navegador. Se deshace todo.';
  end if;
  if exists (select 1 from pg_policy where polrelid in ('public.medals'::regclass, 'public.user_medals'::regclass)) then
    raise exception 'Las tablas de medallas no deben tener políticas (nadie las lee desde el navegador). Se deshace todo.';
  end if;

  -- La semilla: 7 medallas activas, 4 automáticas con reglas válidas, 3 manuales.
  if (select count(*) from public.medals) <> 7
     or (select count(*) from public.medals where is_automatic and public.medal_rule_valid(auto_rule)) <> 4
     or (select count(*) from public.medals where not is_automatic and auto_rule is null) <> 3
     or exists (select 1 from public.medals where not is_active) then
    raise exception 'La semilla de medallas no quedó como debe. Se deshace todo.';
  end if;

  -- Regla de ON DELETE para columnas que apuntan a usuarios.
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
$verificar$;

commit;

notify pgrst, 'reload schema';
