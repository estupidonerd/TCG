-- ============================================================================
-- TIENDA, DÍA 2: la legendaria por ciclos.
--
-- No cambia ninguna tabla ni columna (el esquema completo llegó en 20261022000000_shop). Solo
-- agrega funciones y reemplaza tres del día 1 (CREATE OR REPLACE; mismas firmas y permisos):
--   buy_shop_item (rama 'legendary'), get_shop (suma el resumen de la legendaria del ciclo) y
--   admin_economy_check (suma la comprobación 4 y los avisos informativos).
--
-- Ciclos: el ciclo 1 arranca en game_settings.legendary_cycle_start (jueves 7 de enero de 2027, 00:00
-- de Colombia) y cada ciclo dura 28 días exactos, de jueves 00:00 a miércoles 23:59:59 (la ventana
-- guardada es [inicio, inicio + 28 días): termina en el instante en que empieza el ciclo siguiente).
-- Antes de esa fecha se cuenta hacia atrás (ciclo 0, -1...) con la misma división hacia abajo del
-- período «cycle» de los límites de la tienda. El admin nunca escribe fechas: elige el número de
-- ciclo (admin_set_legendary_cycle) y las fechas salen solas.
--
-- Cada ciclo con legendaria es UN artículo 'legendary' (per_user_limit 1, per_user_period 'cycle',
-- starts_at y ends_at calculados). Un ciclo sin carta es válido: no hay artículo, o está desactivado.
-- No hay índice único por ciclo (no se cambian tablas): admin_set_legendary_cycle lo garantiza con un
-- candado por ciclo y buscando el artículo por su fecha de inicio (con 7 días de margen). Una vez que alguien compró, la
-- carta del ciclo ya no se puede cambiar (ni quitar); el precio y la imagen sí.
--
-- Reglas de la compra (buy_shop_item): quien ya compró esa legendaria o ya tiene la carta (por un
-- sobre, por ejemplo) recibe 'ya_la_tienes' y no se le cobra. Mismo orden de bloqueos del día 1:
-- candados por jugador → fila del artículo → saldo (spend_coins) → entrega (grant_cards_to_user).
-- La carta tiene que seguir visible (activa, de una expansión activa y no una variante).
--
--   Para el jugador (EXECUTE a authenticated; usa auth.uid()):
--     get_my_legendary()
--   Para el admin (EXECUTE solo service_role; se llaman desde Server Actions con requireAdmin()):
--     admin_list_legendary_cycles(p_from, p_count), admin_set_legendary_cycle(...)
--   Internas (EXECUTE solo service_role):
--     legendary_cycle_index(día), legendary_cycle_window(índice), legendary_state(jugador)
--
-- Hora: game_now() y game_day() (reloj de pruebas), nunca now().
-- Rollback: supabase/rollback/tienda_rollback.sql (al final, la sección del día 2).
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase (primero en Pruebas).
-- ============================================================================

begin;

-- El índice del ciclo (0 = el primero) al que pertenece un día de juego; negativo antes del inicio.
create or replace function public.legendary_cycle_index(p_day date)
returns integer
language sql
stable
security definer
set search_path = public
as $$
  select floor((p_day - legendary_cycle_start)::numeric / 28)::integer
  from public.game_settings where id = true;
$$;

-- La ventana de un ciclo: [starts_at, ends_at), de jueves 00:00 a jueves 00:00 siguiente (Colombia).
create or replace function public.legendary_cycle_window(p_index integer)
returns table (starts_at timestamptz, ends_at timestamptz)
language sql
stable
security definer
set search_path = public
as $$
  select ((legendary_cycle_start + 28 * p_index)::timestamp at time zone 'America/Bogota'),
         ((legendary_cycle_start + 28 * (p_index + 1))::timestamp at time zone 'America/Bogota')
  from public.game_settings where id = true;
$$;

-- El estado de la legendaria del ciclo actual para un jugador. status: ok, saldo_insuficiente,
-- ya_la_tienes o sin_legendaria. La carta se devuelve con el formato de la colección (con la
-- cantidad que tiene el jugador), aunque no la tenga; nunca nada oculto: si la carta dejó de estar
-- visible, el ciclo se comporta como «sin legendaria».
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
  elsif exists (select 1 from public.user_cards where user_id = p_user_id and card_id = v_item.ref_id and quantity > 0)
        or exists (select 1 from public.shop_purchases where user_id = p_user_id and item_id = v_item.id) then
    v_status := 'ya_la_tienes';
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

-- La legendaria del ciclo actual, para su subpestaña.
create or replace function public.get_my_legendary()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'Necesitas iniciar sesión.';
  end if;
  return public.legendary_state(v_uid);
end;
$$;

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
    -- Una sola por jugador y ciclo, y nunca si ya la tiene (por ejemplo, de un sobre).
    if exists (select 1 from public.user_cards where user_id = v_uid and card_id = v_item.ref_id and quantity > 0)
       or exists (select 1 from public.shop_purchases where user_id = v_uid and item_id = v_item.id) then
      raise exception 'ya_la_tienes';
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

-- Los ciclos desde p_from (número de ciclo, el primero es el 1; nulo = el actual): fechas calculadas,
-- carta, precio, imagen especial, extra (lo llena 2.10), estado y compras. Estado: «sin carta»,
-- «lista» (todavía no empieza), «activa» o «cerrada».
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

-- Crea o actualiza la legendaria de un ciclo (el número de ciclo manda: las fechas salen solas).
-- Con p_card_id nulo deja el ciclo sin legendaria (desactiva su artículo). p_price nulo = el actual (o
-- 2000 si es nuevo); p_banner_url se guarda tal cual (nulo = sin imagen especial). Rechaza cambiar o
-- quitar la carta si ya hay compras, y tocar un ciclo que ya terminó.
create or replace function public.admin_set_legendary_cycle(
  p_cycle_number integer,
  p_card_id uuid,
  p_price integer,
  p_banner_url text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_index integer;
  v_start timestamptz;
  v_end timestamptz;
  v_item public.shop_items;
  v_card_name text;
  v_purchases integer := 0;
  v_banner text := nullif(btrim(p_banner_url), '');
begin
  if p_cycle_number is null or p_cycle_number < -100000 or p_cycle_number > 100000 then
    raise exception 'El número de ciclo no es válido.';
  end if;
  v_index := p_cycle_number - 1;
  select w.starts_at, w.ends_at into v_start, v_end from public.legendary_cycle_window(v_index) w;
  if v_end <= public.game_now() then
    raise exception 'Ese ciclo ya terminó.';
  end if;
  if p_price is not null and p_price not between 1 and 100000000 then
    raise exception 'El precio tiene que ser de 1 moneda o más.';
  end if;

  -- Un solo artículo por ciclo, aunque dos admins guarden a la vez.
  perform pg_advisory_xact_lock(hashtextextended('legendary-cycle:' || v_index::text, 0));

  -- El artículo del ciclo: el que empieza justo en su inicio (o, si alguien le movió las fechas a mano, el
  -- más cercano, a menos de 7 días) para que volver a guardar el ciclo las corrija y no cree un segundo.
  select * into v_item from public.shop_items
  where kind = 'legendary'
    and starts_at >= v_start - interval '7 days' and starts_at < v_start + interval '7 days'
  order by (starts_at = v_start) desc, created_at limit 1
  for update;
  if found then
    select count(*)::integer into v_purchases from public.shop_purchases where item_id = v_item.id;
  end if;

  if p_card_id is not null then
    select c.name into v_card_name
    from public.cards c join public.card_sets s on s.id = c.set_id
    where c.id = p_card_id and c.is_active and s.is_active and c.variant_of is null;
    if not found then
      raise exception 'Esa carta no se puede poner: tiene que existir, estar activa y no ser una variante.';
    end if;
  end if;

  if v_item.id is not null and v_purchases > 0 and p_card_id is distinct from v_item.ref_id then
    raise exception 'Este ciclo ya tiene compras: no se puede cambiar la carta.';
  end if;

  if p_card_id is null then
    if v_item.id is not null then
      update public.shop_items set active = false, banner_url = v_banner where id = v_item.id;
    end if;
  elsif v_item.id is null then
    insert into public.shop_items (kind, title, ref_id, price, active, starts_at, ends_at, per_user_limit,
                                   per_user_period, banner_url, quantity, config)
    values ('legendary', format('Legendaria del ciclo %s', p_cycle_number), p_card_id, coalesce(p_price, 2000), true,
            v_start, v_end, 1, 'cycle', v_banner, 1, '{}'::jsonb);
  else
    update public.shop_items
    set ref_id = p_card_id, price = coalesce(p_price, price), banner_url = v_banner, active = true,
        starts_at = v_start, ends_at = v_end
    where id = v_item.id;
  end if;

  return (public.admin_list_legendary_cycles(p_cycle_number, 1) -> 'cycles' -> 0);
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
  v_perfect integer;
  v_price integer;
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

  -- Comprobación 4 (la legendaria por ciclos). Las ventanas de las legendarias que siguen abiertas o
  -- vienen (activas) tienen que empezar un jueves a las 00:00 de Colombia y durar exactamente 28 días.
  for r in
    select i.id, i.title, i.starts_at, i.ends_at from public.shop_items i
    where i.kind = 'legendary' and i.active and (i.ends_at is null or i.ends_at > public.game_now())
    order by i.starts_at nulls first
  loop
    if r.starts_at is null or r.ends_at is null
       or extract(isodow from (r.starts_at at time zone 'America/Bogota')) <> 4
       or (r.starts_at at time zone 'America/Bogota')::time <> time '00:00'
       or r.ends_at - r.starts_at <> interval '28 days' then
      v_checks := v_checks || jsonb_build_array(jsonb_build_object(
        'code', 'legendaria_ventana', 'level', 'warning', 'item_id', r.id,
        'message', format('La legendaria «%s» tiene una ventana que no empieza un jueves a las 00:00 (hora de Colombia) o no dura exactamente 28 días. Vuelve a guardar su ciclo en la pestaña Legendaria para que las fechas salgan solas.', r.title)));
    end if;
  end loop;

  if jsonb_array_length(v_checks) = 0 then
    v_checks := jsonb_build_array(jsonb_build_object(
      'code', 'ok', 'level', 'ok', 'item_id', null,
      'message', 'Todo bien: ninguna comprobación de equilibrio avisa nada.'));
  end if;

  -- Lo que da un ciclo perfecto (informativo): 28 días del reto diario perfectos y las 4 semanas completas.
  select 28 * (daily_question_count * daily_coins_per_correct + daily_perfect_bonus) + 4 * weekly_streak_bonus_credits
    into v_perfect from public.game_settings where id = true;
  v_checks := v_checks || jsonb_build_array(jsonb_build_object(
    'code', 'ciclo_perfecto', 'level', 'info', 'item_id', null, 'perfect_cycle', v_perfect,
    'message', format('Un ciclo perfecto (28 días del reto diario perfectos y las 4 semanas completas) da %s monedas.', v_perfect)));
  select i.price into v_price from public.shop_items i
  where i.kind = 'legendary' and i.active and i.starts_at <= public.game_now() and i.ends_at > public.game_now()
  order by i.starts_at desc limit 1;
  if v_price is not null and v_perfect > 0 then
    v_checks := v_checks || jsonb_build_array(jsonb_build_object(
      'code', 'legendaria_precio', 'level', 'info', 'item_id', null,
      'ratio', round(v_price::numeric / v_perfect, 2),
      'message', format('La legendaria del ciclo actual cuesta %s: es %s veces un ciclo perfecto (%s).', v_price, trim_scale(round(v_price::numeric / v_perfect, 2)), v_perfect)));
  end if;
  return v_checks;
end;
$$;

-- ============================================================================
-- PERMISOS: nada para PUBLIC ni anon; get_my_legendary a authenticated (y service_role); lo demás
-- solo a service_role.
-- ============================================================================
revoke execute on function
  public.legendary_cycle_index(date), public.legendary_cycle_window(integer), public.legendary_state(uuid),
  public.get_my_legendary(), public.admin_list_legendary_cycles(integer, integer),
  public.admin_set_legendary_cycle(integer, uuid, integer, text),
  public.buy_shop_item(uuid), public.get_shop(), public.admin_economy_check()
  from public, anon, authenticated;
grant execute on function
  public.legendary_cycle_index(date), public.legendary_cycle_window(integer), public.legendary_state(uuid),
  public.admin_list_legendary_cycles(integer, integer),
  public.admin_set_legendary_cycle(integer, uuid, integer, text), public.admin_economy_check()
  to service_role;
grant execute on function public.get_my_legendary(), public.buy_shop_item(uuid), public.get_shop()
  to authenticated, service_role;

do $verificar$
declare
  f text;
  v_abierta text;
begin
  foreach f in array array[
    'public.legendary_cycle_index(date)', 'public.legendary_cycle_window(integer)', 'public.legendary_state(uuid)',
    'public.admin_list_legendary_cycles(integer, integer)', 'public.admin_set_legendary_cycle(integer, uuid, integer, text)',
    'public.admin_economy_check()'
  ] loop
    if has_function_privilege('anon', f, 'execute') or has_function_privilege('authenticated', f, 'execute')
       or not has_function_privilege('service_role', f, 'execute') then
      raise exception 'La función % no quedó solo para service_role. Se deshace todo.', f;
    end if;
  end loop;
  foreach f in array array['public.get_my_legendary()', 'public.buy_shop_item(uuid)', 'public.get_shop()'] loop
    if has_function_privilege('anon', f, 'execute') or not has_function_privilege('authenticated', f, 'execute')
       or not has_function_privilege('service_role', f, 'execute') then
      raise exception 'La función del jugador % no quedó para authenticated y service_role. Se deshace todo.', f;
    end if;
  end loop;
  select string_agg(p.oid::regprocedure::text, ', ') into v_abierta
  from pg_proc p
  where p.pronamespace = 'public'::regnamespace
    and p.proname in ('legendary_cycle_index', 'legendary_cycle_window', 'legendary_state', 'get_my_legendary',
                      'admin_list_legendary_cycles', 'admin_set_legendary_cycle', 'buy_shop_item', 'get_shop', 'admin_economy_check')
    and (not p.prosecdef
         or exists (select 1 from aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
                    where a.grantee = 0 and a.privilege_type = 'EXECUTE'));
  if v_abierta is not null then
    raise exception 'Funciones con EXECUTE para PUBLIC o sin SECURITY DEFINER: %. Se deshace todo.', v_abierta;
  end if;

  -- Los ciclos: de jueves a jueves, 28 días, también hacia atrás del inicio.
  if public.legendary_cycle_index(date '2027-01-07') <> 0 or public.legendary_cycle_index(date '2027-02-03') <> 0
     or public.legendary_cycle_index(date '2027-02-04') <> 1 or public.legendary_cycle_index(date '2027-01-06') <> -1
     or public.legendary_cycle_index(date '2026-12-09') <> -2 then
    raise exception 'El índice de los ciclos no quedó como debe. Se deshace todo.';
  end if;
  if exists (
    select 1 from generate_series(-60, 60) n, lateral public.legendary_cycle_window(n) w
    where extract(isodow from (w.starts_at at time zone 'America/Bogota')) <> 4
       or (w.starts_at at time zone 'America/Bogota')::time <> time '00:00'
       or w.ends_at - w.starts_at <> interval '28 days'
  ) then
    raise exception 'Las ventanas de los ciclos no son siempre de jueves 00:00 a 28 días. Se deshace todo.';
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
