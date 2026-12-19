-- ============================================================================
-- ROLLBACK de 20261104000000_cosmetics.sql (cosméticos del jugador): deja la base exactamente como estaba
-- antes (huella TOTAL 1803 adf69ae93392172d3a10e914fd3fe117).
--
--   1. Se detiene sin cambiar nada si el bucket cosmetics todavía tiene archivos (bórralos antes desde
--      Storage, en el panel, o con «Quitar archivo» en /admin).
--   2. Devuelve las tres funciones que la migración reemplazó (buy_shop_item, get_shop y
--      admin_list_legendary_cycles) a su texto anterior (20261025 y 20261024).
--   3. Borra las funciones nuevas, los artículos de la tienda de tipo skin y dorso (los que ya tienen compras
--      se quedan apagados para no perder el historial), las cuatro tablas nuevas, la columna
--      game_settings.cosmetics_enabled y el bucket cosmetics.
--
-- OJO: los jugadores PIERDEN todos sus cosméticos y lo que tenían equipado. Las monedas que gastaron en
-- cosméticos NO se devuelven (siguen en su historial con el motivo shop_purchase). Los archivos de los extras de
-- las legendarias también desaparecen.
--
-- Es seguro correrlo más de una vez. No se ejecuta automáticamente.
-- ============================================================================

begin;

do $revisar$
begin
  if exists (select 1 from storage.objects where bucket_id = 'cosmetics') then
    raise exception 'El bucket cosmetics todavía tiene archivos. Bórralos desde Storage (o con «Quitar archivo» en el admin) y vuelve a correr este rollback. No se cambió nada.';
  end if;
end
$revisar$;

-- 2. Las tres funciones, como estaban.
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

create or replace function public.get_shop()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_day date := public.game_day();
  v_now timestamptz := public.game_now();
  v_balance integer;
begin
  if v_uid is null then
    raise exception 'Necesitas iniciar sesión.';
  end if;
  select coalesce((select balance from public.user_wallets where user_id = v_uid), 0) into v_balance;

  return jsonb_build_object(
    'balance', v_balance,
    'legendary', (select case when st ->> 'status' = 'sin_legendaria' then null else st end
                  from (select public.legendary_state(v_uid) as st) q),
    'items', coalesce((
      select jsonb_agg(x.item order by x.sort_order, x.created_at)
      from (
        select i.sort_order, i.created_at,
               jsonb_build_object(
                 'id', i.id,
                 'kind', i.kind,
                 'title', i.title,
                 'description', i.description,
                 'image_url', coalesce(i.image_url, case when i.kind = 'pack' then coalesce(pt.image_url, gs.pack_image_url) end),
                 'skin', case when i.kind = 'pack' then pt.skin end,
                 'price', i.price,
                 'quantity', i.quantity,
                 'per_user_limit', i.per_user_limit,
                 'per_user_period', i.per_user_period
               ) || public.shop_item_status(i, v_uid, v_day, v_balance) as item
        from public.shop_items i
        cross join public.game_settings gs
        left join public.pack_types pt on i.kind = 'pack' and pt.id = i.ref_id
        where gs.id = true
          and i.active
          and (i.starts_at is null or i.starts_at <= v_now)
          and (i.ends_at is null or i.ends_at > v_now)
          and i.kind in ('pack', 'shield', 'random_card', 'forge_token')
          and i.per_user_period is distinct from 'season'
          and (i.kind <> 'pack' or (pt.id is not null and pt.archived_at is null))
      ) x
    ), '[]'::jsonb)
  );
end;
$$;

create or replace function public.admin_list_legendary_cycles(p_from integer default null, p_count integer default 13)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_now timestamptz := public.game_now();
  v_current integer := public.legendary_cycle_index(public.game_day());
  v_first integer;
begin
  if p_count is null or p_count < 1 or p_count > 60 then
    raise exception 'Se pueden pedir de 1 a 60 ciclos.';
  end if;
  v_first := coalesce(p_from, v_current + 1) - 1;

  return jsonb_build_object(
    'current_cycle', v_current + 1,
    'cycles', coalesce((
      select jsonb_agg(row order by n)
      from (
        select g.n,
          jsonb_build_object(
            'cycle_number', g.n + 1,
            'starts_at', w.starts_at,
            'ends_at', w.ends_at,
            'starts_day', (w.starts_at at time zone 'America/Bogota')::date,
            'ends_day', (w.ends_at at time zone 'America/Bogota')::date - 1,
            'item_id', i.id,
            'card', case when i.id is not null and i.active then (
                      select jsonb_build_object('card_id', c.id, 'name', c.name, 'rarity', c.rarity,
                                                'image_front_url', c.image_front_url,
                                                'visible', (c.is_active and s.is_active and c.variant_of is null))
                      from public.cards c join public.card_sets s on s.id = c.set_id where c.id = i.ref_id) end,
            'price', coalesce(i.price, 2000),
            'banner_url', i.banner_url,
            'extra', null,
            'status', case
                        when i.id is null or not i.active then 'sin carta'
                        when v_now < w.starts_at then 'lista'
                        when v_now >= w.ends_at then 'cerrada'
                        else 'activa' end,
            'purchases', coalesce((select count(*) from public.shop_purchases sp where sp.item_id = i.id), 0)
          ) as row
        from generate_series(v_first, v_first + p_count - 1) as g(n)
        cross join lateral public.legendary_cycle_window(g.n) w
        left join lateral (
          select * from public.shop_items x
          where x.kind = 'legendary'
            and x.starts_at >= w.starts_at - interval '7 days' and x.starts_at < w.starts_at + interval '7 days'
          order by (x.starts_at = w.starts_at) desc, x.created_at limit 1
        ) i on true
      ) t
    ), '[]'::jsonb)
  );
end;
$$;

revoke execute on function public.buy_shop_item(uuid), public.get_shop() from public, anon, authenticated;
grant execute on function public.buy_shop_item(uuid), public.get_shop() to authenticated, service_role;
revoke execute on function public.admin_list_legendary_cycles(integer, integer) from public, anon, authenticated;
grant execute on function public.admin_list_legendary_cycles(integer, integer) to service_role;

-- 3. Lo nuevo.
drop function if exists public.admin_clear_legendary_extra(uuid);
drop function if exists public.admin_set_legendary_extra(uuid, text, text, text);
drop function if exists public.admin_give_cosmetic(uuid, uuid);
drop function if exists public.admin_list_cosmetics();
drop function if exists public.admin_delete_cosmetic(uuid);
drop function if exists public.admin_set_cosmetic_active(uuid, boolean);
drop function if exists public.admin_upsert_cosmetic(uuid, text, text, text, text, text, text, text, boolean, integer, integer, integer, text, integer);
drop function if exists public.equip_cosmetics(uuid, uuid);
drop function if exists public.get_my_cosmetics();
drop function if exists public.grant_cosmetic(uuid, uuid, text);
drop function if exists public.legendary_extra_json(uuid);

-- Los artículos de la tienda de tipo skin y dorso: los que no tienen compras se borran; los demás se apagan.
update public.shop_items set active = false where kind in ('skin', 'back');
delete from public.shop_items si
where si.kind in ('skin', 'back')
  and not exists (select 1 from public.shop_purchases sp where sp.item_id = si.id);

-- Usan el tipo de la tabla cosmetics: se borran antes que ella.
do $borrar$
begin
  if to_regtype('public.cosmetics') is not null then
    execute 'drop function if exists public.cosmetic_player_json(public.cosmetics)';
    execute 'drop function if exists public.cosmetic_brief_json(public.cosmetics)';
  end if;
end
$borrar$;
drop function if exists public.cosmetic_url_ok(text);

drop table if exists public.shop_item_bonuses;
drop table if exists public.user_equipped_cosmetics;
drop table if exists public.user_cosmetics;
drop table if exists public.cosmetics;

alter table public.game_settings drop column if exists cosmetics_enabled;

delete from storage.buckets where id = 'cosmetics';

commit;

notify pgrst, 'reload schema';
