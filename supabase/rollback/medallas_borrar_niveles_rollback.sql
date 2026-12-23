-- ============================================================================
-- ROLLBACK de 20261116000000_medal_delete_levels (1.3.D). Borra las dos funciones nuevas y devuelve
-- admin_save_medal_family a la de 20261115000000. NO recupera niveles borrados (para eso está el respaldo) ni toca
-- datos: una familia manual con varios niveles se queda así, pero no se puede guardar desde el panel mientras tenga
-- más de uno. Se puede correr más de una vez.
-- ============================================================================

begin;

drop function if exists public.admin_delete_medal_level(uuid, text);
drop function if exists public.admin_release_medal_card(uuid);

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

revoke execute on function public.admin_save_medal_family(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.admin_save_medal_family(uuid, jsonb) to service_role;

commit;

notify pgrst, 'reload schema';
