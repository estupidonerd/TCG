-- ============================================================================
-- ESCUDOS DE RACHA: semanas cerradas, semana activa y entrega.
--
--   * El escudo se gasta en el primer día cerrado sin completar, aunque la semana ya esté perdida.
--   * Se revisa desde el día de registro de la cuenta, nunca antes del arranque del juego
--     (game_settings.legendary_cycle_start). Ya no hace falta haber completado un reto antes.
--   * Una semana cerrada solo la cubren escudos que se tenían al cierre (según item_ledger).
--     En la semana en curso cubre días anteriores a hoy aunque el escudo llegue después; hoy nunca.
--   * Cada semana que queda completa se entrega en ese momento, una sola vez y en orden.
--   * La Tienda aplica los escudos pendientes antes de revisar el tope al vender un escudo.
--
-- Solo cambia dos funciones: apply_auto_shields y buy_shop_item. Sin tablas ni columnas nuevas.
-- Reversa: supabase/rollback/escudos_cierre_semana_rollback.sql
-- ============================================================================

begin;

do $previo$
begin
  if to_regprocedure('public.apply_auto_shields(uuid)') is null
     or to_regprocedure('public.buy_shop_item(uuid)') is null
     or to_regprocedure('public.settle_week_if_complete(uuid, date)') is null then
    raise exception 'Faltan las migraciones de la racha semanal o de la tienda. No se hizo nada.';
  end if;
end
$previo$;

create or replace function public.apply_auto_shields(p_user_id uuid)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_today date := public.game_day();
  v_current_ws date := public.game_week_start(public.game_day());
  v_from date;
  v_day date;
  v_ws date;
  v_close timestamptz;
  v_left integer;
  v_available integer;
  v_inserted integer;
  v_covered integer := 0;
begin
  if p_user_id is null then
    return 0;
  end if;

  -- Todo lo de aquí es una sola unidad: si algo falla, no queda nada a medias.
  begin
    -- Un jugador a la vez: dos aperturas simultáneas no gastan dos escudos por el mismo día.
    perform pg_advisory_xact_lock(hashtextextended('shield:' || p_user_id::text, 0));

    -- Desde dónde se revisa: el día en que se registró la cuenta, y nunca antes del arranque del juego.
    select greatest(public.game_day(p.created_at), g.legendary_cycle_start) into v_from
    from public.profiles p cross join public.game_settings g
    where p.id = p_user_id and g.id = true;
    if v_from is null then
      return 0;
    end if;

    select quantity into v_left from public.user_items
    where user_id = p_user_id and item_key = 'shield' for update;
    v_left := coalesce(v_left, 0);

    -- Los días cerrados sin completar ni cubrir, del más viejo al más nuevo. Hoy nunca entra.
    for v_day in
      select g.d::date
      from generate_series(v_from::timestamp, (v_today - 1)::timestamp, interval '1 day') as g(d)
      where not exists (select 1 from public.daily_attempts a
                        where a.user_id = p_user_id and a.day = g.d::date and a.completed_at is not null)
        and not exists (select 1 from public.shield_uses s
                        where s.user_id = p_user_id and s.day = g.d::date)
      order by g.d
    loop
      exit when v_left < 1;

      -- Una semana ya cerrada solo la cubren los escudos que se tenían cuando cerró (jueves 00:00 de
      -- Colombia): lo que hay hoy, menos lo recibido después, más lo gastado después en días posteriores
      -- a esa semana.
      v_ws := public.game_week_start(v_day);
      if v_ws < v_current_ws then
        v_close := (v_ws + 7)::timestamp at time zone 'America/Bogota';
        v_available := v_left
          - coalesce((select sum(l.delta) from public.item_ledger l
                      where l.user_id = p_user_id and l.item_key = 'shield'
                        and l.delta > 0 and l.created_at >= v_close), 0)
          + (select count(*) from public.shield_uses s
             where s.user_id = p_user_id and s.used_at >= v_close and s.day >= v_ws + 7);
        continue when v_available < 1;
      end if;

      insert into public.shield_uses (user_id, day) values (p_user_id, v_day)
      on conflict (user_id, day) do nothing;
      get diagnostics v_inserted = row_count;
      continue when v_inserted = 0;

      perform public.consume_item(p_user_id, 'shield', 1, 'weekly_shield');
      v_left := v_left - 1;
      v_covered := v_covered + 1;
    end loop;

    -- Cada semana con algún escudo que haya quedado completa y sin entrega se entrega aquí, en orden.
    for v_ws in
      select distinct public.game_week_start(s.day) as semana
      from public.shield_uses s
      where s.user_id = p_user_id
        and s.day >= public.game_week_start(v_from)
        and not exists (select 1 from public.weekly_claims c
                        where c.user_id = p_user_id and c.week_start = public.game_week_start(s.day))
      order by semana
    loop
      perform public.settle_week_if_complete(p_user_id, v_ws);
    end loop;

    return v_covered;
  exception when others then
    raise warning 'racha_semana: falló el uso automático de escudos del jugador %: % (%). Se deshizo; se reintenta luego.',
      p_user_id, sqlerrm, sqlstate;
    return 0;
  end;
end;
$$;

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
  v_key text;
  v_forge_name text;
  v_forge_image text;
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
  if v_item.kind = 'forge_token' then
    raise exception 'Ese artículo no está disponible.';
  end if;
  if v_item.kind = 'shield' then
    v_key := 'shield';
  elsif v_item.kind = 'forge_item' then
    -- El objeto tiene que seguir activo (se comprueba ANTES de cobrar).
    select f.item_key, c.label, f.image_url into v_key, v_forge_name, v_forge_image
    from public.forge_items f join public.item_catalog c on c.item_key = f.item_key
    where f.id = v_item.ref_id and c.is_active;
    if not found then
      raise exception 'Ese artículo no está disponible.';
    end if;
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

  -- Antes de mirar el tope del inventario se aplican los escudos de los días ya cerrados.
  if v_item.kind = 'shield' then
    perform public.apply_auto_shields(v_uid);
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
    -- shield u objeto de forja: entrega la cantidad completa o nada.
    begin
      v_fit := public.grant_item(v_uid, v_key, v_item.quantity, 'shop_purchase', 'shop:' || v_purchase::text, null);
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
    select coalesce((select quantity from public.user_items where user_id = v_uid and item_key = v_key), 0),
           (select max_quantity from public.item_catalog where item_key = v_key)
      into v_inv, v_max;
    v_delivery := jsonb_build_object('item_key', v_key, 'quantity', v_fit, 'inventory', v_inv, 'max', v_max);
    if v_item.kind = 'forge_item' then
      v_delivery := v_delivery || jsonb_build_object('name', v_forge_name,
                                                     'image_url', coalesce(v_item.image_url, v_forge_image));
    end if;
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
$function$;

revoke execute on function public.apply_auto_shields(uuid) from public, anon, authenticated;
grant execute on function public.apply_auto_shields(uuid) to service_role;
revoke execute on function public.buy_shop_item(uuid) from public, anon;
grant execute on function public.buy_shop_item(uuid) to authenticated, service_role;

-- ----------------------------------------------------------------------------
-- Autoverificación: si algo no quedó como se esperaba, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
begin
  if has_function_privilege('anon', 'public.apply_auto_shields(uuid)', 'execute')
     or has_function_privilege('authenticated', 'public.apply_auto_shields(uuid)', 'execute')
     or not has_function_privilege('service_role', 'public.apply_auto_shields(uuid)', 'execute') then
    raise exception 'apply_auto_shields no quedó solo para service_role. Se deshace todo.';
  end if;
  if has_function_privilege('anon', 'public.buy_shop_item(uuid)', 'execute')
     or not has_function_privilege('authenticated', 'public.buy_shop_item(uuid)', 'execute') then
    raise exception 'Los permisos de buy_shop_item no quedaron como se esperaba. Se deshace todo.';
  end if;
  if pg_get_functiondef('public.apply_auto_shields(uuid)'::regprocedure) not like '%item_ledger%'
     or pg_get_functiondef('public.apply_auto_shields(uuid)'::regprocedure) not like '%settle_week_if_complete%'
     or pg_get_functiondef('public.buy_shop_item(uuid)'::regprocedure) not like '%apply_auto_shields%' then
    raise exception 'Las funciones no quedaron con el texto nuevo. Se deshace todo.';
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
