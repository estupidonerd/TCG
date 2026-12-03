-- ============================================================================
-- REFACTOR 1.2 -- extrae de redeem_code el sorteo y la entrega de cartas a una
-- función interna, open_pack_for_user, para poder reutilizarla después (por
-- ejemplo, una tienda). SIN NINGÚN CAMBIO DE COMPORTAMIENTO: redeem_code
-- devuelve exactamente el mismo JSON y deja las mismas filas.
--
--   redeem_code(p_code)  (a) validación del código, registro del canje y
--                        contador. Llama a open_pack_for_user para (b).
--   open_pack_for_user(p_user_id, p_pack_type_id)  (b) sorteo por rareza,
--                        selección de cartas, entrega con increase_user_card
--                        (privacidad y protección de mazos), imagen y piel del
--                        sobre, trade_default y armado del resultado. Devuelve
--                        todo MENOS redemption_id.
--
-- El registro del canje necesita las cartas entregadas y el resultado necesita
-- el id del canje: por eso redeem_code registra con resultado->'cards' y
-- devuelve resultado || {redemption_id}. En jsonb el orden de las claves no
-- cuenta, así que el JSON final es el mismo. Todo sigue en una sola
-- transacción y con el mismo bloqueo de la fila del código (FOR UPDATE).
--
-- Seguridad: open_pack_for_user recibe un id de usuario y confía en él, así
-- que NINGÚN jugador puede llamarla: EXECUTE revocado a PUBLIC, anon y
-- authenticated; solo service_role (y redeem_code, que corre como su dueño).
-- Se verifica al final.
--
-- redeem_code sigue comparando el vencimiento con now() (no game_now()): es
-- una función existente y este cambio no altera su comportamiento.
--
-- No agrega ni quita tablas ni columnas.
-- Rollback: supabase/rollback/redeem_code_antes_de_extraccion.sql
--
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase
-- (primero en el proyecto de pruebas).
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- (b) Interna: sorteo y entrega de un sobre a un jugador.
-- ----------------------------------------------------------------------------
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

-- ----------------------------------------------------------------------------
-- (a) redeem_code: valida el código, abre el sobre con open_pack_for_user,
-- registra el canje y sube el contador.
-- ----------------------------------------------------------------------------
create or replace function public.redeem_code(p_code text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_clean text;
  v_lookup_code text;
  v_code_row public.codes%rowtype;
  v_already_redeemed boolean;
  v_result jsonb;
  v_redemption_id uuid;
begin
  if v_user_id is null then
    raise exception 'Tienes que iniciar sesión para canjear un código.';
  end if;

  if public.is_banned(v_user_id) then
    raise exception 'Tu cuenta está inhabilitada temporalmente y no puede canjear códigos.';
  end if;

  if p_code is null or length(trim(p_code)) = 0 then
    raise exception 'Ingresa un código.';
  end if;

  v_clean := upper(regexp_replace(p_code, '[^A-Za-z0-9]', '', 'g'));
  if length(v_clean) <> 12 then
    raise exception 'Ese código no existe.';
  end if;
  v_lookup_code := substr(v_clean, 1, 4) || '-' || substr(v_clean, 5, 4) || '-' || substr(v_clean, 9, 4);

  select * into v_code_row
  from public.codes
  where code = v_lookup_code
  for update;

  if not found then
    raise exception 'Ese código no existe.';
  end if;

  if not v_code_row.is_active then
    raise exception 'Ese código ya no está activo.';
  end if;

  if v_code_row.expires_at is not null and v_code_row.expires_at < now() then
    raise exception 'Ese código venció.';
  end if;

  if v_code_row.uses_count >= v_code_row.max_uses then
    raise exception 'Ese código ya alcanzó el máximo de usos.';
  end if;

  if v_code_row.one_per_user then
    select exists(
      select 1 from public.redemptions
      where code_id = v_code_row.id and user_id = v_user_id
    ) into v_already_redeemed;

    if v_already_redeemed then
      raise exception 'Ya canjeaste este código antes.';
    end if;
  end if;

  perform 1 from public.pack_types where id = v_code_row.pack_type_id;
  if not found then
    raise exception 'El tipo de sobre de este código ya no existe. Contacta a un admin.';
  end if;

  v_result := public.open_pack_for_user(v_user_id, v_code_row.pack_type_id);

  insert into public.redemptions (code_id, user_id, cards_awarded)
  values (v_code_row.id, v_user_id, v_result -> 'cards')
  returning id into v_redemption_id;

  update public.codes
  set uses_count = uses_count + 1
  where id = v_code_row.id;

  return v_result || jsonb_build_object('redemption_id', v_redemption_id);
end;
$$;

-- ----------------------------------------------------------------------------
-- Verificación de permisos: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
begin
  if has_function_privilege('anon', 'public.open_pack_for_user(uuid, uuid)', 'execute')
     or has_function_privilege('authenticated', 'public.open_pack_for_user(uuid, uuid)', 'execute')
     or not has_function_privilege('service_role', 'public.open_pack_for_user(uuid, uuid)', 'execute') then
    raise exception 'open_pack_for_user no quedó cerrada solo para service_role. Se deshace todo.';
  end if;

  if has_function_privilege('anon', 'public.redeem_code(text)', 'execute')
     or not has_function_privilege('authenticated', 'public.redeem_code(text)', 'execute')
     or not has_function_privilege('service_role', 'public.redeem_code(text)', 'execute') then
    raise exception 'Los permisos de redeem_code cambiaron. Se deshace todo.';
  end if;
end
$verificar$;

commit;

notify pgrst, 'reload schema';
