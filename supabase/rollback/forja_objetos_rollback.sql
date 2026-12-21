-- ============================================================================
-- ROLLBACK de 20261110000000_forge_items (objetos de forja). Devuelve el esquema EXACTO anterior (huella TOTAL 2007
-- 5cf413e4…): las funciones con su definición previa, las tablas, columnas, restricciones y permisos.
--
-- OJO, BORRA DATOS de los objetos de forja: los objetos del catálogo y del inventario, sus movimientos, los artículos
-- de la tienda 'forge_item' con sus compras, y las forjas con resultado 'common' o 'legendary' (el CHECK anterior no las
-- admite). Las monedas pagadas no se devuelven. El artículo forge_token que se desactivó queda desactivado.
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase.
-- ============================================================================

begin;

-- Datos que el esquema anterior no admite.
delete from public.shop_purchases where item_id in (select id from public.shop_items where kind = 'forge_item');
delete from public.shop_items where kind = 'forge_item';
delete from public.forge_runs where outcome in ('common', 'legendary');

drop function public.forge_cards(jsonb, uuid);
drop function public.get_forge_preview(jsonb, uuid);
drop function public.admin_forge_simulate(jsonb, integer, uuid);
drop function public.get_my_forge_items();
drop function public.admin_save_forge_item(uuid, text, text, text, text, numeric, numeric, integer, boolean);
drop function public.admin_list_forge_items();
drop function public.forge_mix(jsonb, uuid);
drop function public.forge_reward_sets(jsonb, text);
drop function public.forge_pool_cards(text, uuid);

alter table public.forge_runs drop column item_id, drop column item_label;
alter table public.forge_runs drop constraint forge_runs_outcome_check;
alter table public.forge_runs add constraint forge_runs_outcome_check
  check (outcome in ('variant', 'rare', 'epic', 'fail'));

delete from public.user_items where item_key in (select item_key from public.forge_items);
delete from public.item_ledger where item_key in (select item_key from public.forge_items);
create temporary table _claves_forja on commit drop as select item_key from public.forge_items;
drop table public.forge_items;
delete from public.item_catalog where item_key in (select item_key from _claves_forja);
alter table public.item_catalog drop column is_active;

alter table public.shop_items drop constraint shop_items_kind_check;
alter table public.shop_items add constraint shop_items_kind_check
  check (kind in ('pack', 'shield', 'random_card', 'forge_token', 'legendary', 'skin', 'back'));
alter table public.shop_items drop constraint shop_items_ref_by_kind;
alter table public.shop_items add constraint shop_items_ref_by_kind
  check ((kind in ('pack', 'legendary', 'skin', 'back')) = (ref_id is not null));

alter table public.game_settings drop column forge_fail_floor;
alter table public.game_settings alter column forge_odds set default '{
    "weights": {"fail": 50, "variant": 30, "rare": 15, "epic": 5},
    "per_copy": {
      "rare_card": {"rare": 3, "epic": 1},
      "epic_card": {"rare": 5, "epic": 2},
      "variant_no_other": {"rare": 6, "epic": 2}
    },
    "per_extra_card": {"rare": 1, "epic": 0.5},
    "caps": {"rare": 40, "epic": 15},
    "levels": {"rare": {"medias": 20, "altas": 30}, "epic": {"medias": 7, "altas": 11}}
  }'::jsonb;
update public.game_settings set forge_odds = jsonb_set(forge_odds, '{weights,fail}', '50') where id = true;

CREATE OR REPLACE FUNCTION public.forge_cards(p_inputs jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_today date := public.game_day();
  v_inputs jsonb;
  v_used_extra boolean;
  v_w jsonb;
  v_f numeric;
  v_v numeric;
  v_r numeric;
  v_e numeric;
  v_roll numeric;
  v_outcome text;
  v_result uuid;
  v_run uuid := gen_random_uuid();
  v_coins integer := 0;
  v_granted jsonb;
  v_card jsonb;
  v_item record;
  v_cand_total numeric;
  v_pick numeric;
begin
  if v_uid is null then
    raise exception 'Necesitas iniciar sesión.';
  end if;

  -- Una forja a la vez por jugador: lo que sigue ve siempre el estado ya confirmado de la anterior.
  perform pg_advisory_xact_lock(hashtextextended('forge:' || v_uid::text, 0));

  v_inputs := public.forge_validate_inputs(v_uid, p_inputs, true, true);

  if exists (select 1 from public.forge_runs
             where user_id = v_uid and game_day = v_today and used_extra = false) then
    if coalesce((select quantity from public.user_items
                 where user_id = v_uid and item_key = 'forge_token'), 0) < 1 then
      raise exception 'sin_forja_disponible';
    end if;
    perform public.consume_item(v_uid, 'forge_token', 1, 'forge');
    v_used_extra := true;
  else
    v_used_extra := false;
  end if;

  v_w := public.forge_compute_weights(v_inputs);
  v_f := (v_w #>> '{weights,fail}')::numeric;
  v_v := (v_w #>> '{weights,variant}')::numeric;
  v_r := (v_w #>> '{weights,rare}')::numeric;
  v_e := (v_w #>> '{weights,epic}')::numeric;

  if v_v + v_r + v_e = 0 then
    v_outcome := 'fail';
  else
    v_roll := random() * (v_f + v_v + v_r + v_e);
    v_outcome := case when v_roll < v_f then 'fail'
                      when v_roll < v_f + v_v then 'variant'
                      when v_roll < v_f + v_v + v_r then 'rare'
                      else 'epic' end;
  end if;

  if v_outcome = 'variant' then
    select coalesce(sum((c ->> 'weight')::numeric), 0) into v_cand_total from jsonb_array_elements(v_w -> 'candidates') c;
    v_pick := random() * v_cand_total;
    select x.card_id into v_result
    from (
      select (c ->> 'card_id')::uuid as card_id,
             sum((c ->> 'weight')::numeric) over (order by (c ->> 'card_id')) as cum
      from jsonb_array_elements(v_w -> 'candidates') c
    ) x
    where x.cum > v_pick
    order by x.cum
    limit 1;
  elsif v_outcome in ('rare', 'epic') then
    select c.id into v_result
    from public.cards c join public.card_sets s on s.id = c.set_id
    where c.is_active and s.is_active and not public.is_card_secret(c.id)
      and c.rarity = (case v_outcome when 'rare' then 'rara' else 'epica' end)::public.card_rarity
    order by random()
    limit 1;
  end if;

  if v_outcome <> 'fail' and v_result is null then
    v_outcome := 'fail';
  end if;

  -- Se consumen TODAS las cartas puestas (decrease_user_card recorta public_quantity).
  for v_item in
    select (e ->> 'card_id')::uuid as card_id, (e ->> 'quantity')::integer as qty
    from jsonb_array_elements(v_inputs) e order by 1
  loop
    perform public.decrease_user_card(v_uid, v_item.card_id, v_item.qty);
  end loop;

  if v_outcome = 'fail' then
    select coalesce(sum(cv.coins * (e ->> 'quantity')::integer), 0)::integer into v_coins
    from jsonb_array_elements(v_inputs) e
    join public.forge_consolation_values cv on cv.rarity = e ->> 'rarity';
  end if;

  insert into public.forge_runs (id, user_id, game_day, input_cards, outcome, result_card_id, coins_returned, used_extra)
  values (v_run, v_uid, v_today,
          (select jsonb_agg(jsonb_build_object('card_id', e ->> 'card_id', 'quantity', (e ->> 'quantity')::integer,
                                               'rarity', e ->> 'rarity', 'name', e ->> 'name'))
           from jsonb_array_elements(v_inputs) e),
          v_outcome, v_result, v_coins, v_used_extra);

  if v_outcome <> 'fail' then
    v_granted := public.grant_cards_to_user(
      v_uid, jsonb_build_array(jsonb_build_object('card_id', v_result, 'quantity', 1)));
    v_card := v_granted -> 0;
  elsif v_coins > 0 then
    perform public.grant_coins(v_uid, v_coins, 'forge_consolation', 'forge', v_run::text, 'forge:' || v_run::text);
  end if;

  return jsonb_build_object(
    'run_id', v_run,
    'outcome', v_outcome,
    'card', v_card,
    'coins_returned', v_coins,
    'used_extra', v_used_extra,
    'extra_forges_left', coalesce((select quantity from public.user_items
                                   where user_id = v_uid and item_key = 'forge_token'), 0)
  );
end;
$function$
;

CREATE OR REPLACE FUNCTION public.get_forge_preview(p_inputs jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_inputs jsonb;
  v_w jsonb;
  v_odds jsonb;
  v_min integer;
  v_max integer;
  v_total integer;
  v_rare numeric;
  v_epic numeric;
begin
  if v_uid is null then
    raise exception 'Necesitas iniciar sesión.';
  end if;
  select forge_odds, forge_min_cards, forge_max_cards into v_odds, v_min, v_max
  from public.game_settings where id = true;

  v_inputs := public.forge_validate_inputs(v_uid, coalesce(p_inputs, '[]'::jsonb), false, false);
  v_w := public.forge_compute_weights(v_inputs);
  v_rare := (v_w #>> '{weights,rare}')::numeric;
  v_epic := (v_w #>> '{weights,epic}')::numeric;
  select coalesce(sum((e ->> 'quantity')::integer), 0) into v_total from jsonb_array_elements(v_inputs) e;

  return jsonb_build_object(
    'has_variant', (v_w ->> 'has_variant')::boolean,
    'rare_level', case when v_rare >= (v_odds #>> '{levels,rare,altas}')::numeric then 'altas'
                       when v_rare >= (v_odds #>> '{levels,rare,medias}')::numeric then 'medias'
                       else 'bajas' end,
    'epic_level', case when v_epic >= (v_odds #>> '{levels,epic,altas}')::numeric then 'altas'
                       when v_epic >= (v_odds #>> '{levels,epic,medias}')::numeric then 'medias'
                       else 'bajas' end,
    'free_available', not exists (select 1 from public.forge_runs r
                                  where r.user_id = v_uid and r.game_day = public.game_day() and r.used_extra = false),
    'tokens', coalesce((select quantity from public.user_items where user_id = v_uid and item_key = 'forge_token'), 0),
    'total', v_total,
    'min', v_min,
    'max', v_max,
    'can_forge', v_total between v_min and v_max
  );
end;
$function$
;

CREATE OR REPLACE FUNCTION public.admin_forge_simulate(p_inputs jsonb, p_runs integer DEFAULT 1000)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_runs integer := least(greatest(coalesce(p_runs, 1000), 1), 20000);
  v_rows jsonb;
  v_w jsonb;
  v_f numeric;
  v_v numeric;
  v_r numeric;
  v_e numeric;
  v_total numeric;
  v_counts jsonb;
begin
  if p_inputs is null or jsonb_typeof(p_inputs) <> 'array' or jsonb_array_length(p_inputs) = 0 then
    raise exception 'Elige al menos una carta.';
  end if;
  if exists (select 1 from jsonb_array_elements(p_inputs) e
             where not exists (select 1 from public.cards c where c.id = (e ->> 'card_id')::uuid)) then
    raise exception 'Una de las cartas no existe.';
  end if;
  if exists (select 1 from jsonb_array_elements(p_inputs) e
             join public.cards c on c.id = (e ->> 'card_id')::uuid where c.rarity = 'legendaria') then
    raise exception 'Las cartas legendarias no se pueden forjar.';
  end if;

  v_w := public.forge_compute_weights(p_inputs);
  v_f := (v_w #>> '{weights,fail}')::numeric;
  v_v := (v_w #>> '{weights,variant}')::numeric;
  v_r := (v_w #>> '{weights,rare}')::numeric;
  v_e := (v_w #>> '{weights,epic}')::numeric;
  v_total := v_f + v_v + v_r + v_e;

  select jsonb_object_agg(o.outcome, coalesce(c.n, 0)) into v_counts
  from (values ('fail'), ('variant'), ('rare'), ('epic')) o(outcome)
  left join (
    select case when v_v + v_r + v_e = 0 then 'fail'
                when r < v_f then 'fail'
                when r < v_f + v_v then 'variant'
                when r < v_f + v_v + v_r then 'rare'
                else 'epic' end as outcome,
           count(*) as n
    from (select random() * v_total as r from generate_series(1, v_runs)) g
    group by 1
  ) c on c.outcome = o.outcome;

  return v_w || jsonb_build_object('runs', v_runs, 'counts', v_counts);
end;
$function$
;

CREATE OR REPLACE FUNCTION public.admin_forge_stats(p_days integer DEFAULT 14)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_days integer := least(greatest(coalesce(p_days, 14), 1), 365);
  v_from date := public.game_day() - (least(greatest(coalesce(p_days, 14), 1), 365) - 1);
begin
  return jsonb_build_object(
    'days', coalesce((
      select jsonb_agg(jsonb_build_object(
               'day', d.game_day, 'forges', d.forges, 'extra', d.extra, 'cards', d.cards,
               'variant', d.variant, 'rare', d.rare, 'epic', d.epic, 'fail', d.fail)
             order by d.game_day desc)
      from (
        select r.game_day, count(*) as forges, count(*) filter (where r.used_extra) as extra,
               sum((select coalesce(sum((e ->> 'quantity')::integer), 0) from jsonb_array_elements(r.input_cards) e)) as cards,
               count(*) filter (where r.outcome = 'variant') as variant,
               count(*) filter (where r.outcome = 'rare') as rare,
               count(*) filter (where r.outcome = 'epic') as epic,
               count(*) filter (where r.outcome = 'fail') as fail
        from public.forge_runs r where r.game_day >= v_from
        group by r.game_day
      ) d), '[]'::jsonb),
    'outcomes', (
      select jsonb_build_object(
               'variant', count(*) filter (where outcome = 'variant'), 'rare', count(*) filter (where outcome = 'rare'),
               'epic', count(*) filter (where outcome = 'epic'), 'fail', count(*) filter (where outcome = 'fail'),
               'total', count(*))
      from public.forge_runs where game_day >= v_from),
    'top_players', coalesce((
      select jsonb_agg(jsonb_build_object(
               'player', coalesce(p.display_name, p.player_code, 'Cuenta eliminada'),
               'forges', t.forges, 'cards', t.cards)
             order by t.forges desc, t.cards desc)
      from (
        select r.user_id, count(*) as forges,
               sum((select coalesce(sum((e ->> 'quantity')::integer), 0) from jsonb_array_elements(r.input_cards) e)) as cards
        from public.forge_runs r where r.game_day >= v_from
        group by r.user_id
        order by count(*) desc, 3 desc
        limit 10
      ) t
      left join public.profiles p on p.id = t.user_id), '[]'::jsonb)
  );
end;
$function$
;

CREATE OR REPLACE FUNCTION public.admin_grant_item(p_user_id uuid, p_item_key text, p_qty integer, p_note text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_note text := btrim(coalesce(p_note, ''));
begin
  if char_length(v_note) = 0 then
    raise exception 'nota_obligatoria';
  end if;
  if char_length(v_note) > 300 then
    raise exception 'nota_muy_larga';
  end if;
  return public.grant_item(p_user_id, p_item_key, p_qty, 'admin_adjust', null, v_note);
end;
$function$
;

CREATE OR REPLACE FUNCTION public.shop_item_status(p_item shop_items, p_user_id uuid, p_day date, p_balance integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
$function$
;

CREATE OR REPLACE FUNCTION public.buy_shop_item(p_item_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
$function$
;

CREATE OR REPLACE FUNCTION public.get_shop()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
               ) || public.shop_item_status(i, v_uid, v_day, v_balance)
                 || case when i.kind in ('skin', 'back') and exists (
                              select 1 from public.user_cosmetics uc where uc.user_id = v_uid and uc.cosmetic_id = i.ref_id)
                         then jsonb_build_object('status', 'ya_lo_tienes') else '{}'::jsonb end as item
        from public.shop_items i
        cross join public.game_settings gs
        left join public.pack_types pt on i.kind = 'pack' and pt.id = i.ref_id
        where gs.id = true
          and i.active
          and (i.starts_at is null or i.starts_at <= v_now)
          and (i.ends_at is null or i.ends_at > v_now)
          and i.kind in ('pack', 'shield', 'random_card', 'forge_token', 'skin', 'back')
          and i.per_user_period is distinct from 'season'
          and (i.kind <> 'pack' or (pt.id is not null and pt.archived_at is null))
          -- Una skin o un dorso solo si los cosméticos están encendidos y su cosmético existe y está activo
          -- (un artículo que quedó apuntando a un cosmético borrado se ignora).
          and (i.kind not in ('skin', 'back') or (
                gs.cosmetics_enabled
                and exists (select 1 from public.cosmetics co where co.id = i.ref_id and co.kind = i.kind and co.active)))
      ) x
    ), '[]'::jsonb)
  );
end;
$function$
;

CREATE OR REPLACE FUNCTION public.admin_upsert_shop_item(p_id uuid, p_kind text, p_title text, p_description text, p_image_url text, p_ref_id uuid, p_quantity integer, p_config jsonb, p_price integer, p_active boolean, p_starts_at timestamp with time zone, p_ends_at timestamp with time zone, p_global_stock integer, p_per_user_limit integer, p_per_user_period text, p_sort_order integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
$function$
;

CREATE OR REPLACE FUNCTION public.admin_shop_overview()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
$function$
;

CREATE OR REPLACE FUNCTION public.admin_economy_check()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
$function$
;

revoke execute on function
  public.forge_cards(jsonb),
  public.get_forge_preview(jsonb),
  public.buy_shop_item(uuid),
  public.get_shop(),
  public.admin_forge_simulate(jsonb, integer),
  public.admin_forge_stats(integer),
  public.admin_grant_item(uuid, text, integer, text),
  public.shop_item_status(public.shop_items, uuid, date, integer),
  public.admin_upsert_shop_item(uuid, text, text, text, text, uuid, integer, jsonb, integer, boolean, timestamptz, timestamptz, integer, integer, text, integer),
  public.admin_shop_overview(),
  public.admin_economy_check()
  from public, anon, authenticated;
grant execute on function
  public.forge_cards(jsonb),
  public.get_forge_preview(jsonb),
  public.buy_shop_item(uuid),
  public.get_shop()
  to authenticated, service_role;
grant execute on function
  public.admin_forge_simulate(jsonb, integer),
  public.admin_forge_stats(integer),
  public.admin_grant_item(uuid, text, integer, text),
  public.shop_item_status(public.shop_items, uuid, date, integer),
  public.admin_upsert_shop_item(uuid, text, text, text, text, uuid, integer, jsonb, integer, boolean, timestamptz, timestamptz, integer, integer, text, integer),
  public.admin_shop_overview(),
  public.admin_economy_check()
  to service_role;

commit;

notify pgrst, 'reload schema';
