-- ============================================================================
-- COSMÉTICOS, los extras de la legendaria se ELIGEN entre los cosméticos ya creados (ya no se suben archivos).
--
-- Cambia (aditiva; no toca la 20261104, que ya corrió en Pruebas):
--   admin_set_legendary_extra(p_item_id, p_skin_id, p_back_id)   reemplaza a la firma (uuid, text, text, text).
--       Recibe ids de cosméticos que existan, cada uno opcional (null = no lleva). Sirve CUALQUIER cosmético:
--       también uno en venta o solo de premio. Ya no crea cosméticos «Extra de…». Fija los extras del ciclo al
--       estado pedido (los que ya no se piden se desenlazan; el cosmético no se borra). Mismas reglas: con
--       compras ya no se cambia; nada se anuncia antes de comprar.
--   admin_clear_legendary_extra(p_item_id)   se mantiene (llama a la firma nueva).
--   legendary_extra_json(p_item_id)          ahora trae el nombre y si el cosmético está activo (el admin avisa
--                                            al elegir uno apagado).
--   buy_shop_item                            al entregar los extras omite, sin error, un cosmético apagado.
--                                            El resto de su cuerpo es idéntico al de la 20261104.
--   admin_upsert_cosmetic                    ya no impide ponerle precio ni editar un cosmético que es extra de
--                                            un ciclo (ahora cualquiera puede serlo); el resto es idéntico.
-- Si un cosmético elegido se borra, el vínculo se quita solo (ON DELETE CASCADE de shop_item_bonuses).
--
-- Rollback: supabase/rollback/cosmeticos_extras_rollback.sql (restaura la firma anterior; la huella vuelve a la
-- de la 20261104).
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase (primero en Pruebas).
-- ============================================================================

begin;

-- El extra de una legendaria, para el admin: null si no tiene; si no, la skin y el dorso elegidos (con su nombre,
-- si están activos y sus archivos) y si ya está bloqueado (tiene compras).
create or replace function public.legendary_extra_json(p_item_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select case when exists (select 1 from public.shop_item_bonuses where item_id = p_item_id) then
    jsonb_build_object(
      'skin', (select jsonb_build_object('id', c.id, 'name', c.name, 'active', c.active,
                                         'cover_url', c.cover_url, 'mat_url', c.mat_url)
               from public.shop_item_bonuses b join public.cosmetics c on c.id = b.cosmetic_id
               where b.item_id = p_item_id and c.kind = 'skin' limit 1),
      'back', (select jsonb_build_object('id', c.id, 'name', c.name, 'active', c.active, 'back_url', c.back_url)
               from public.shop_item_bonuses b join public.cosmetics c on c.id = b.cosmetic_id
               where b.item_id = p_item_id and c.kind = 'back' limit 1),
      'locked', exists (select 1 from public.shop_purchases where item_id = p_item_id))
  end;
$$;

-- El extra sorpresa de la legendaria de un ciclo: se ELIGE entre los cosméticos creados. Los dos son opcionales y
-- son el estado FINAL que se quiere. Con compras de esa legendaria, el extra no se puede cambiar.
create or replace function public.admin_set_legendary_extra(p_item_id uuid, p_skin_id uuid, p_back_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_item public.shop_items;
  v_kind text;
begin
  -- El artículo primero (el mismo orden de buy_shop_item); si alguien compra a la vez, una de las dos espera.
  select * into v_item from public.shop_items where id = p_item_id for update;
  if not found or v_item.kind <> 'legendary' then
    raise exception 'Esa no es la legendaria de un ciclo.';
  end if;
  if exists (select 1 from public.shop_purchases where item_id = p_item_id) then
    raise exception 'Este ciclo ya tiene compras: no se puede cambiar el extra.';
  end if;

  if p_skin_id is not null then
    select kind into v_kind from public.cosmetics where id = p_skin_id;
    if not found then
      raise exception 'Ese cosmético no existe.';
    end if;
    if v_kind <> 'skin' then
      raise exception 'Ese cosmético no es una skin.';
    end if;
  end if;
  if p_back_id is not null then
    select kind into v_kind from public.cosmetics where id = p_back_id;
    if not found then
      raise exception 'Ese cosmético no existe.';
    end if;
    if v_kind <> 'back' then
      raise exception 'Ese cosmético no es un dorso.';
    end if;
  end if;

  delete from public.shop_item_bonuses
  where item_id = p_item_id and cosmetic_id is distinct from p_skin_id and cosmetic_id is distinct from p_back_id;
  if p_skin_id is not null then
    insert into public.shop_item_bonuses (item_id, cosmetic_id) values (p_item_id, p_skin_id) on conflict do nothing;
  end if;
  if p_back_id is not null then
    insert into public.shop_item_bonuses (item_id, cosmetic_id) values (p_item_id, p_back_id) on conflict do nothing;
  end if;

  return public.legendary_extra_json(p_item_id);
end;
$$;

-- Quita el extra del ciclo (los cosméticos no se borran: siguen en la lista de skins y dorsos).
create or replace function public.admin_clear_legendary_extra(p_item_id uuid)
returns jsonb
language sql
security definer
set search_path = public
as $$
  select public.admin_set_legendary_extra(p_item_id, null::uuid, null::uuid);
$$;

drop function if exists public.admin_set_legendary_extra(uuid, text, text, text);

-- buy_shop_item: al entregar los extras de la legendaria omite un cosmético apagado.
create or replace function public.buy_shop_item(p_item_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_day date := public.game_day();
  v_now timestamptz := public.game_now();
  v_item public.shop_items;
  v_pack public.pack_types;
  v_balance integer;
  v_status jsonb;
  v_purchase uuid := gen_random_uuid();
  v_delivery jsonb;
  v_card uuid;
  v_granted jsonb;
  v_fit integer;
  v_inv integer;
  v_max integer;
  v_cosmetic public.cosmetics;
  v_extras jsonb;
begin
  if v_uid is null then
    raise exception 'Necesitas iniciar sesión.';
  end if;
  if public.is_banned(v_uid) then
    raise exception 'Tu cuenta está inhabilitada temporalmente y no puede hacer compras.';
  end if;

  -- Candados por jugador, siempre en este orden (los mismos de la forja y del escudo automático): así
  -- esta compra nunca se cruza con ellos (ver el encabezado).
  perform pg_advisory_xact_lock(hashtextextended('forge:' || v_uid::text, 0));
  perform pg_advisory_xact_lock(hashtextextended('shield:' || v_uid::text, 0));

  select * into v_item from public.shop_items where id = p_item_id for update;
  if not found or not v_item.active
     or (v_item.starts_at is not null and v_item.starts_at > v_now)
     or (v_item.ends_at is not null and v_item.ends_at <= v_now) then
    raise exception 'Ese artículo no está disponible.';
  end if;
  if v_item.kind in ('skin', 'back') then
    -- Un cosmético: los cosméticos tienen que estar encendidos, el cosmético existir y estar activo, y no se
    -- vende lo que el jugador ya tiene (se rechaza ANTES de cobrar).
    if not coalesce((select cosmetics_enabled from public.game_settings where id = true), false) then
      raise exception 'Los cosméticos están apagados por ahora.';
    end if;
    select * into v_cosmetic from public.cosmetics where id = v_item.ref_id and kind = v_item.kind and active;
    if not found then
      raise exception 'Ese artículo no está disponible.';
    end if;
    if exists (select 1 from public.user_cosmetics where user_id = v_uid and cosmetic_id = v_cosmetic.id) then
      raise exception 'ya_lo_tienes';
    end if;
  end if;
  if v_item.per_user_period = 'season' then
    raise exception 'Disponible cuando existan las temporadas';
  end if;

  if v_item.kind = 'pack' then
    select * into v_pack from public.pack_types where id = v_item.ref_id;
    if not found or v_pack.archived_at is not null then
      raise exception 'Ese sobre no está disponible ahora.';
    end if;
  end if;

  if v_item.kind = 'legendary' then
    -- La carta tiene que seguir visible (activa, de una expansión activa y no una variante).
    if not exists (
      select 1 from public.cards c join public.card_sets s on s.id = c.set_id
      where c.id = v_item.ref_id and c.is_active and s.is_active and c.variant_of is null
    ) then
      raise exception 'Esa carta no está disponible.';
    end if;
    -- Una sola por jugador y ciclo. Tener ya la carta (por un sobre, por ejemplo) NO lo impide: se puede
    -- reclamar igual (la copia de más sirve, por ejemplo, para cambiarla).
    if exists (select 1 from public.shop_purchases where user_id = v_uid and item_id = v_item.id) then
      raise exception 'ya_la_compraste';
    end if;
  end if;

  select coalesce((select balance from public.user_wallets where user_id = v_uid), 0) into v_balance;
  v_status := public.shop_item_status(v_item, v_uid, v_day, v_balance);
  if v_status ->> 'status' <> 'ok' then
    raise exception '%', v_status ->> 'status';
  end if;

  -- Cobra (bloquea el saldo y falla con saldo_insuficiente si no alcanza) y solo entonces entrega.
  v_balance := public.spend_coins(v_uid, v_item.price, 'shop_purchase', 'shop', v_item.id::text,
                                  'shop:' || v_purchase::text);

  if v_item.kind = 'pack' then
    v_delivery := public.open_pack_for_user(v_uid, v_item.ref_id);
  elsif v_item.kind = 'random_card' then
    v_card := public.draw_shop_random_card(v_uid, v_item.config);
    v_granted := public.grant_cards_to_user(
      v_uid, jsonb_build_array(jsonb_build_object('card_id', v_card, 'quantity', 1)));
    v_delivery := jsonb_build_object('card', v_granted -> 0);
  elsif v_item.kind = 'legendary' then
    v_granted := public.grant_cards_to_user(
      v_uid, jsonb_build_array(jsonb_build_object('card_id', v_item.ref_id, 'quantity', 1)));
    v_delivery := jsonb_build_object('card', v_granted -> 0);
    -- Los extras sorpresa del ciclo (si los tiene): se entregan con la carta. Un cosmético elegido que esté apagado
    -- se omite sin error, y solo se avisan los que de verdad se entregaron (uno que el jugador ya tenía no se lista).
    v_extras := '[]'::jsonb;
    for v_cosmetic in
      select c.* from public.shop_item_bonuses b join public.cosmetics c on c.id = b.cosmetic_id
      where b.item_id = v_item.id and c.active order by c.kind desc, c.name
    loop
      if public.grant_cosmetic(v_uid, v_cosmetic.id, 'legendary') then
        v_extras := v_extras || jsonb_build_array(public.cosmetic_brief_json(v_cosmetic));
      end if;
    end loop;
    v_delivery := v_delivery || jsonb_build_object('extras', v_extras);
  elsif v_item.kind in ('skin', 'back') then
    perform public.grant_cosmetic(v_uid, v_cosmetic.id, 'shop');
    v_delivery := jsonb_build_object('cosmetic', public.cosmetic_brief_json(v_cosmetic));
  else
    -- shield o forge_token: entrega la cantidad completa o nada.
    begin
      v_fit := public.grant_item(v_uid, v_item.kind, v_item.quantity, 'shop_purchase', 'shop:' || v_purchase::text, null);
    exception when others then
      -- Si otro movimiento llenó el inventario justo ahora, es «inventario lleno» (no un límite de la tienda).
      if sqlerrm = 'limite_alcanzado' then
        raise exception 'inventario_lleno';
      end if;
      raise;
    end;
    if v_fit < v_item.quantity then
      raise exception 'inventario_lleno';
    end if;
    select coalesce((select quantity from public.user_items where user_id = v_uid and item_key = v_item.kind), 0),
           (select max_quantity from public.item_catalog where item_key = v_item.kind)
      into v_inv, v_max;
    v_delivery := jsonb_build_object('item_key', v_item.kind, 'quantity', v_fit, 'inventory', v_inv, 'max', v_max);
  end if;

  update public.shop_items set global_sold = global_sold + 1 where id = v_item.id;
  insert into public.shop_purchases (id, user_id, item_id, price_paid, game_day)
  values (v_purchase, v_uid, v_item.id, v_item.price, v_day);

  return jsonb_build_object(
    'purchase_id', v_purchase,
    'kind', v_item.kind,
    'title', v_item.title,
    'price_paid', v_item.price,
    'balance', v_balance,
    'delivery', v_delivery
  );
end;
$$;

-- admin_upsert_cosmetic: ya no se impide ponerle precio ni editar un cosmético que es extra de un ciclo.
create or replace function public.admin_upsert_cosmetic(
  p_id uuid,
  p_kind text,
  p_name text,
  p_description text,
  p_cover_url text,
  p_mat_url text,
  p_back_url text,
  p_preview_url text,
  p_active boolean,
  p_price integer,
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
  v_old public.cosmetics;
  v_row public.cosmetics;
  v_item public.shop_items;
  v_cover text := nullif(btrim(p_cover_url), '');
  v_mat text := nullif(btrim(p_mat_url), '');
  v_back text := nullif(btrim(p_back_url), '');
  v_preview text := nullif(btrim(p_preview_url), '');
  v_limit integer;
  v_period text;
  v_image text;
begin
  if p_kind is null or p_kind not in ('skin', 'back') then
    raise exception 'El tipo tiene que ser skin o dorso.';
  end if;
  if p_name is null or char_length(btrim(p_name)) not between 1 and 80 then
    raise exception 'El nombre es obligatorio y puede tener hasta 80 letras.';
  end if;
  if p_description is not null and char_length(p_description) > 300 then
    raise exception 'La descripción puede tener hasta 300 letras.';
  end if;
  if not (public.cosmetic_url_ok(v_cover) and public.cosmetic_url_ok(v_mat)
          and public.cosmetic_url_ok(v_back) and public.cosmetic_url_ok(v_preview)) then
    raise exception 'Una de las direcciones de archivo no es válida: tiene que ser un archivo subido al almacén de cosméticos.';
  end if;
  if p_kind = 'skin' then
    if v_cover is null and v_mat is null then
      raise exception 'Una skin necesita al menos el cover o el mat.';
    end if;
    if v_back is not null then
      raise exception 'Una skin no lleva dorso.';
    end if;
  else
    if v_back is null then
      raise exception 'Un dorso necesita su archivo.';
    end if;
    if v_cover is not null or v_mat is not null then
      raise exception 'Un dorso no lleva cover ni mat.';
    end if;
  end if;
  if p_price is not null and p_price not between 1 and 100000000 then
    raise exception 'El precio tiene que ser de 1 moneda o más.';
  end if;
  if p_global_stock is not null and p_global_stock < 0 then
    raise exception 'El stock no puede ser negativo.';
  end if;
  if p_per_user_period = 'season' then
    raise exception 'Disponible cuando existan las temporadas';
  end if;
  if p_per_user_limit is not null and p_per_user_limit < 1 then
    raise exception 'El límite por jugador tiene que ser de 1 o más.';
  end if;
  v_limit := coalesce(p_per_user_limit, 1);
  v_period := case when p_per_user_limit is null then 'forever' else coalesce(p_per_user_period, 'forever') end;

  if p_id is not null then
    -- Primero el artículo, después el cosmético (el mismo orden de buy_shop_item).
    select * into v_item from public.shop_items where kind in ('skin', 'back') and ref_id = p_id for update;
    select * into v_old from public.cosmetics where id = p_id for no key update;
    if not found then
      raise exception 'Ese cosmético no existe.';
    end if;
    if v_old.kind <> p_kind then
      raise exception 'El tipo de un cosmético no se puede cambiar: crea uno nuevo.';
    end if;
  end if;

  if p_id is null then
    insert into public.cosmetics (kind, name, description, cover_url, mat_url, back_url, preview_url, active)
    values (p_kind, btrim(p_name), nullif(btrim(p_description), ''), v_cover, v_mat, v_back, v_preview,
            coalesce(p_active, false))
    returning * into v_row;
  else
    update public.cosmetics
    set name = btrim(p_name), description = nullif(btrim(p_description), ''), cover_url = v_cover, mat_url = v_mat,
        back_url = v_back, preview_url = v_preview, active = coalesce(p_active, false)
    where id = p_id
    returning * into v_row;
  end if;

  v_image := coalesce(v_preview, case p_kind when 'skin' then coalesce(v_cover, v_mat) else v_back end);

  if p_price is not null then
    if v_item.id is null then
      insert into public.shop_items (kind, title, description, image_url, ref_id, quantity, config, price, active,
                                     global_stock, per_user_limit, per_user_period, sort_order)
      values (p_kind, v_row.name, v_row.description, v_image, v_row.id, 1, '{}'::jsonb, p_price, v_row.active,
              p_global_stock, v_limit, v_period, coalesce(p_sort_order, 0))
      returning * into v_item;
    else
      if p_global_stock is not null and p_global_stock < v_item.global_sold then
        raise exception 'El stock no puede ser menor que lo ya vendido (%).', v_item.global_sold;
      end if;
      update public.shop_items
      set title = v_row.name, description = v_row.description, image_url = v_image, price = p_price,
          active = v_row.active, global_stock = p_global_stock, per_user_limit = v_limit,
          per_user_period = v_period, sort_order = coalesce(p_sort_order, 0)
      where id = v_item.id
      returning * into v_item;
    end if;
  elsif v_item.id is not null then
    -- Precio vacío: ya no se vende. Con compras se apaga (historial); sin compras se borra.
    if exists (select 1 from public.shop_purchases where item_id = v_item.id) then
      update public.shop_items set active = false where id = v_item.id returning * into v_item;
    else
      delete from public.shop_items where id = v_item.id;
      v_item := null;
    end if;
  end if;

  return jsonb_build_object('cosmetic', to_jsonb(v_row),
                            'item', case when v_item.id is not null then to_jsonb(v_item) end);
end;
$$;

revoke execute on function
  public.legendary_extra_json(uuid),
  public.admin_set_legendary_extra(uuid, uuid, uuid),
  public.admin_clear_legendary_extra(uuid),
  public.buy_shop_item(uuid),
  public.admin_upsert_cosmetic(uuid, text, text, text, text, text, text, text, boolean, integer, integer, integer, text, integer)
  from public, anon, authenticated;
grant execute on function
  public.legendary_extra_json(uuid),
  public.admin_set_legendary_extra(uuid, uuid, uuid),
  public.admin_clear_legendary_extra(uuid),
  public.admin_upsert_cosmetic(uuid, text, text, text, text, text, text, text, boolean, integer, integer, integer, text, integer)
  to service_role;
grant execute on function public.buy_shop_item(uuid) to authenticated, service_role;

do $verificar$
declare
  f text;
  v_servicio text[] := array[
    'public.legendary_extra_json(uuid)',
    'public.admin_set_legendary_extra(uuid, uuid, uuid)',
    'public.admin_clear_legendary_extra(uuid)',
    'public.admin_upsert_cosmetic(uuid, text, text, text, text, text, text, text, boolean, integer, integer, integer, text, integer)'
  ];
begin
  foreach f in array v_servicio loop
    if has_function_privilege('anon', f, 'execute') or has_function_privilege('authenticated', f, 'execute')
       or not has_function_privilege('service_role', f, 'execute') then
      raise exception 'La función % tiene que ser solo de service_role. Se deshace todo.', f;
    end if;
  end loop;
  if has_function_privilege('anon', 'public.buy_shop_item(uuid)', 'execute')
     or not has_function_privilege('authenticated', 'public.buy_shop_item(uuid)', 'execute')
     or not has_function_privilege('service_role', 'public.buy_shop_item(uuid)', 'execute') then
    raise exception 'buy_shop_item no quedó para authenticated y service_role. Se deshace todo.';
  end if;
  if exists (select 1 from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
             where p.pronamespace = 'public'::regnamespace
               and p.proname in ('legendary_extra_json', 'admin_set_legendary_extra', 'admin_clear_legendary_extra',
                                 'buy_shop_item', 'admin_upsert_cosmetic')
               and x.grantee = 0 and x.privilege_type = 'EXECUTE') then
    raise exception 'Una de las funciones tiene EXECUTE para PUBLIC. Se deshace todo.';
  end if;
  -- La firma vieja ya no existe.
  if to_regprocedure('public.admin_set_legendary_extra(uuid, text, text, text)') is not null then
    raise exception 'Sigue existiendo la firma anterior de admin_set_legendary_extra. Se deshace todo.';
  end if;
end
$verificar$;

commit;
