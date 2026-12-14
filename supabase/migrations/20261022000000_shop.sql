-- ============================================================================
-- TIENDA DEL JUEGO (subpestaña «Tienda» de Arcade) — DÍA 1
--
-- El jugador gasta monedas en artículos: sobres, cartas misteriosas, escudos de racha y forjas
-- extra. Esta migración va COMPLETA desde el día 1 (esquema, columnas y tipos de la legendaria por
-- ciclos incluidos) para que el día 2 no tenga que cambiar el esquema. Hoy se construyen la compra
-- y el admin de los cuatro tipos que entran; la legendaria (get_my_legendary, los ciclos, la ficha
-- «Legendaria del ciclo», la comprobación 4 de equilibrio) llega el día 2. Todo es nuevo y se suma:
-- dos tablas, una columna en game_settings y las funciones de abajo. No renombra, elimina ni
-- cambia el tipo de nada existente, y NO toca redeem_code, open_pack_for_user, grant_cards_to_user,
-- create_trade, accept_trade ni las funciones del reto diario, de la semana o de la forja.
--
-- Depende de 2.3 (spend_coins con el motivo shop_purchase, grant_item, el inventario y los máximos
-- de item_catalog), de 2.5 (la subpestaña Tienda: clave «shop» de challenges_tabs_enabled), de 2.7
-- (el objeto shield), de la forja (el objeto forge_token y forge_consolation_values), de
-- open_pack_for_user (1.2), de grant_cards_to_user (1.11) y de is_banned.
--
--   Tablas (RLS activado en las dos; los jugadores no las leen directo):
--     shop_items       los artículos a la venta (todo se lee por get_shop, que no devuelve la
--                      configuración secreta de la carta misteriosa).
--     shop_purchases   cada compra (precio pagado y día de juego). item_id ON DELETE RESTRICT: el
--                      historial no se pierde (un artículo con compras se desactiva, no se borra);
--                      user_id ON DELETE CASCADE (datos propios del jugador, como coin_ledger).
--   game_settings.legendary_cycle_start (2027-01-07): cuándo empieza el primer ciclo de 28 días. La
--   duración del ciclo NO es un ajuste: está fija en las funciones.
--
--   Para el jugador (EXECUTE a authenticated; usan auth.uid()):
--     get_shop(), buy_shop_item(p_item_id)
--   Para el admin (EXECUTE solo service_role; se llaman desde Server Actions con requireAdmin()):
--     admin_upsert_shop_item(...), admin_delete_shop_item(p_id), admin_shop_overview(),
--     admin_economy_check()
--   Internas (EXECUTE solo service_role):
--     shop_period_range(período, día), shop_item_status(artículo, jugador, día, saldo),
--     draw_shop_random_card(jugador, configuración)
--
-- Reglas (lo que se acordó):
--   * La compra va en UNA transacción: verifica quién llama con auth.uid(), que no esté baneado, bloquea
--     el artículo y el saldo, revisa ventana de fechas, stock general y límite por jugador del período,
--     cobra con spend_coins (motivo shop_purchase) y solo entonces entrega. Si cualquier paso falla se
--     revierte todo, incluido el cobro. open_pack_for_user y grant_cards_to_user no validan nada y solo las
--     ejecuta service_role: por eso la validación vive aquí.
--   * Períodos del límite por jugador (según game_day): day, week (jueves a miércoles, game_week_start),
--     cycle (ciclos de 28 días desde legendary_cycle_start; hacia atrás de esa fecha se calcula de forma
--     consistente con la división hacia abajo) y forever. «season» lo acepta el esquema, pero admin y
--     compra lo rechazan con «Disponible cuando existan las temporadas» (las temporadas llegan en 2.11).
--   * Un escudo o una forja extra que no cabe COMPLETA en el máximo del objeto no se cobra: sale
--     inventario_lleno. Cantidad por compra = shop_items.quantity.
--   * La carta misteriosa (draw_shop_random_card) es una fuente aparte: usa los pesos de su propia
--     configuración, nunca los de pack_types; jamás da legendarias, variantes, cartas ocultas ni de
--     expansiones ocultas. Si en la rareza sorteada no hay carta elegible, se sortea entre las demás
--     rarezas con peso; si no queda ninguna, error claro.
--   * Un sobre de la tienda se comporta como uno de código: se sortea con el tipo de sobre tal cual. Si ese
--     tipo puede dar legendarias (peso de legendaria mayor que 0 o primera carta garantizada legendaria), se
--     vende igual: lo decide el admin. Para que lo sepa, admin_economy_check lo avisa (solo avisa).
--   * Orden de bloqueos, fijo, para que no haya interbloqueos: candados por jugador (forge y shield,
--     los mismos que usan la forja y el escudo automático) → fila del artículo → saldo → inventario y
--     cartas. Varias funciones existentes (la forja fallida, el escudo automático, la entrega semanal)
--     bloquean el inventario ANTES que el saldo; los candados por jugador del principio de la compra
--     hacen que nunca se crucen con ellas.
--
-- Hora: usa game_now() y game_day() (reloj de pruebas), nunca now().
--
-- Rollback: supabase/rollback/tienda_rollback.sql
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase (primero en Pruebas).
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- game_settings
-- ----------------------------------------------------------------------------
alter table public.game_settings
  add column legendary_cycle_start date not null default date '2027-01-07';

comment on column public.game_settings.legendary_cycle_start is
  'Primer día del primer ciclo de 28 días de la legendaria (y del período «cycle» de los límites de la tienda). La duración del ciclo está fija en las funciones.';

-- ----------------------------------------------------------------------------
-- Tablas
-- ----------------------------------------------------------------------------
create table public.shop_items (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('pack', 'shield', 'random_card', 'forge_token', 'legendary', 'skin', 'back')),
  title text not null check (char_length(btrim(title)) between 1 and 80),
  description text check (description is null or char_length(description) <= 300),
  image_url text,
  -- Solo se usa en 'legendary': la imagen especial del ciclo.
  banner_url text,
  -- El tipo de sobre ('pack'), la carta ('legendary'), el cosmético ('skin', 'back'). Sin llave: es
  -- polimórfico; las funciones comprueban que exista según el tipo.
  ref_id uuid,
  -- Cuántas unidades entrega un escudo o una forja extra por compra.
  quantity integer not null default 1 check (quantity between 1 and 1000),
  -- Solo 'random_card': {"weights": {"comun": 94, "rara": 5, "epica": 1}, "set_ids": []} (set_ids vacío =
  -- todas las expansiones). Secreta: los jugadores nunca la ven.
  config jsonb not null default '{}'::jsonb check (jsonb_typeof(config) = 'object'),
  price integer not null check (price between 1 and 100000000),
  active boolean not null default false,
  starts_at timestamptz,
  ends_at timestamptz,
  global_stock integer check (global_stock is null or global_stock >= 0),
  global_sold integer not null default 0 check (global_sold >= 0),
  per_user_limit integer check (per_user_limit is null or per_user_limit >= 1),
  per_user_period text check (per_user_period is null or per_user_period in ('day', 'week', 'cycle', 'season', 'forever')),
  sort_order integer not null default 0,
  created_at timestamptz not null default public.game_now(),
  constraint shop_items_limit_needs_period check (per_user_limit is null or per_user_period is not null),
  constraint shop_items_window_order check (starts_at is null or ends_at is null or ends_at > starts_at),
  constraint shop_items_stock_not_exceeded check (global_stock is null or global_sold <= global_stock),
  constraint shop_items_ref_by_kind check ((kind in ('pack', 'legendary', 'skin', 'back')) = (ref_id is not null)),
  constraint shop_items_banner_only_legendary check (banner_url is null or kind = 'legendary'),
  constraint shop_items_random_card_weights check (kind <> 'random_card' or coalesce(jsonb_typeof(config -> 'weights') = 'object', false))
);

comment on table public.shop_items is 'Artículos de la tienda. Los jugadores no la leen directo: get_shop.';

create index idx_shop_items_sort on public.shop_items (sort_order, created_at);

create table public.shop_purchases (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  item_id uuid not null references public.shop_items (id) on delete restrict,
  price_paid integer not null check (price_paid >= 1),
  game_day date not null,
  created_at timestamptz not null default public.game_now()
);

comment on table public.shop_purchases is 'Cada compra de la tienda. Los jugadores no la leen directo.';

create index idx_shop_purchases_user_item_day on public.shop_purchases (user_id, item_id, game_day);
create index idx_shop_purchases_item on public.shop_purchases (item_id);
create index idx_shop_purchases_day on public.shop_purchases (game_day);

-- ----------------------------------------------------------------------------
-- RLS + GRANTS. Nada de acceso directo para jugadores ni anon.
-- ----------------------------------------------------------------------------
alter table public.shop_items enable row level security;
alter table public.shop_purchases enable row level security;

revoke all on table public.shop_items, public.shop_purchases from public, anon, authenticated;
grant all on table public.shop_items, public.shop_purchases to service_role;

-- ============================================================================
-- FUNCIONES INTERNAS (solo service_role)
-- ============================================================================

-- El rango de días (game_day) de un período: lo que cuenta para el límite por jugador.
create or replace function public.shop_period_range(p_period text, p_day date)
returns daterange
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_start date;
  v_n integer;
begin
  case p_period
    when 'day' then
      return daterange(p_day, p_day, '[]');
    when 'week' then
      return daterange(public.game_week_start(p_day), public.game_week_start(p_day) + 6, '[]');
    when 'cycle' then
      select legendary_cycle_start into v_start from public.game_settings where id = true;
      -- Ciclos de 28 días desde legendary_cycle_start; antes de esa fecha se cuentan hacia atrás
      -- (división hacia abajo): el día anterior al inicio cae en el ciclo -1, no en el 0.
      v_n := floor((p_day - v_start)::numeric / 28)::integer;
      return daterange(v_start + 28 * v_n, v_start + 28 * v_n + 27, '[]');
    when 'forever' then
      return daterange(null, null, '[]');
    when 'season' then
      raise exception 'Disponible cuando existan las temporadas';
    else
      raise exception 'El período del límite no es válido.';
  end case;
end;
$$;

-- El estado de un artículo para un jugador: {status, stock_left, user_left}. status: ok, agotado,
-- limite_alcanzado, ya_lo_tienes, inventario_lleno o saldo_insuficiente (en ese orden de prioridad).
create or replace function public.shop_item_status(
  p_item public.shop_items,
  p_user_id uuid,
  p_day date,
  p_balance integer
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_stock_left integer;
  v_user_left integer;
  v_used integer;
  v_inv integer;
  v_max integer;
  v_status text := 'ok';
begin
  v_stock_left := case when p_item.global_stock is null then null
                       else greatest(0, p_item.global_stock - p_item.global_sold) end;

  if p_item.per_user_limit is not null and p_item.per_user_period is distinct from 'season' then
    select count(*)::integer into v_used
    from public.shop_purchases sp
    where sp.user_id = p_user_id and sp.item_id = p_item.id
      and public.shop_period_range(p_item.per_user_period, p_day) @> sp.game_day;
    v_user_left := greatest(0, p_item.per_user_limit - v_used);
  end if;

  if p_item.kind in ('shield', 'forge_token') then
    select coalesce((select quantity from public.user_items
                     where user_id = p_user_id and item_key = p_item.kind), 0),
           (select max_quantity from public.item_catalog where item_key = p_item.kind)
      into v_inv, v_max;
  end if;

  if v_stock_left = 0 then
    v_status := 'agotado';
  elsif v_user_left = 0 then
    v_status := 'limite_alcanzado';
  elsif p_item.kind in ('shield', 'forge_token') and v_max is not null and v_inv + p_item.quantity > v_max then
    v_status := 'inventario_lleno';
  elsif p_balance < p_item.price then
    v_status := 'saldo_insuficiente';
  end if;

  return jsonb_build_object('status', v_status, 'stock_left', v_stock_left, 'user_left', v_user_left);
end;
$$;

-- La carta misteriosa: elige la rareza según config.weights (la legendaria nunca, aunque alguien la
-- ponga) y luego una carta al azar entre las visibles de esa rareza, limitada a config.set_ids si no
-- está vacío (nunca variantes, ocultas, de expansiones ocultas ni legendarias). Devuelve el id de la
-- carta. No usa pack_types ni sus pesos.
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

  -- Solo las rarezas con peso y con al menos una carta elegible (la legendaria no está en la lista).
  foreach v_rarity in array array['comun', 'rara', 'epica'] loop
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

-- ============================================================================
-- PARA EL JUGADOR (usan auth.uid(); nunca reciben el usuario como dato)
-- ============================================================================

-- Los artículos que se pueden ver ahora: activos y dentro de su ventana (sin la legendaria, que llega
-- el día 2, ni los cosméticos, que llegan con 2.10). NUNCA devuelve la configuración de la carta
-- misteriosa (sus pesos son secretos).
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

-- Compra un artículo. Una sola transacción: si cualquier paso falla, se revierte TODO, incluido el
-- cobro. Devuelve la entrega en el formato de las animaciones (sobre o carta) o el inventario nuevo, y
-- el saldo nuevo. Los errores de estado salen como código: agotado, limite_alcanzado, inventario_lleno,
-- saldo_insuficiente.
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
  if v_item.kind = 'legendary' then
    raise exception 'La legendaria del ciclo todavía no se puede comprar.';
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

-- ============================================================================
-- PARA EL ADMIN (solo service_role; se llaman desde Server Actions con requireAdmin())
-- ============================================================================

-- Crea (p_id nulo) o edita un artículo. No admite 'legendary' (llega el día 2) ni 'skin' y 'back' (llegan
-- con los cosméticos). Valida la configuración de la carta misteriosa y que lo que se vende exista.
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
      if v_key = 'legendaria' then
        raise exception 'La carta misteriosa nunca da legendarias: quita ese peso.';
      end if;
      if v_key not in ('comun', 'rara', 'epica') then
        raise exception 'La rareza «%» no existe (usa comun, rara o epica).', v_key;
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

-- Borra un artículo; si ya tiene compras, lo DESACTIVA en lugar de borrarlo (el historial no se pierde).
create or replace function public.admin_delete_shop_item(p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  perform 1 from public.shop_items where id = p_id for update;
  if not found then
    raise exception 'Ese artículo no existe.';
  end if;
  if exists (select 1 from public.shop_purchases where item_id = p_id) then
    update public.shop_items set active = false where id = p_id;
    return jsonb_build_object('action', 'deactivated');
  end if;
  delete from public.shop_items where id = p_id;
  return jsonb_build_object('action', 'deleted');
end;
$$;

-- Todos los artículos (con su configuración y sus ventas), las compras y las monedas gastadas por tipo
-- y los últimos 7 días de juego.
create or replace function public.admin_shop_overview()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_day date := public.game_day();
begin
  return jsonb_build_object(
    'items', coalesce((
      select jsonb_agg(
               to_jsonb(i) || jsonb_build_object(
                 'pack_name', pt.name,
                 'purchases', coalesce(s.n, 0),
                 'purchases_7d', coalesce(s.n7, 0),
                 'coins', coalesce(s.coins, 0))
               order by i.sort_order, i.created_at)
      from public.shop_items i
      left join public.pack_types pt on i.kind = 'pack' and pt.id = i.ref_id
      left join (
        select item_id, count(*) as n,
               count(*) filter (where game_day > v_day - 7) as n7,
               sum(price_paid) as coins
        from public.shop_purchases group by item_id
      ) s on s.item_id = i.id
    ), '[]'::jsonb),
    'by_kind', coalesce((
      select jsonb_agg(jsonb_build_object(
               'kind', k.kind, 'purchases', k.n, 'purchases_7d', k.n7, 'coins', k.coins, 'coins_7d', k.coins7)
             order by k.kind)
      from (
        select i.kind, count(*) as n, count(*) filter (where sp.game_day > v_day - 7) as n7,
               sum(sp.price_paid) as coins,
               coalesce(sum(sp.price_paid) filter (where sp.game_day > v_day - 7), 0) as coins7
        from public.shop_purchases sp join public.shop_items i on i.id = sp.item_id
        group by i.kind
      ) k), '[]'::jsonb),
    'days', (
      select jsonb_agg(jsonb_build_object(
               'day', d.day,
               'purchases', (select count(*) from public.shop_purchases where game_day = d.day),
               'coins', coalesce((select sum(price_paid) from public.shop_purchases where game_day = d.day), 0))
             order by d.day desc)
      from (select v_day - n as day from generate_series(0, 6) n) d)
  );
end;
$$;

-- Las comprobaciones de equilibrio de la economía: advertencias (level 'warning') o todo bien ('ok').
--   1. carta misteriosa activa con precio menor o igual que el consuelo de una común en la forja;
--   2. forja extra activa con precio por unidad menor o igual que forge_max_cards × el mayor consuelo de
--      las rarezas que se pueden forjar;
--   3. más de una forja extra activa sin límite por día;
--   y una más, solo informativa: sobre activo cuyo tipo de sobre puede dar legendarias (se vende igual).
-- La comprobación 4 (ciclo perfecto y fechas de la legendaria) la agrega el día 2.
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

  if jsonb_array_length(v_checks) = 0 then
    v_checks := jsonb_build_array(jsonb_build_object(
      'code', 'ok', 'level', 'ok', 'item_id', null,
      'message', 'Todo bien: ninguna comprobación de equilibrio avisa nada.'));
  end if;
  return v_checks;
end;
$$;

-- ============================================================================
-- PERMISOS DE LAS FUNCIONES: nada para PUBLIC ni anon; las del jugador a authenticated (y
-- service_role); todas las demás solo a service_role.
-- ============================================================================
revoke execute on function
  public.shop_period_range(text, date), public.shop_item_status(public.shop_items, uuid, date, integer),
  public.draw_shop_random_card(uuid, jsonb), public.get_shop(), public.buy_shop_item(uuid),
  public.admin_upsert_shop_item(uuid, text, text, text, text, uuid, integer, jsonb, integer, boolean, timestamptz, timestamptz, integer, integer, text, integer),
  public.admin_delete_shop_item(uuid), public.admin_shop_overview(), public.admin_economy_check()
  from public, anon, authenticated;
grant execute on function
  public.shop_period_range(text, date), public.shop_item_status(public.shop_items, uuid, date, integer),
  public.draw_shop_random_card(uuid, jsonb),
  public.admin_upsert_shop_item(uuid, text, text, text, text, uuid, integer, jsonb, integer, boolean, timestamptz, timestamptz, integer, integer, text, integer),
  public.admin_delete_shop_item(uuid), public.admin_shop_overview(), public.admin_economy_check()
  to service_role;
grant execute on function public.get_shop(), public.buy_shop_item(uuid) to authenticated, service_role;

-- ----------------------------------------------------------------------------
-- Verificación: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  t text;
  f text;
  v_abierta text;
  v_internas text[] := array[
    'public.shop_period_range(text, date)', 'public.shop_item_status(public.shop_items, uuid, date, integer)',
    'public.draw_shop_random_card(uuid, jsonb)',
    'public.admin_upsert_shop_item(uuid, text, text, text, text, uuid, integer, jsonb, integer, boolean, timestamptz, timestamptz, integer, integer, text, integer)',
    'public.admin_delete_shop_item(uuid)', 'public.admin_shop_overview()', 'public.admin_economy_check()'
  ];
  v_jugador text[] := array['public.get_shop()', 'public.buy_shop_item(uuid)'];
begin
  foreach t in array array['shop_items', 'shop_purchases'] loop
    if not (select relrowsecurity from pg_class where oid = ('public.' || t)::regclass) then
      raise exception 'La tabla % no tiene RLS activado. Se deshace todo.', t;
    end if;
    if has_table_privilege('anon', 'public.' || t, 'select, insert, update, delete')
       or has_table_privilege('authenticated', 'public.' || t, 'select, insert, update, delete')
       or not has_table_privilege('service_role', 'public.' || t, 'select, insert, update, delete') then
      raise exception 'Los permisos de la tabla % no quedaron como deben. Se deshace todo.', t;
    end if;
  end loop;

  foreach f in array v_internas loop
    if has_function_privilege('anon', f, 'execute') or has_function_privilege('authenticated', f, 'execute')
       or not has_function_privilege('service_role', f, 'execute') then
      raise exception 'La función % no quedó solo para service_role. Se deshace todo.', f;
    end if;
  end loop;
  foreach f in array v_jugador loop
    if has_function_privilege('anon', f, 'execute') or not has_function_privilege('authenticated', f, 'execute')
       or not has_function_privilege('service_role', f, 'execute') then
      raise exception 'La función del jugador % no quedó para authenticated y service_role. Se deshace todo.', f;
    end if;
  end loop;

  select string_agg(p.oid::regprocedure::text, ', ') into v_abierta
  from pg_proc p
  where p.pronamespace = 'public'::regnamespace
    and p.proname in ('shop_period_range', 'shop_item_status', 'draw_shop_random_card', 'get_shop', 'buy_shop_item',
                      'admin_upsert_shop_item', 'admin_delete_shop_item', 'admin_shop_overview', 'admin_economy_check')
    and (not p.prosecdef
         or exists (select 1 from aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
                    where a.grantee = 0 and a.privilege_type = 'EXECUTE'));
  if v_abierta is not null then
    raise exception 'Funciones con EXECUTE para PUBLIC o sin SECURITY DEFINER: %. Se deshace todo.', v_abierta;
  end if;

  if (select legendary_cycle_start::text from public.game_settings where id = true) <> '2027-01-07' then
    raise exception 'legendary_cycle_start no quedó en 2027-01-07. Se deshace todo.';
  end if;

  -- Los ciclos de 28 días, hacia delante y hacia atrás del inicio (el día anterior es el ciclo -1).
  if public.shop_period_range('cycle', date '2027-01-07') <> daterange(date '2027-01-07', date '2027-02-03', '[]')
     or public.shop_period_range('cycle', date '2027-02-03') <> daterange(date '2027-01-07', date '2027-02-03', '[]')
     or public.shop_period_range('cycle', date '2027-02-04') <> daterange(date '2027-02-04', date '2027-03-03', '[]')
     or public.shop_period_range('cycle', date '2027-01-06') <> daterange(date '2026-12-10', date '2027-01-06', '[]')
     or public.shop_period_range('cycle', date '2026-12-09') <> daterange(date '2026-11-12', date '2026-12-09', '[]') then
    raise exception 'El cálculo de los ciclos no quedó como debe. Se deshace todo.';
  end if;
  begin
    perform public.shop_period_range('season', date '2027-01-07');
    raise exception 'El período season no se rechazó. Se deshace todo.';
  exception when others then
    if sqlerrm <> 'Disponible cuando existan las temporadas' then
      raise;
    end if;
  end;

  foreach f in array array[
    'insert into public.shop_items (kind, title, price) values (''mitica'', ''x'', 1)',
    'insert into public.shop_items (kind, title, price) values (''shield'', '''', 1)',
    'insert into public.shop_items (kind, title, price) values (''shield'', ''x'', 0)',
    'insert into public.shop_items (kind, title, price, quantity) values (''shield'', ''x'', 1, 0)',
    'insert into public.shop_items (kind, title, price, per_user_limit) values (''shield'', ''x'', 1, 1)',
    'insert into public.shop_items (kind, title, price, global_stock, global_sold) values (''shield'', ''x'', 1, 1, 2)',
    'insert into public.shop_items (kind, title, price, starts_at, ends_at) values (''shield'', ''x'', 1, now(), now() - interval ''1 day'')',
    'insert into public.shop_items (kind, title, price) values (''pack'', ''x'', 1)',
    'insert into public.shop_items (kind, title, price, ref_id) values (''shield'', ''x'', 1, gen_random_uuid())',
    'insert into public.shop_items (kind, title, price) values (''random_card'', ''x'', 1)',
    'insert into public.shop_items (kind, title, price, banner_url) values (''shield'', ''x'', 1, ''http://x'')'
  ] loop
    begin
      execute f;
      raise exception 'Se aceptó un artículo inválido (%). Se deshace todo.', f;
    exception when check_violation then
      null;
    end;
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
