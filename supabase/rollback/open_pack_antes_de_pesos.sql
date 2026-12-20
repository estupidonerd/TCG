-- ============================================================================
-- ROLLBACK de 20261107000000_pack_draw_weights.sql (2.7.B): devuelve open_pack_for_user a como la dejó
-- 20260926000000_extract_open_pack_for_user.sql (sorteo uniforme dentro de la rareza, sin pesos) y quita las dos
-- columnas nuevas de game_settings (variant_draw_weight y weekly_featured_multiplier) con sus dos restricciones.
-- La huella vuelve a TOTAL 1917 c96fdd574d49f34cf16c597b3b991b84.
--
-- OJO: se pierden los valores que el admin haya puesto en esos dos ajustes. Los sobres ya abiertos no cambian.
--
-- Es seguro correrlo más de una vez. No se ejecuta automáticamente.
-- ============================================================================

begin;

create or replace function public.open_pack_for_user(p_user_id uuid, p_pack_type_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_pack public.pack_types%rowtype;
  v_selected_card_ids uuid[] := '{}';
  v_awarded jsonb := '[]'::jsonb;
  v_card_json jsonb;
  v_rarity public.card_rarity;
  v_card_id uuid;
  v_is_new boolean;
  v_current_qty integer;
  v_new_qty integer;
  v_base_pack_image_url text;
  v_pack_image_url text;
  v_trade_default text;
  i integer;
begin
  select * into v_pack from public.pack_types where id = p_pack_type_id;
  if not found then
    raise exception 'El tipo de sobre de este código ya no existe. Contacta a un admin.';
  end if;

  for i in 1..v_pack.cards_count loop
    if i = 1 and v_pack.guaranteed_rarity is not null then
      v_rarity := v_pack.guaranteed_rarity;
    else
      v_rarity := public.pick_weighted_rarity(v_pack.rarity_weights);
    end if;

    select id into v_card_id
    from public.cards
    where is_active
      and set_id = any(v_pack.allowed_set_ids)
      and rarity = v_rarity
    order by random()
    limit 1;

    if v_card_id is null then
      select id into v_card_id
      from public.cards
      where is_active
        and set_id = any(v_pack.allowed_set_ids)
      order by random()
      limit 1;
    end if;

    if v_card_id is null then
      raise exception 'No hay cartas disponibles para este sobre. Contacta a un admin.';
    end if;

    v_selected_card_ids := array_append(v_selected_card_ids, v_card_id);
  end loop;

  for i in 1..array_length(v_selected_card_ids, 1) loop
    v_card_id := v_selected_card_ids[i];

    select quantity into v_current_qty
    from public.user_cards
    where user_id = p_user_id and card_id = v_card_id;

    v_is_new := v_current_qty is null;

    select public.increase_user_card(p_user_id, v_card_id, 1) into v_new_qty;

    select jsonb_build_object(
      'card_id', c.id,
      'slug', c.slug,
      'name', c.name,
      'rarity', c.rarity,
      'image_front_url', c.image_front_url,
      'is_new', v_is_new,
      'quantity', v_new_qty,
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
    ) into v_card_json
    from public.cards c
    where c.id = v_card_id;

    v_awarded := v_awarded || jsonb_build_array(v_card_json);
  end loop;

  select pack_image_url into v_base_pack_image_url from public.game_settings where id = true;
  v_pack_image_url := coalesce(v_pack.image_url, v_base_pack_image_url);

  select trade_default into v_trade_default from public.profiles where id = p_user_id;

  return jsonb_build_object(
    'pack_type_name', v_pack.name,
    'pack_image_url', v_pack_image_url,
    'skin', v_pack.skin,
    'trade_default', v_trade_default,
    'cards', v_awarded
  );
end;
$$;

revoke execute on function public.open_pack_for_user(uuid, uuid) from public, anon, authenticated;
grant execute on function public.open_pack_for_user(uuid, uuid) to service_role;

comment on function public.open_pack_for_user(uuid, uuid) is
  'Interna: sortea y entrega las cartas de un tipo de sobre a un jugador. La llama redeem_code. Ningún jugador puede ejecutarla.';

-- Las restricciones se van con sus columnas.
alter table public.game_settings
  drop column if exists variant_draw_weight,
  drop column if exists weekly_featured_multiplier;

do $verificar$
begin
  if has_function_privilege('anon', 'public.open_pack_for_user(uuid, uuid)', 'execute')
     or has_function_privilege('authenticated', 'public.open_pack_for_user(uuid, uuid)', 'execute')
     or not has_function_privilege('service_role', 'public.open_pack_for_user(uuid, uuid)', 'execute') then
    raise exception 'open_pack_for_user no quedó cerrada solo para service_role. Se deshace todo.';
  end if;
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'game_settings'
             and column_name in ('variant_draw_weight', 'weekly_featured_multiplier')) then
    raise exception 'Siguen las columnas de pesos. Se deshace todo.';
  end if;
end
$verificar$;

commit;

notify pgrst, 'reload schema';
