-- ============================================================================
-- SOBRE DE LA LEGENDARIA AL COMPRARLA (2.26). Cada ciclo de la legendaria puede llevar su propia imagen de sobre y su
-- propia piel, opcionales; son SOLO estéticas. Sin elección, el sobre es el base de siempre.
--
-- Orden del sobre al comprar: a) la imagen del ciclo, b) la imagen base de /admin/ajustes (game_settings.pack_image_url,
-- la misma que usan en /canjear los tipos de sobre sin imagen), c) el degradado violeta y rojo con emoji. La piel del
-- ciclo se dibuja encima de la imagen que resulte. buy_shop_item entrega la imagen YA resuelta, igual que redeem_code.
--
-- Cambia (aditiva; no toca ninguna migración ya corrida):
--   shop_items.pack_image_url   texto, nulo: la imagen del sobre del ciclo (bucket card-images, carpeta legendary-packs).
--   shop_items.pack_skin        'normal' (por defecto), 'dorado' o 'tornasolado'.
--   shop_items_pack_only_legendary   solo la legendaria las usa (el resto de artículos: nulo y 'normal').
--   admin_set_legendary_pack(p_item_id, p_pack_image_url, p_pack_skin)   NUEVA. Solo toca esas dos columnas y funciona
--       SIEMPRE (también con el ciclo en curso y con compras: es solo estético). Estado final de los dos valores.
--   buy_shop_item               la entrega de la legendaria suma pack_image_url (resuelta) y skin. El resto de su cuerpo
--                               es idéntico al de la 20261105.
--   admin_list_legendary_cycles suma pack_image_url y pack_skin de cada ciclo (solo el admin).
--   admin_set_legendary_extra   ya NO se bloquea con compras: el extra se puede cambiar siempre. Quien ya compró no lo
--                               recibe (la entrega ocurre al comprar); solo lo recibe quien compre después.
-- Los jugadores no ven nada del sobre antes de comprar: legendary_state, get_my_legendary y get_shop no cambian y
-- arman su JSON con claves explícitas.
--
-- Rollback: supabase/rollback/sobre_legendaria_rollback.sql (la huella vuelve a TOTAL 1911 f43a2dbb…).
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase (primero en Pruebas).
-- ============================================================================

begin;

alter table public.shop_items
  add column pack_image_url text,
  add column pack_skin text not null default 'normal';

alter table public.shop_items
  add constraint shop_items_pack_skin_valid check (pack_skin in ('normal', 'dorado', 'tornasolado')),
  add constraint shop_items_pack_only_legendary check (kind = 'legendary' or (pack_image_url is null and pack_skin = 'normal'));

comment on column public.shop_items.pack_image_url is
  'Solo legendaria: imagen del sobre con que se abre la compra (bucket card-images, carpeta legendary-packs). Nula = se usa la base de game_settings.pack_image_url y, si tampoco hay, el degradado.';
comment on column public.shop_items.pack_skin is
  'Solo legendaria: piel cosmética del sobre de la compra (normal, dorado o tornasolado). Se dibuja encima de la imagen que resulte.';

-- El sobre de la compra de una legendaria: estado FINAL de la imagen (nula = ninguna propia) y de la piel (nula = normal).
-- Siempre se puede (es solo estético). Devuelve la imagen anterior para que el servidor borre su archivo.
create or replace function public.admin_set_legendary_pack(p_item_id uuid, p_pack_image_url text, p_pack_skin text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_item public.shop_items;
  v_image text := nullif(btrim(p_pack_image_url), '');
  v_skin text := coalesce(nullif(btrim(p_pack_skin), ''), 'normal');
begin
  -- El artículo primero (el mismo orden de buy_shop_item); si alguien compra a la vez, una de las dos espera.
  select * into v_item from public.shop_items where id = p_item_id for update;
  if not found or v_item.kind <> 'legendary' then
    raise exception 'Esa no es la legendaria de un ciclo.';
  end if;
  if v_skin not in ('normal', 'dorado', 'tornasolado') then
    raise exception 'La piel del sobre no es válida.';
  end if;
  if v_image is not null and (
       char_length(v_image) > 500
       or v_image !~ '^https?://[^[:space:]]+/storage/v1/object/public/card-images/legendary-packs/[0-9a-f-]{36}\.(png|jpg|webp)$') then
    raise exception 'La imagen del sobre tiene que ser un archivo subido a la carpeta de sobres de la legendaria.';
  end if;

  update public.shop_items set pack_image_url = v_image, pack_skin = v_skin where id = p_item_id;

  return jsonb_build_object('item_id', p_item_id, 'pack_image_url', v_image, 'pack_skin', v_skin,
                            'previous_pack_image_url', v_item.pack_image_url);
end;
$$;

-- El extra sorpresa: ya se puede cambiar siempre (con compras también). Solo lo recibe quien compre después.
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

-- buy_shop_item: la entrega de la legendaria trae el sobre (imagen resuelta y piel).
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
    -- La entrega lleva también el sobre en que se abre la compra (2.26), con el mismo formato que la de un sobre:
    -- la imagen YA resuelta (la del ciclo; si no tiene, la base de /admin/ajustes; si tampoco, nula = el degradado)
    -- y la piel del ciclo. Sin nada elegido, es el sobre base de siempre.
    v_delivery := jsonb_build_object(
      'card', v_granted -> 0,
      'pack_image_url', coalesce(v_item.pack_image_url, (select pack_image_url from public.game_settings where id = true)),
      'skin', v_item.pack_skin);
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

-- admin_list_legendary_cycles: suma el sobre de cada ciclo.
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
            'pack_image_url', i.pack_image_url,
            'pack_skin', i.pack_skin,
            'extra', public.legendary_extra_json(i.id),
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

-- ============================================================================
-- PERMISOS
-- ============================================================================
revoke execute on function
  public.admin_set_legendary_pack(uuid, text, text),
  public.admin_set_legendary_extra(uuid, uuid, uuid),
  public.buy_shop_item(uuid),
  public.admin_list_legendary_cycles(integer, integer)
  from public, anon, authenticated;
grant execute on function
  public.admin_set_legendary_pack(uuid, text, text),
  public.admin_set_legendary_extra(uuid, uuid, uuid),
  public.admin_list_legendary_cycles(integer, integer)
  to service_role;
grant execute on function public.buy_shop_item(uuid) to authenticated, service_role;

do $verificar$
declare
  f text;
  v_servicio text[] := array[
    'public.admin_set_legendary_pack(uuid, text, text)',
    'public.admin_set_legendary_extra(uuid, uuid, uuid)',
    'public.admin_list_legendary_cycles(integer, integer)'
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
               and p.proname in ('admin_set_legendary_pack', 'admin_set_legendary_extra', 'admin_list_legendary_cycles', 'buy_shop_item')
               and x.grantee = 0 and x.privilege_type = 'EXECUTE') then
    raise exception 'Una de las funciones tiene EXECUTE para PUBLIC. Se deshace todo.';
  end if;
  -- Los ciclos que ya existían quedan sin imagen y con la piel normal (el sobre base de siempre).
  if exists (select 1 from public.shop_items where pack_image_url is not null or pack_skin <> 'normal') then
    raise exception 'Hay artículos con sobre propio antes de empezar. Se deshace todo.';
  end if;
  -- Solo la legendaria puede llevar sobre propio.
  if not exists (select 1 from pg_constraint where conrelid = 'public.shop_items'::regclass and conname = 'shop_items_pack_only_legendary')
     or not exists (select 1 from pg_constraint where conrelid = 'public.shop_items'::regclass and conname = 'shop_items_pack_skin_valid') then
    raise exception 'Faltan las restricciones del sobre de la legendaria. Se deshace todo.';
  end if;
end
$verificar$;

commit;

notify pgrst, 'reload schema';
