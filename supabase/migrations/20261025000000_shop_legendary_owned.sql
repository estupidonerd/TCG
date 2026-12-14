-- ============================================================================
-- TIENDA, día 2, corrección: tener ya la carta NO impide comprar la legendaria del ciclo.
--
-- La migración 20261024000000_shop_legendary rechazaba la compra («ya_la_tienes») si el jugador ya
-- tenía la carta (por un sobre, por ejemplo). Decisión de Juan: se puede reclamar igual, una vez por
-- ciclo (la copia de más le sirve, por ejemplo, para cambiarla). Lo único que queda es la regla de una
-- compra por jugador y ciclo, y su estado y error se llaman ahora «ya_la_compraste» (antes
-- «ya_la_tienes», que ya no es cierto: puede tenerla sin haberla comprado).
--
-- Solo reemplaza dos funciones (CREATE OR REPLACE; mismas firmas y permisos): buy_shop_item y
-- legendary_state (la usan get_my_legendary y get_shop). No toca tablas.
-- Rollback: supabase/rollback/tienda_rollback.sql (borra toda la tienda).
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase (primero en Pruebas).
-- ============================================================================

begin;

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
    raise exception 'Disponible cuando existan los cosméticos.';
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

create or replace function public.legendary_state(p_user_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_now timestamptz := public.game_now();
  v_index integer := public.legendary_cycle_index(public.game_day());
  v_start timestamptz;
  v_end timestamptz;
  v_item public.shop_items;
  v_balance integer;
  v_status text;
begin
  select w.starts_at, w.ends_at into v_start, v_end from public.legendary_cycle_window(v_index) w;
  select coalesce((select balance from public.user_wallets where user_id = p_user_id), 0) into v_balance;

  select i.* into v_item
  from public.shop_items i
  join public.cards c on c.id = i.ref_id
  join public.card_sets s on s.id = c.set_id
  where i.kind = 'legendary' and i.active
    and i.starts_at <= v_now and i.ends_at > v_now
    and c.is_active and s.is_active and c.variant_of is null
  order by i.starts_at desc, i.created_at
  limit 1;

  if not found then
    v_status := 'sin_legendaria';
  elsif exists (select 1 from public.shop_purchases where user_id = p_user_id and item_id = v_item.id) then
    v_status := 'ya_la_compraste';
  elsif v_balance < v_item.price then
    v_status := 'saldo_insuficiente';
  else
    v_status := 'ok';
  end if;

  return jsonb_build_object(
    'cycle_number', v_index + 1,
    'starts_at', v_start,
    'ends_at', v_end,
    'seconds_left', greatest(0, floor(extract(epoch from (v_end - v_now)))::integer),
    'status', v_status,
    'item_id', case when v_status = 'sin_legendaria' then null else v_item.id end,
    'balance', v_balance,
    'price', case when v_status = 'sin_legendaria' then null else v_item.price end,
    'missing', case when v_status = 'sin_legendaria' then null else greatest(0, v_item.price - v_balance) end,
    'banner_url', case when v_status = 'sin_legendaria' then null else v_item.banner_url end,
    'card', case when v_status = 'sin_legendaria' then null else public.weekly_card_json(v_item.ref_id, p_user_id, false) end,
    'extra', null,
    -- ¿Hay alguna legendaria puesta en algún ciclo? Mientras no, la subpestaña dice «Muy pronto».
    'any_cycle', exists (select 1 from public.shop_items where kind = 'legendary' and active)
  );
end;
$$;

revoke execute on function public.buy_shop_item(uuid), public.legendary_state(uuid) from public, anon, authenticated;
grant execute on function public.buy_shop_item(uuid) to authenticated, service_role;
grant execute on function public.legendary_state(uuid) to service_role;

do $verificar$
begin
  if has_function_privilege('anon', 'public.buy_shop_item(uuid)', 'execute')
     or not has_function_privilege('authenticated', 'public.buy_shop_item(uuid)', 'execute')
     or not has_function_privilege('service_role', 'public.buy_shop_item(uuid)', 'execute') then
    raise exception 'buy_shop_item no quedó para authenticated y service_role. Se deshace todo.';
  end if;
  if has_function_privilege('anon', 'public.legendary_state(uuid)', 'execute')
     or has_function_privilege('authenticated', 'public.legendary_state(uuid)', 'execute')
     or not has_function_privilege('service_role', 'public.legendary_state(uuid)', 'execute') then
    raise exception 'legendary_state no quedó solo para service_role. Se deshace todo.';
  end if;
  if exists (select 1 from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
             where p.proname in ('buy_shop_item', 'legendary_state') and p.pronamespace = 'public'::regnamespace
               and x.grantee = 0 and x.privilege_type = 'EXECUTE') then
    raise exception 'Una de las funciones tiene EXECUTE para PUBLIC. Se deshace todo.';
  end if;
end
$verificar$;

commit;
