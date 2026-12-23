-- ============================================================================
-- MEDALLAS (1.3.D): borrar niveles, varios niveles en las familias manuales y quitar la marca «carta de medalla».
--
--   admin_delete_medal_level(nivel, nombre)  borra un nivel con sus entregas (y con ellas los avisos pendientes) y la
--       destacada de quien lo tuviera. Si alguien lo tiene, exige el nombre del nivel tal como aparece. Si el nivel
--       empezaba un título y el siguiente no empieza otro, el título pasa al siguiente. Si era el único, borra también
--       la familia. La carta de recompensa NO cambia: sigue marcada como carta de medalla (no sale en sobres) y las
--       copias entregadas se quedan.
--   admin_release_medal_card(carta)          quita la marca «carta de medalla» a una carta que ya ninguna medalla usa.
--   admin_save_medal_family                  las familias manuales aceptan varios niveles, numerados en su orden.
--
-- Las tres son solo de service_role: el panel valida que quien llama es admin. No hay tablas ni columnas nuevas y esta
-- migración no cambia ningún dato.
-- Rollback: supabase/rollback/medallas_borrar_niveles_rollback.sql (no recupera niveles borrados).
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase (primero en el proyecto de pruebas).
-- ============================================================================

begin;

-- Igual que en 20261115000000, salvo las familias manuales (varios niveles, numerados en su orden) y un mensaje.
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

create or replace function public.admin_delete_medal_level(p_medal_id uuid, p_confirm_name text default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_family uuid;
  v_medal public.medals%rowtype;
  v_next uuid;
  v_holders integer;
  v_family_deleted boolean := false;
begin
  select family_id into v_family from public.medals where id = p_medal_id;
  if not found then
    raise exception 'Ese nivel no existe.';
  end if;
  -- Primero la familia y después el nivel, en el mismo orden que al guardar. Con el nivel bloqueado nadie puede recibirlo
  -- mientras se borra, así que la cuenta de jugadores es la definitiva.
  perform 1 from public.medal_families where id = v_family for update;
  select * into v_medal from public.medals where id = p_medal_id for update;
  if not found then
    raise exception 'Ese nivel no existe.';
  end if;

  select count(*) into v_holders from public.user_medals where medal_id = p_medal_id;
  if v_holders > 0 and btrim(coalesce(p_confirm_name, '')) is distinct from v_medal.name then
    raise exception 'Alguien tiene ese nivel: para borrarlo escribe su nombre tal como aparece.';
  end if;

  if v_medal.starts_title_id is not null then
    select id into v_next from public.medals
    where family_id = v_medal.family_id and level_order > v_medal.level_order
    order by level_order, id
    limit 1;
  end if;

  update public.profiles set featured_medal_id = null where featured_medal_id = p_medal_id;
  delete from public.user_medals where medal_id = p_medal_id;
  delete from public.medals where id = p_medal_id;

  if v_next is not null then
    update public.medals set starts_title_id = v_medal.starts_title_id where id = v_next and starts_title_id is null;
  end if;

  if v_family is not null then
    if exists (select 1 from public.medals where family_id = v_family) then
      perform public.medal_family_recompute(v_family);
    else
      delete from public.medal_families where id = v_family;
      v_family_deleted := true;
    end if;
  end if;

  return jsonb_build_object('holders', v_holders, 'family_deleted', v_family_deleted);
end;
$$;

create or replace function public.admin_release_medal_card(p_card_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  -- Con la carta bloqueada, una medalla que la esté eligiendo como recompensa espera (o ya se ve aquí).
  perform 1 from public.cards where id = p_card_id for update;
  if not found then
    raise exception 'Esa carta no existe.';
  end if;
  if exists (select 1 from public.medals where reward_card_id = p_card_id) then
    raise exception 'Esa carta todavía es la recompensa de una medalla: quítasela primero.';
  end if;
  update public.cards set is_medal_reward = false where id = p_card_id and is_medal_reward;
end;
$$;

-- ----------------------------------------------------------------------------
-- PERMISOS
-- ----------------------------------------------------------------------------
revoke execute on function public.admin_delete_medal_level(uuid, text) from public, anon, authenticated;
revoke execute on function public.admin_release_medal_card(uuid) from public, anon, authenticated;
revoke execute on function public.admin_save_medal_family(uuid, jsonb) from public, anon, authenticated;

grant execute on function public.admin_delete_medal_level(uuid, text) to service_role;
grant execute on function public.admin_release_medal_card(uuid) to service_role;
grant execute on function public.admin_save_medal_family(uuid, jsonb) to service_role;

-- ----------------------------------------------------------------------------
-- VERIFICACIÓN (si algo falla se deshace todo)
-- ----------------------------------------------------------------------------
do $verificar$
declare
  f text;
  v_internas text[] := array[
    'public.admin_delete_medal_level(uuid, text)', 'public.admin_release_medal_card(uuid)',
    'public.admin_save_medal_family(uuid, jsonb)'
  ];
begin
  foreach f in array v_internas loop
    if has_function_privilege('anon', f, 'execute') or has_function_privilege('authenticated', f, 'execute')
       or not has_function_privilege('service_role', f, 'execute') then
      raise exception '% tiene que ser solo de service_role. Se deshace todo.', f;
    end if;
    if exists (select 1 from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
               where p.oid = f::regprocedure and x.grantee = 0 and x.privilege_type = 'EXECUTE') then
      raise exception '% tiene EXECUTE para PUBLIC. Se deshace todo.', f;
    end if;
    if not exists (select 1 from pg_proc p where p.oid = f::regprocedure and p.prosecdef
                   and exists (select 1 from unnest(p.proconfig) c where c like 'search_path=%')) then
      raise exception '% no es SECURITY DEFINER con search_path fijo. Se deshace todo.', f;
    end if;
  end loop;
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
