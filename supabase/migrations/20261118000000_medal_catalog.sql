-- ============================================================================
-- MEDALLAS POR CONSEGUIR (1.3.E): visibilidad por familia y progreso en /medallas. No agrega reglas ni medallas.
--
--   medal_families.visibility             visible | secreta (solo ícono hasta ganar algún nivel) | oculta.
--   game_settings.medal_generic_icon_url  ícono para las que no tienen (si está vacío, el dibujo de la app).
--   medal_value                           la cifra de un jugador para una regla (incluye card_count).
--   medal_evaluate_player                 el ciclo de evaluación; evaluate_my_medals conserva su límite de 5 minutos.
--   get_my_medal_catalog                  lo que falta por conseguir, solo de quien llama.
--
-- La entrega no cambia (award_medal). La migración no entrega ni quita medallas. Al final muestra cómo quedó cada familia.
-- Rollback: supabase/rollback/medallas_por_conseguir_rollback.sql.
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase (primero en el proyecto de pruebas).
-- ============================================================================

begin;

do $previo$
begin
  if to_regprocedure('public.medal_metric(uuid, text)') is null
     or to_regprocedure('public.medal_metric_meets(integer, jsonb)') is null
     or to_regprocedure('public.admin_delete_medal_level(uuid, text)') is null then
    raise exception 'Faltan las migraciones de medallas anteriores (20261116 y 20261117). No se hizo nada.';
  end if;
end
$previo$;

-- Foto de lo que la migración NO puede cambiar.
create temp table _catalogo_otorgadas on commit drop as select * from public.user_medals;
create temp table _catalogo_medallas on commit drop as select * from public.medals;

alter table public.medal_families
  add column visibility text not null default 'oculta',
  add constraint medal_families_visibility check (visibility in ('visible', 'secreta', 'oculta'));
comment on column public.medal_families.visibility is
  'En /medallas, para quien no la ha ganado: visible (con progreso), secreta (solo el ícono) u oculta (no sale).';

alter table public.game_settings
  add column medal_generic_icon_url text,
  add constraint game_settings_medal_generic_icon check (
    medal_generic_icon_url is null or (char_length(medal_generic_icon_url) <= 500
      and medal_generic_icon_url ~ '^https?://[^[:space:]]+/storage/v1/object/public/card-images/medals/[0-9a-f-]{36}\.(png|jpg|webp)$'));
comment on column public.game_settings.medal_generic_icon_url is 'Ícono de reserva de /medallas para las medallas sin ícono.';

-- Por defecto según tenga regla o no, y encima las que se pidieron por nombre.
update public.medal_families set visibility = case when rule_type is null then 'oculta' else 'visible' end;
update public.medal_families f set visibility = p.modo
from (values
  ('Coleccionista', 'visible'),
  ('Forjador', 'visible'),
  ('Racha', 'visible'),
  ('Campeón de temporada', 'visible'),
  ('Sobreadicto', 'visible'),
  ('Trueque', 'visible'),
  ('Mercader', 'visible'),
  ('Cazaleyendas', 'visible'),
  ('Sabiondo', 'visible'),
  ('Patreon', 'visible'),
  ('Destructor', 'secreta'),
  ('Samaritano', 'secreta'),
  ('Dragón', 'secreta'),
  ('Beta', 'oculta'),
  ('Artista', 'oculta')
) p (nombre, modo)
where lower(btrim(f.name)) = lower(p.nombre);

-- ----------------------------------------------------------------------------
-- LA CIFRA DE UN JUGADOR PARA UNA REGLA (la usan la evaluación y el catálogo)
-- ----------------------------------------------------------------------------
-- card_count (con o sin rareza) y las reglas de historial. Nulo: la regla no tiene cifra.
create or replace function public.medal_value(p_user_id uuid, p_rule jsonb)
returns integer
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_type text := p_rule ->> 'type';
begin
  if v_type = 'card_count' and (p_rule ->> 'rarity') is not null then
    return (select count(*) from public.user_cards uc join public.cards c on c.id = uc.card_id
            where uc.user_id = p_user_id and uc.quantity > 0 and c.rarity::text = p_rule ->> 'rarity');
  elsif v_type = 'card_count' then
    return (select count(*) from public.user_cards uc where uc.user_id = p_user_id and uc.quantity > 0);
  elsif public.medal_rule_trigger(v_type) = 'history' then
    return public.medal_metric(p_user_id, v_type);
  end if;
  return null;
end;
$$;

-- ----------------------------------------------------------------------------
-- EL CICLO DE EVALUACIÓN (el que estaba dentro de evaluate_my_medals)
-- ----------------------------------------------------------------------------
-- Con p_award entrega lo que ya se cumple y repite mientras haya entregas nuevas (una carta de recompensa cuenta para
-- otras reglas). Sin p_award no entrega nada: solo dice cuántas están pendientes. Devuelve además las cifras que calculó.
create or replace function public.medal_evaluate_player(p_user_id uuid, p_award boolean default true)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_total integer := 0;
  v_pending integer := 0;
  v_new integer;
  v_pass integer := 0;
  v_cache jsonb := '{}'::jsonb;
  v_type text;
  v_key text;
  v_met boolean;
  v_medal record;
begin
  begin
    loop
      v_pass := v_pass + 1;
      v_new := 0;
      v_cache := '{}'::jsonb;

      for v_medal in
        select m.id, m.auto_rule
        from public.medals m
        where m.is_active and m.is_automatic
          and public.medal_rule_trigger(m.auto_rule ->> 'type') in ('history', 'collection')
          and not exists (select 1 from public.user_medals um where um.user_id = p_user_id and um.medal_id = m.id)
        order by m.sort_order, m.family_id, m.level_order, m.id
      loop
        -- Cada medalla por separado: si una falla, se deshace solo esa y se sigue.
        begin
          v_type := v_medal.auto_rule ->> 'type';
          if v_type = 'specific_cards' then
            v_met := public.medal_rule_met(p_user_id, v_medal.auto_rule);
          else
            -- Cada cifra se calcula una sola vez por pasada aunque la pidan varios niveles.
            v_key := v_type || ':' || coalesce(v_medal.auto_rule ->> 'rarity', '');
            if not v_cache ? v_key then
              v_cache := v_cache || jsonb_build_object(v_key, public.medal_value(p_user_id, v_medal.auto_rule));
            end if;
            v_met := public.medal_rule_valid(v_medal.auto_rule)
                     and public.medal_metric_meets((v_cache ->> v_key)::integer, v_medal.auto_rule);
          end if;
          if v_met then
            if not p_award then
              v_pending := v_pending + 1;
            elsif public.award_medal(p_user_id, v_medal.id, null) then
              v_new := v_new + 1;
            end if;
          end if;
        exception when others then
          raise warning 'medal_evaluate_player: no se pudo revisar la medalla % de %: %', v_medal.id, p_user_id, sqlerrm;
        end;
      end loop;

      v_total := v_total + v_new;
      exit when v_new = 0 or v_pass >= 10;
    end loop;
  exception when others then
    raise warning 'medal_evaluate_player: no se pudieron revisar las medallas de %: %', p_user_id, sqlerrm;
    return jsonb_build_object('awarded', 0, 'pending', 0, 'values', '{}'::jsonb);
  end;
  return jsonb_build_object('awarded', v_total, 'pending', v_pending, 'values', v_cache);
end;
$$;

create or replace function public.evaluate_my_medals()
returns integer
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

  begin
    -- Como mucho cada 5 minutos por jugador. (Una marca en el futuro solo pasa si se movió el reloj de Pruebas.)
    insert into public.medal_player_state as s (user_id, evaluated_at) values (v_uid, public.game_now())
    on conflict (user_id) do update set evaluated_at = excluded.evaluated_at
    where s.evaluated_at is null or s.evaluated_at <= public.game_now() - interval '5 minutes' or s.evaluated_at > public.game_now();
    if not found then
      return 0;
    end if;
    return (public.medal_evaluate_player(v_uid) ->> 'awarded')::integer;
  exception when others then
    raise warning 'evaluate_my_medals: no se pudieron revisar las medallas de %: %', v_uid, sqlerrm;
    return 0;
  end;
end;
$$;

-- ----------------------------------------------------------------------------
-- LO QUE FALTA POR CONSEGUIR (para /medallas)
-- ----------------------------------------------------------------------------
-- Solo de quien llama. Si ya cumple algo que no tiene, primero lo entrega (sin esperar los 5 minutos), así nunca sale
-- una barra llena sin su medalla. Por familia:
--   visible, o con algún nivel ganado: el siguiente nivel sin ganar, con su cifra y su meta.
--   secreta sin ganar: SOLO el ícono y un número de orden.
--   oculta sin ganar, desactivadas o ya completas: no salen.
create or replace function public.get_my_medal_catalog()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_eval jsonb;
  v_awarded integer := 0;
  v_values jsonb;
  v_families jsonb;
  v_secrets jsonb;
begin
  if v_uid is null then
    raise exception 'Necesitas iniciar sesión.';
  end if;

  v_eval := public.medal_evaluate_player(v_uid, false);
  if (v_eval ->> 'pending')::integer > 0 then
    v_eval := public.medal_evaluate_player(v_uid, true);
    v_awarded := (v_eval ->> 'awarded')::integer;
  end if;
  v_values := v_eval -> 'values';

  with mias as (
    select m.family_id, max(m.level_order) as ultimo
    from public.user_medals um join public.medals m on m.id = um.medal_id
    where um.user_id = v_uid
    group by m.family_id
  ), siguiente as (
    select distinct on (m.family_id) m.family_id, m.name, m.description, m.icon_url, m.auto_rule, m.group_number, t.mark_url
    from public.medals m
    left join mias on mias.family_id = m.family_id
    left join public.medal_titles t on t.id = m.title_id
    where m.is_active and m.level_order > coalesce(mias.ultimo, 0)
      and not exists (select 1 from public.user_medals um where um.user_id = v_uid and um.medal_id = m.id)
    order by m.family_id, m.level_order, m.id
  ), lista as (
    select f.sort_order, f.created_at, f.id, f.name as familia, s.name, s.description, s.icon_url, s.group_number, s.mark_url,
           case when public.medal_rule_level_field(s.auto_rule ->> 'type') = 'threshold'
                then (s.auto_rule ->> 'threshold')::integer end as meta,
           case when public.medal_rule_level_field(s.auto_rule ->> 'type') = 'threshold'
                then (v_values ->> ((s.auto_rule ->> 'type') || ':' || coalesce(s.auto_rule ->> 'rarity', '')))::integer end as cifra
    from public.medal_families f
    join siguiente s on s.family_id = f.id
    where f.visibility = 'visible' or exists (select 1 from mias where mias.family_id = f.id)
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'family_name', familia, 'name', name, 'description', description, 'icon_url', icon_url,
           'group_number', group_number, 'mark_url', mark_url, 'value', cifra, 'target', meta)
         order by sort_order, created_at, id), '[]'::jsonb)
    into v_families
  from lista;

  -- De una secreta sin ganar no sale NADA más: ni nombre, ni descripción, ni regla, ni id.
  select coalesce(jsonb_agg(jsonb_build_object('order', x.n, 'icon_url', x.icon_url) order by x.n), '[]'::jsonb)
    into v_secrets
  from (
    select row_number() over (order by f.sort_order, f.created_at, f.id) as n, f.icon_url
    from public.medal_families f
    where f.visibility = 'secreta'
      and exists (select 1 from public.medals m where m.family_id = f.id and m.is_active)
      and not exists (select 1 from public.user_medals um join public.medals m on m.id = um.medal_id
                      where um.user_id = v_uid and m.family_id = f.id)
  ) x;

  return jsonb_build_object(
    'awarded', v_awarded,
    'families', v_families,
    'secrets', v_secrets,
    'generic_icon_url', (select medal_generic_icon_url from public.game_settings where id = true)
  );
end;
$$;

-- medal_rule_met: la de antes, con la cifra salida de medal_value.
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
    return public.medal_value(p_user_id, p_rule) >= (p_rule ->> 'threshold')::integer;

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
  elsif public.medal_rule_trigger(v_type) = 'history' then
    return public.medal_metric_meets(public.medal_value(p_user_id, p_rule), p_rule);
  end if;

  return false;
end;
$$;

-- Guardar una familia: igual que antes, con la visibilidad.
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
  v_visibility text := nullif(btrim(coalesce(p_data ->> 'visibility', '')), '');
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
  if v_visibility is not null and v_visibility not in ('visible', 'secreta', 'oculta') then
    raise exception 'La visibilidad tiene que ser visible, secreta u oculta.';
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
  -- Las manuales (sin regla) admiten varios niveles; una regla sin campo que varíe, solo uno.
  if v_type is not null and v_field is null and jsonb_array_length(v_levels) > 1 then
    raise exception 'Con ese tipo de regla la familia tiene un solo nivel.';
  end if;

  if p_id is null then
    v_base := btrim(regexp_replace(translate(lower(v_name), 'áéíóúüñ', 'aeiouun'), '[^a-z0-9]+', '-', 'g'), '-');
    if v_base = '' then v_base := 'familia'; end if;
    v_slug := v_base;
    if exists (select 1 from public.medal_families where slug = v_slug) then
      v_slug := v_base || '-' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 6);
    end if;
    insert into public.medal_families (slug, name, icon_url, rule_type, rule_params, level_field, is_active, sort_order, visibility)
    values (v_slug, v_name, v_icon, v_type, v_params, v_field, v_active, v_sort,
            coalesce(v_visibility, case when v_type is null then 'oculta' else 'visible' end))
    returning id into v_id;
  else
    select slug into v_slug from public.medal_families where id = p_id for update;
    if not found then
      raise exception 'Esa familia no existe.';
    end if;
    v_id := p_id;
    update public.medal_families
    set name = v_name, icon_url = v_icon, rule_type = v_type, rule_params = v_params, level_field = v_field,
        is_active = v_active, sort_order = v_sort, visibility = coalesce(v_visibility, visibility), updated_at = public.game_now()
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
    if v_type is null then
      -- En una manual el número del nivel es su orden: el que ya tenía, y uno nuevo va después del último.
      select level_value into v_value from public.medals where id = v_level_id;
      if v_value is null then
        select coalesce(max(level_value), 0) + 1 into v_value from public.medals where family_id = v_id;
      end if;
    elsif v_field is not null then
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
    raise exception 'Guardar no borra niveles: usa «Borrar nivel».';
  end if;

  perform public.medal_family_recompute(v_id);

  update public.cards c
  set is_medal_reward = exists (select 1 from public.medals m where m.reward_card_id = c.id)
  where c.id = any (v_rewards)
    and c.is_medal_reward is distinct from exists (select 1 from public.medals m where m.reward_card_id = c.id);

  return v_id;
end;
$$;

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
    insert into public.medal_families (slug, name, icon_url, rule_type, rule_params, level_field, sort_order, visibility)
    values (v_slug, v_medal.name, v_medal.icon_url, v_type, v_params, v_field, v_medal.sort_order,
            case when v_type is null then 'oculta' else 'visible' end)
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

revoke execute on function public.medal_value(uuid, jsonb) from public, anon, authenticated;
revoke execute on function public.medal_evaluate_player(uuid, boolean) from public, anon, authenticated;
revoke execute on function public.medal_rule_met(uuid, jsonb) from public, anon, authenticated;
revoke execute on function public.evaluate_my_medals() from public, anon;
revoke execute on function public.get_my_medal_catalog() from public, anon;
revoke execute on function public.admin_save_medal_family(uuid, jsonb) from public, anon, authenticated;
revoke execute on function public.medal_family_sync_from_level(uuid) from public, anon, authenticated;

grant execute on function public.medal_value(uuid, jsonb) to service_role;
grant execute on function public.medal_evaluate_player(uuid, boolean) to service_role;
grant execute on function public.medal_rule_met(uuid, jsonb) to service_role;
grant execute on function public.evaluate_my_medals() to authenticated, service_role;
grant execute on function public.get_my_medal_catalog() to authenticated, service_role;
grant execute on function public.admin_save_medal_family(uuid, jsonb) to service_role;

-- ----------------------------------------------------------------------------
-- VERIFICACIÓN (si algo falla se deshace todo)
-- ----------------------------------------------------------------------------
do $verificar$
declare
  f text;
  v_internas text[] := array[
    'public.medal_value(uuid, jsonb)', 'public.medal_evaluate_player(uuid, boolean)', 'public.medal_rule_met(uuid, jsonb)',
    'public.admin_save_medal_family(uuid, jsonb)', 'public.medal_family_sync_from_level(uuid)'
  ];
  v_jugador text[] := array['public.evaluate_my_medals()', 'public.get_my_medal_catalog()'];
begin
  foreach f in array v_internas loop
    if has_function_privilege('anon', f, 'execute') or has_function_privilege('authenticated', f, 'execute')
       or not has_function_privilege('service_role', f, 'execute') then
      raise exception '% tiene que ser solo de service_role. Se deshace todo.', f;
    end if;
  end loop;
  foreach f in array v_jugador loop
    if has_function_privilege('anon', f, 'execute') or not has_function_privilege('authenticated', f, 'execute') then
      raise exception '% tiene que ser de authenticated (nunca anon). Se deshace todo.', f;
    end if;
  end loop;
  foreach f in array v_internas || v_jugador loop
    if exists (select 1 from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
               where p.oid = f::regprocedure and x.grantee = 0 and x.privilege_type = 'EXECUTE') then
      raise exception '% tiene EXECUTE para PUBLIC. Se deshace todo.', f;
    end if;
    if not exists (select 1 from pg_proc p where p.oid = f::regprocedure and p.prosecdef
                   and exists (select 1 from unnest(p.proconfig) c where c like 'search_path=%')) then
      raise exception '% no es SECURITY DEFINER con search_path fijo. Se deshace todo.', f;
    end if;
  end loop;

  if (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = 'get_my_medal_catalog'
      and pronargs = 0) <> 1 then
    raise exception 'get_my_medal_catalog no debe recibir parámetros. Se deshace todo.';
  end if;
  if exists (select * from public.user_medals except select * from _catalogo_otorgadas)
     or exists (select * from _catalogo_otorgadas except select * from public.user_medals)
     or exists (select * from public.medals except select * from _catalogo_medallas)
     or exists (select * from _catalogo_medallas except select * from public.medals) then
    raise exception 'La migración no debía tocar medallas ni entregas. Se deshace todo.';
  end if;
  if has_table_privilege('anon', 'public.medal_families', 'select')
     or has_table_privilege('authenticated', 'public.medal_families', 'select')
     or has_table_privilege('authenticated', 'public.medals', 'select') then
    raise exception 'Las medallas no se deben leer desde el navegador. Se deshace todo.';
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

-- Cómo quedó cada familia. «NO ENCONTRADA»: se pidió por nombre y no existe en este proyecto.
with pedido (nombre, modo) as (values
  ('Coleccionista', 'visible'),
  ('Forjador', 'visible'),
  ('Racha', 'visible'),
  ('Campeón de temporada', 'visible'),
  ('Sobreadicto', 'visible'),
  ('Trueque', 'visible'),
  ('Mercader', 'visible'),
  ('Cazaleyendas', 'visible'),
  ('Sabiondo', 'visible'),
  ('Patreon', 'visible'),
  ('Destructor', 'secreta'),
  ('Samaritano', 'secreta'),
  ('Dragón', 'secreta'),
  ('Beta', 'oculta'),
  ('Artista', 'oculta')
)
select coalesce(f.name, p.nombre) as familia,
       coalesce(f.visibility, p.modo) as visibilidad,
       case when f.id is null then 'NO ENCONTRADA'
            when p.nombre is null then 'por defecto (según tenga regla)'
            else 'por nombre' end as como
from public.medal_families f
full join pedido p on lower(btrim(f.name)) = lower(p.nombre)
order by (f.id is null) desc, 2, 1;
