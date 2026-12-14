-- ============================================================================
-- TIENDA, corrección: la carta misteriosa también puede dar legendarias (decisión del admin).
--
-- La migración 20261022000000_shop decía que la carta misteriosa jamás da legendarias: el admin
-- rechazaba un peso de legendaria y el sorteo (draw_shop_random_card) solo conocía común, rara y
-- épica. Ahora el admin puede ponerle peso de legendaria. Sigue sin dar nunca variantes, cartas
-- ocultas ni de expansiones ocultas; la legendaria sale entre las legendarias activas (y de las
-- expansiones elegidas, si hay). Si en la rareza sorteada no hay carta elegible, se sortea entre las
-- demás con peso, como antes.
--
-- Solo reemplaza tres funciones (CREATE OR REPLACE; mismas firmas y mismos permisos):
--   draw_shop_random_card, admin_upsert_shop_item y admin_economy_check (que ahora también avisa,
--   solo como recordatorio, de una carta misteriosa activa con peso de legendaria). No toca tablas.
--
-- Rollback: supabase/rollback/tienda_rollback.sql borra toda la tienda (esta migración no crea nada
-- propio); para volver solo a las funciones anteriores, correr de nuevo sus definiciones en
-- 20261022000000_shop.sql.
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase (primero en Pruebas).
-- ============================================================================

begin;

create or replace function public.draw_shop_random_card(p_user_id uuid, p_config jsonb)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_weights jsonb := coalesce(p_config -> 'weights', '{}'::jsonb);
  v_set_ids uuid[] := '{}';
  v_rarity text;
  v_w numeric;
  v_options text[] := '{}';
  v_option_weights numeric[] := '{}';
  v_total numeric := 0;
  v_roll numeric;
  v_cum numeric := 0;
  v_pick text;
  v_card uuid;
  i integer;
begin
  if jsonb_typeof(p_config -> 'set_ids') = 'array' then
    select coalesce(array_agg(e::uuid), '{}') into v_set_ids from jsonb_array_elements_text(p_config -> 'set_ids') e;
  end if;

  -- Solo las rarezas con peso y con al menos una carta elegible (la legendaria también, si el admin le puso peso).
  foreach v_rarity in array array['comun', 'rara', 'epica', 'legendaria'] loop
    v_w := coalesce((v_weights ->> v_rarity)::numeric, 0);
    if v_w > 0 and exists (
      select 1 from public.cards c join public.card_sets s on s.id = c.set_id
      where c.is_active and s.is_active and c.variant_of is null
        and c.rarity = v_rarity::public.card_rarity
        and (cardinality(v_set_ids) = 0 or c.set_id = any (v_set_ids))
    ) then
      v_options := v_options || v_rarity;
      v_option_weights := v_option_weights || v_w;
      v_total := v_total + v_w;
    end if;
  end loop;

  if v_total <= 0 then
    raise exception 'No hay cartas disponibles para esta carta misteriosa.';
  end if;

  v_roll := random() * v_total;
  v_pick := v_options[array_length(v_options, 1)];
  for i in 1..array_length(v_options, 1) loop
    v_cum := v_cum + v_option_weights[i];
    if v_roll < v_cum then
      v_pick := v_options[i];
      exit;
    end if;
  end loop;

  select c.id into v_card
  from public.cards c join public.card_sets s on s.id = c.set_id
  where c.is_active and s.is_active and c.variant_of is null
    and c.rarity = v_pick::public.card_rarity
    and (cardinality(v_set_ids) = 0 or c.set_id = any (v_set_ids))
  order by random()
  limit 1;

  return v_card;
end;
$$;

create or replace function public.admin_upsert_shop_item(
  p_id uuid,
  p_kind text,
  p_title text,
  p_description text,
  p_image_url text,
  p_ref_id uuid,
  p_quantity integer,
  p_config jsonb,
  p_price integer,
  p_active boolean,
  p_starts_at timestamptz,
  p_ends_at timestamptz,
  p_global_stock integer,
  p_per_user_limit integer,
  p_per_user_period text,
  p_sort_order integer
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_old public.shop_items;
  v_pack public.pack_types;
  v_config jsonb := '{}'::jsonb;
  v_quantity integer := coalesce(p_quantity, 1);
  v_max integer;
  v_key text;
  v_value jsonb;
  v_total numeric := 0;
  v_set text;
  v_row public.shop_items;
begin
  if p_kind = 'legendary' then
    raise exception 'La legendaria del ciclo se crea desde su propia pestaña (llega después).';
  end if;
  if p_kind in ('skin', 'back') then
    raise exception 'Disponible cuando existan los cosméticos.';
  end if;
  if p_kind is null or p_kind not in ('pack', 'shield', 'random_card', 'forge_token') then
    raise exception 'El tipo de artículo no es válido.';
  end if;
  if p_title is null or char_length(btrim(p_title)) not between 1 and 80 then
    raise exception 'El título es obligatorio y puede tener hasta 80 letras.';
  end if;
  if p_description is not null and char_length(p_description) > 300 then
    raise exception 'La descripción puede tener hasta 300 letras.';
  end if;
  if p_price is null or p_price not between 1 and 100000000 then
    raise exception 'El precio tiene que ser de 1 moneda o más.';
  end if;
  if p_per_user_period = 'season' then
    raise exception 'Disponible cuando existan las temporadas';
  end if;
  if p_per_user_limit is not null and (p_per_user_limit < 1 or p_per_user_period is null) then
    raise exception 'El límite por jugador necesita un número de 1 o más y un período.';
  end if;
  if p_per_user_limit is null and p_per_user_period is not null then
    p_per_user_period := null;
  end if;
  if p_global_stock is not null and p_global_stock < 0 then
    raise exception 'El stock no puede ser negativo.';
  end if;
  if p_starts_at is not null and p_ends_at is not null and p_ends_at <= p_starts_at then
    raise exception 'La fecha de fin tiene que ser posterior a la de inicio.';
  end if;

  if p_id is not null then
    select * into v_old from public.shop_items where id = p_id for update;
    if not found then
      raise exception 'Ese artículo no existe.';
    end if;
    if v_old.kind <> p_kind then
      raise exception 'El tipo de un artículo no se puede cambiar: crea uno nuevo.';
    end if;
    if p_global_stock is not null and p_global_stock < v_old.global_sold then
      raise exception 'El stock no puede ser menor que lo ya vendido (%).', v_old.global_sold;
    end if;
  end if;

  if p_kind = 'pack' then
    select * into v_pack from public.pack_types where id = p_ref_id;
    if p_ref_id is null or not found then
      raise exception 'Elige un tipo de sobre que exista.';
    end if;
    if v_pack.archived_at is not null then
      raise exception 'Ese tipo de sobre está archivado.';
    end if;
  elsif p_ref_id is not null then
    raise exception 'Este tipo de artículo no lleva un elemento asociado.';
  end if;

  if p_kind in ('shield', 'forge_token') then
    select max_quantity into v_max from public.item_catalog where item_key = p_kind;
    if v_quantity < 1 or (v_max is not null and v_quantity > v_max) then
      raise exception 'La cantidad por compra va de 1 a % (el máximo que cabe en el inventario).', coalesce(v_max, 1000);
    end if;
  else
    v_quantity := 1;
  end if;

  if p_kind = 'random_card' then
    if p_config is null or jsonb_typeof(p_config -> 'weights') <> 'object' then
      raise exception 'La carta misteriosa necesita pesos por rareza.';
    end if;
    for v_key, v_value in select * from jsonb_each(p_config -> 'weights') loop
      if v_key not in ('comun', 'rara', 'epica', 'legendaria') then
        raise exception 'La rareza «%» no existe (usa comun, rara, epica o legendaria).', v_key;
      end if;
      if jsonb_typeof(v_value) <> 'number' or (v_value #>> '{}')::numeric < 0 then
        raise exception 'Los pesos de la carta misteriosa tienen que ser números de 0 o más.';
      end if;
      v_total := v_total + (v_value #>> '{}')::numeric;
    end loop;
    if v_total <= 0 then
      raise exception 'Al menos una rareza de la carta misteriosa tiene que tener peso.';
    end if;
    if p_config -> 'set_ids' is not null then
      if jsonb_typeof(p_config -> 'set_ids') <> 'array' then
        raise exception 'Las expansiones de la carta misteriosa tienen que ser una lista.';
      end if;
      for v_set in select jsonb_array_elements_text(p_config -> 'set_ids') loop
        if not exists (select 1 from public.card_sets s where s.id::text = v_set) then
          raise exception 'Una de las expansiones elegidas no existe.';
        end if;
      end loop;
    end if;
    v_config := jsonb_build_object('weights', p_config -> 'weights',
                                   'set_ids', coalesce(p_config -> 'set_ids', '[]'::jsonb));
  end if;

  if p_id is null then
    insert into public.shop_items (kind, title, description, image_url, ref_id, quantity, config, price, active,
                                   starts_at, ends_at, global_stock, per_user_limit, per_user_period, sort_order)
    values (p_kind, btrim(p_title), nullif(btrim(p_description), ''), nullif(btrim(p_image_url), ''), p_ref_id,
            v_quantity, v_config, p_price, coalesce(p_active, false), p_starts_at, p_ends_at, p_global_stock,
            p_per_user_limit, p_per_user_period, coalesce(p_sort_order, 0))
    returning * into v_row;
  else
    update public.shop_items
    set title = btrim(p_title), description = nullif(btrim(p_description), ''),
        image_url = nullif(btrim(p_image_url), ''), ref_id = p_ref_id, quantity = v_quantity, config = v_config,
        price = p_price, active = coalesce(p_active, false), starts_at = p_starts_at, ends_at = p_ends_at,
        global_stock = p_global_stock, per_user_limit = p_per_user_limit, per_user_period = p_per_user_period,
        sort_order = coalesce(p_sort_order, 0)
    where id = p_id
    returning * into v_row;
  end if;

  return to_jsonb(v_row);
end;
$$;

create or replace function public.admin_economy_check()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_common integer;
  v_best integer;
  v_max_cards integer;
  v_checks jsonb := '[]'::jsonb;
  v_no_day_limit integer;
  r record;
begin
  select coins into v_common from public.forge_consolation_values where rarity = 'comun';
  select coalesce(max(coins), 0) into v_best from public.forge_consolation_values where rarity <> 'legendaria';
  select forge_max_cards into v_max_cards from public.game_settings where id = true;

  for r in select id, title, price from public.shop_items where active and kind = 'random_card' order by sort_order, created_at loop
    if r.price <= coalesce(v_common, 0) then
      v_checks := v_checks || jsonb_build_array(jsonb_build_object(
        'code', 'random_card_barata', 'level', 'warning', 'item_id', r.id,
        'message', format('La carta misteriosa «%s» cuesta %s: es igual o más barata que el consuelo de una carta común en la forja (%s). Conviene subirle el precio.', r.title, r.price, coalesce(v_common, 0))));
    end if;
  end loop;

  for r in select id, title, price, quantity from public.shop_items where active and kind = 'forge_token' order by sort_order, created_at loop
    if (r.price::numeric / r.quantity) <= (v_max_cards * v_best) then
      v_checks := v_checks || jsonb_build_array(jsonb_build_object(
        'code', 'forja_extra_barata', 'level', 'warning', 'item_id', r.id,
        'message', format('La forja extra «%s» cuesta %s por unidad: es igual o más barata que lo que una forja fallida devuelve como máximo (%s cartas × %s monedas = %s). Conviene subirle el precio.',
                          r.title, trim_scale(round(r.price::numeric / r.quantity, 2)), v_max_cards, v_best, v_max_cards * v_best)));
    end if;
  end loop;

  select count(*) into v_no_day_limit
  from public.shop_items
  where active and kind = 'forge_token' and not (per_user_limit is not null and per_user_period = 'day');
  if v_no_day_limit > 1 then
    v_checks := v_checks || jsonb_build_array(jsonb_build_object(
      'code', 'fichas_sin_limite_diario', 'level', 'warning', 'item_id', null,
      'message', format('Hay %s artículos de forja extra activos sin límite por día: se podrían hacer más forjas extra al día de las previstas.', v_no_day_limit)));
  end if;

  for r in
    select i.id, i.title from public.shop_items i join public.pack_types pt on pt.id = i.ref_id
    where i.active and i.kind = 'pack'
      and (coalesce((pt.rarity_weights ->> 'legendaria')::numeric, 0) > 0 or pt.guaranteed_rarity = 'legendaria')
    order by i.sort_order, i.created_at
  loop
    v_checks := v_checks || jsonb_build_array(jsonb_build_object(
      'code', 'sobre_con_legendaria', 'level', 'warning', 'item_id', r.id,
      'message', format('Aviso: el sobre «%s» se vende y su tipo de sobre puede dar legendarias (tiene peso de legendaria o la primera carta garantizada es legendaria). Es decisión tuya: solo te lo recordamos.', r.title)));
  end loop;

  for r in
    select id, title from public.shop_items
    where active and kind = 'random_card' and coalesce((config -> 'weights' ->> 'legendaria')::numeric, 0) > 0
    order by sort_order, created_at
  loop
    v_checks := v_checks || jsonb_build_array(jsonb_build_object(
      'code', 'carta_misteriosa_con_legendaria', 'level', 'warning', 'item_id', r.id,
      'message', format('Aviso: la carta misteriosa «%s» puede dar legendarias (tiene peso de legendaria). Es decisión tuya: solo te lo recordamos.', r.title)));
  end loop;

  if jsonb_array_length(v_checks) = 0 then
    v_checks := jsonb_build_array(jsonb_build_object(
      'code', 'ok', 'level', 'ok', 'item_id', null,
      'message', 'Todo bien: ninguna comprobación de equilibrio avisa nada.'));
  end if;
  return v_checks;
end;
$$;

revoke execute on function
  public.draw_shop_random_card(uuid, jsonb),
  public.admin_upsert_shop_item(uuid, text, text, text, text, uuid, integer, jsonb, integer, boolean, timestamptz, timestamptz, integer, integer, text, integer),
  public.admin_economy_check()
  from public, anon, authenticated;
grant execute on function
  public.draw_shop_random_card(uuid, jsonb),
  public.admin_upsert_shop_item(uuid, text, text, text, text, uuid, integer, jsonb, integer, boolean, timestamptz, timestamptz, integer, integer, text, integer),
  public.admin_economy_check()
  to service_role;

do $verificar$
declare
  f text;
begin
  foreach f in array array[
    'public.draw_shop_random_card(uuid, jsonb)',
    'public.admin_upsert_shop_item(uuid, text, text, text, text, uuid, integer, jsonb, integer, boolean, timestamptz, timestamptz, integer, integer, text, integer)',
    'public.admin_economy_check()'
  ] loop
    if has_function_privilege('anon', f, 'execute') or has_function_privilege('authenticated', f, 'execute')
       or not has_function_privilege('service_role', f, 'execute') then
      raise exception 'La función % no quedó solo para service_role. Se deshace todo.', f;
    end if;
    if exists (select 1 from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
               where p.oid = f::regprocedure and x.grantee = 0 and x.privilege_type = 'EXECUTE') then
      raise exception 'La función % tiene EXECUTE para PUBLIC. Se deshace todo.', f;
    end if;
  end loop;
end
$verificar$;

commit;
