-- ============================================================================
-- Reinicio total y premio de cierre de la beta, más el escudo de bienvenida.
--
-- La pieza sube DORMIDA: nada de esto hace algo hasta que, en /admin/premio-beta, se arma el interruptor
-- game_settings.beta_reward_armed, el juego está en «Cerrado» y se ejecuta. Es de una sola vez.
--
-- Solo agrega: una columna en game_settings, dos motivos de moneda, cuatro tablas y funciones nuevas. No cambia
-- ninguna función existente: usa decrease_user_card, spend_coins, grant_coins, grant_item, grant_cards_to_user,
-- award_medal, create_gift_batch y pack_schedule_skip_past.
--
-- Qué hace beta_reward_run con cada cuenta elegible (creada hasta el 30 de noviembre de 2026 y no baneada), en una
-- sola transacción: rechaza sus intercambios pendientes y vacía sus mazos; anota cuántas cartas tenía; le quita todas;
-- pone en cero su saldo y su progreso; borra sus medallas automáticas y le otorga la Beta; le da monedas, un escudo y
-- regalos con sobres (máximo 5 por regalo). Todo lo que borra o cambia queda guardado fila por fila.
--
-- Rollback: supabase/rollback/premio_beta_rollback.sql. NO se corre después de ejecutar el premio: borra lo guardado.
-- ============================================================================

begin;

insert into public.coin_reasons (reason, label, counts_for_season, counts_for_medals) values
  ('beta_reward', 'Premio de cierre de la beta', false, false),
  ('beta_reset', 'Reinicio al cerrar la beta', false, false)
on conflict (reason) do nothing;

alter table public.game_settings add column beta_reward_armed boolean not null default false;

comment on column public.game_settings.beta_reward_armed is
  'Interruptor del premio de cierre de la beta. Apagado, beta_reward_run se niega. Se apaga solo al ejecutar.';

-- ----------------------------------------------------------------------------
-- Tablas. Ningún jugador las lee ni las escribe.
-- ----------------------------------------------------------------------------
create table public.beta_reward_log (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  cards_before integer not null,
  packs_granted integer not null,
  leftover_cards integer not null,
  cards_per_pack integer not null,
  coins_granted integer not null,
  had_legendary boolean not null,
  executed_at timestamptz not null default public.game_now()
);

create table public.beta_reward_removed (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles (id) on delete cascade,
  -- La variante es otra carta, con su propio id. Sin llave foránea: no debe impedir borrar una carta.
  card_id uuid not null,
  quantity_removed integer not null,
  executed_at timestamptz not null default public.game_now()
);

create table public.beta_reward_released (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles (id) on delete cascade,
  tipo text not null check (tipo in ('mazo', 'intercambio', 'publicación')),
  ref_id uuid not null,
  detalle jsonb not null,
  executed_at timestamptz not null default public.game_now()
);

-- Todo lo demás que se borra o cambia, fila por fila (user_id nulo en lo que no es de un jugador).
create table public.beta_reward_backup (
  id bigint generated always as identity primary key,
  user_id uuid references public.profiles (id) on delete cascade,
  tabla text not null,
  fila jsonb not null,
  executed_at timestamptz not null default public.game_now()
);

alter table public.beta_reward_log enable row level security;
alter table public.beta_reward_removed enable row level security;
alter table public.beta_reward_released enable row level security;
alter table public.beta_reward_backup enable row level security;
revoke all on table public.beta_reward_log, public.beta_reward_removed, public.beta_reward_released, public.beta_reward_backup
  from public, anon, authenticated;
grant all on table public.beta_reward_log, public.beta_reward_removed, public.beta_reward_released, public.beta_reward_backup
  to service_role;

-- ----------------------------------------------------------------------------
-- Piezas internas. La vista previa y la ejecución usan las mismas, para que coincidan.
-- ----------------------------------------------------------------------------

-- El cierre de la beta: 30 de noviembre de 2026, 23:59:59.999 en Bogotá.
create function public.beta_reward_cutoff()
returns timestamptz
language sql
immutable
set search_path = public
as $$ select timestamptz '2026-12-01 04:59:59.999+00' $$;

-- Lo que le toca a cada cuenta elegible con lo que tiene ahora.
create function public.beta_reward_accounts(
  p_cards_per_pack integer, p_coins_per_leftover integer, p_base_coins integer, p_base_coins_legendary integer)
returns table (user_id uuid, cards_before integer, packs integer, leftover integer, had_legendary boolean, coins integer)
language sql
stable
security definer
set search_path = public
as $$
  with cuentas as (
    select p.id,
      coalesce(sum(uc.quantity), 0)::integer as n,
      coalesce(bool_or(c.rarity = 'legendaria'), false) as legendaria
    from public.profiles p
    left join public.user_cards uc on uc.user_id = p.id
    left join public.cards c on c.id = uc.card_id
    where p.created_at <= public.beta_reward_cutoff() and not public.is_banned(p.id)
    group by p.id
  )
  select id, n, n / p_cards_per_pack, n % p_cards_per_pack, legendaria,
    (n % p_cards_per_pack) * p_coins_per_leftover + case when legendaria then p_base_coins_legendary else p_base_coins end
  from cuentas
$$;

-- Por qué un tipo de sobre no sirve para el premio, o null si sirve. No puede haber forma de que dé una legendaria.
create function public.beta_reward_pack_problem(p_pack_type_id uuid)
returns text
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_pack public.pack_types%rowtype;
  v_variant_weight numeric;
  v_total numeric;
  v_hay_legendarias boolean;
  v_rareza text;
begin
  if p_pack_type_id is null then
    return 'Elige el tipo de sobre.';
  end if;
  select * into v_pack from public.pack_types where id = p_pack_type_id;
  if not found then
    return 'Ese tipo de sobre no existe.';
  end if;
  if v_pack.archived_at is not null then
    return 'Ese tipo de sobre está archivado.';
  end if;
  select coalesce(variant_draw_weight, 1) into v_variant_weight from public.game_settings where id = true;
  v_variant_weight := coalesce(v_variant_weight, 1);
  if not exists (select 1 from public.cards c where c.is_active and not c.is_medal_reward and c.set_id = any (v_pack.allowed_set_ids)) then
    return 'Ese tipo de sobre no tiene cartas disponibles.';
  end if;
  v_hay_legendarias := exists (select 1 from public.cards c
    where c.is_active and not c.is_medal_reward and c.set_id = any (v_pack.allowed_set_ids) and c.rarity = 'legendaria');
  if not v_hay_legendarias then
    return null;
  end if;
  select coalesce(sum(value::numeric), 0) into v_total from jsonb_each_text(v_pack.rarity_weights);
  if v_pack.guaranteed_rarity = 'legendaria' or coalesce((v_pack.rarity_weights ->> 'legendaria')::numeric, 0) > 0 or v_total <= 0 then
    return 'Ese tipo de sobre puede dar legendarias: pon el peso de legendaria en 0.';
  end if;
  -- Una rareza con peso y sin cartas hace que salga cualquiera, legendarias incluidas.
  for v_rareza in
    select key from jsonb_each_text(v_pack.rarity_weights) where value::numeric > 0
    union select v_pack.guaranteed_rarity::text where v_pack.guaranteed_rarity is not null
  loop
    if not exists (select 1 from public.cards c
      where c.is_active and not c.is_medal_reward and c.set_id = any (v_pack.allowed_set_ids)
        and c.rarity = v_rareza::public.card_rarity and (c.variant_of is null or v_variant_weight > 0)) then
      return format('Ese tipo de sobre puede dar legendarias: tiene peso en «%s» y no hay cartas de esa rareza.', v_rareza);
    end if;
  end loop;
  return null;
end;
$$;

-- Todo lo que hoy impide ejecutar. Vacío = se puede.
create function public.beta_reward_blockers(p_pack_type_id uuid)
returns text[]
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_lista text[] := '{}';
  v_armado boolean;
  v_modo text;
  v_problema text;
begin
  select beta_reward_armed, access_mode into v_armado, v_modo from public.game_settings where id = true;
  if not coalesce(v_armado, false) then
    v_lista := array_append(v_lista, 'El interruptor del premio está apagado.');
  end if;
  if v_modo is distinct from 'closed' then
    v_lista := array_append(v_lista, 'El juego tiene que estar en modo «Cerrado».');
  end if;
  if exists (select 1 from public.beta_reward_log) then
    v_lista := array_append(v_lista, 'El premio ya se ejecutó. Es de una sola vez.');
  end if;
  v_problema := public.beta_reward_pack_problem(p_pack_type_id);
  if v_problema is not null then
    v_lista := array_append(v_lista, v_problema);
  end if;
  if not exists (select 1 from public.medals m join public.cards c on c.id = m.reward_card_id
                 where m.slug = 'beta' and m.is_active and c.is_active) then
    v_lista := array_append(v_lista, 'La medalla Beta tiene que estar activa y tener una carta de recompensa activa.');
  end if;
  return v_lista;
end;
$$;

-- ----------------------------------------------------------------------------
-- Vista previa: solo lee.
-- ----------------------------------------------------------------------------
create function public.beta_reward_preview(
  p_pack_type_id uuid default null,
  p_cards_per_pack integer default 6,
  p_coins_per_leftover integer default 10,
  p_base_coins integer default 100,
  p_base_coins_legendary integer default 300)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_ids uuid[];
  v_cuentas jsonb;
  v_totales jsonb;
  v_reinicio jsonb;
  v_conserva jsonb;
begin
  if p_cards_per_pack is null or p_cards_per_pack not between 1 and 1000
     or coalesce(p_coins_per_leftover, -1) < 0 or coalesce(p_base_coins, -1) < 0 or coalesce(p_base_coins_legendary, -1) < 0 then
    raise exception 'Revisa los parámetros: cartas por sobre de 1 a 1000 y monedas desde 0.';
  end if;

  select coalesce(array_agg(a.user_id), '{}'),
    coalesce(jsonb_agg(jsonb_build_object('user_id', a.user_id, 'name', p.display_name, 'code', p.player_code,
      'cards_before', a.cards_before, 'packs', a.packs, 'leftover', a.leftover, 'had_legendary', a.had_legendary, 'coins', a.coins)
      order by a.cards_before desc, p.player_code), '[]'::jsonb),
    jsonb_build_object('accounts', count(*), 'cards', coalesce(sum(a.cards_before), 0), 'packs', coalesce(sum(a.packs), 0),
      'coins', coalesce(sum(a.coins), 0), 'legendary', count(*) filter (where a.had_legendary),
      'gifts', coalesce(sum(ceil(a.packs / 5.0)), 0), 'shields', count(*))
  into v_ids, v_cuentas, v_totales
  from public.beta_reward_accounts(p_cards_per_pack, p_coins_per_leftover, p_base_coins, p_base_coins_legendary) a
  join public.profiles p on p.id = a.user_id;

  v_reinicio := jsonb_build_object(
    'decks', (select count(distinct d.id) from public.decks d join public.deck_cards dc on dc.deck_id = d.id where d.user_id = any (v_ids)),
    'deck_accounts', (select count(distinct d.user_id) from public.decks d join public.deck_cards dc on dc.deck_id = d.id where d.user_id = any (v_ids)),
    'pending_trades', (select count(*) from public.trades t where t.status = 'pendiente' and (t.expires_at is null or t.expires_at >= now())
                         and (t.sender_id = any (v_ids) or t.receiver_id = any (v_ids))),
    'listings', 0,
    'wallets', (select count(*) from public.user_wallets w where w.user_id = any (v_ids) and w.balance > 0),
    'wallet_coins', (select coalesce(sum(w.balance), 0) from public.user_wallets w where w.user_id = any (v_ids)),
    'daily_attempts', (select count(*) from public.daily_attempts x where x.user_id = any (v_ids)),
    'shield_uses', (select count(*) from public.shield_uses x where x.user_id = any (v_ids)),
    'weekly_claims', (select count(*) from public.weekly_claims x where x.user_id = any (v_ids)),
    'items', (select coalesce(sum(x.quantity), 0) from public.user_items x where x.user_id = any (v_ids)),
    'forge_runs', (select count(*) from public.forge_runs x where x.user_id = any (v_ids)),
    'cosmetics', (select count(*) from public.user_cosmetics x where x.user_id = any (v_ids)),
    'equipped', (select count(*) from public.user_equipped_cosmetics x where x.user_id = any (v_ids)),
    'purchases', (select count(*) from public.shop_purchases x where x.user_id = any (v_ids)),
    'season_rows', (select count(*) from public.season_user_totals x where x.user_id = any (v_ids))
                   + (select count(*) from public.season_end_seen x where x.user_id = any (v_ids))
                   + (select count(*) from public.season_prize_seen x where x.user_id = any (v_ids)),
    'packs_counters', (select count(*) from public.medal_player_state x where x.user_id = any (v_ids) and x.packs_opened <> 0),
    'pending_gifts', (select count(*) from public.gifts x where x.user_id = any (v_ids) and x.status = 'pending'),
    'trades_hidden', (select count(*) from public.trades t where t.sender_id = any (v_ids) or t.receiver_id = any (v_ids)),
    'stored_packs', (select coalesce(sum(x.stored_count), 0) from public.pack_rule_players x where x.user_id = any (v_ids) and x.removed_at is null),
    'pending_offers', (select count(*) from public.pack_offers x where x.user_id = any (v_ids) and x.status = 'pending'),
    'automatic_medals', (select count(*) from public.user_medals um join public.medals m on m.id = um.medal_id
       where um.user_id = any (v_ids) and m.is_automatic
         and m.id not in (select t.medal_id from public.patron_tier_medals t where t.medal_id is not null)
         and (m.family_id is null or m.family_id not in (select x.family_id from public.patron_tier_medals t join public.medals x on x.id = t.medal_id where x.family_id is not null))),
    'medal_cards_returned', (select count(*) from public.user_medals um join public.medals m on m.id = um.medal_id
       where um.user_id = any (v_ids) and m.reward_card_id is not null and m.slug <> 'beta'
         and (not m.is_automatic or m.id in (select t.medal_id from public.patron_tier_medals t where t.medal_id is not null)
           or m.family_id in (select x.family_id from public.patron_tier_medals t join public.medals x on x.id = t.medal_id))));

  v_conserva := jsonb_build_object(
    'profiles', (select count(*) from public.profiles),
    'redemptions', (select count(*) from public.redemptions),
    'manual_medals', (select count(*) from public.user_medals um join public.medals m on m.id = um.medal_id where not m.is_automatic),
    'contacts', (select count(*) from public.contacts),
    'blocked', (select count(*) from public.blocked_users),
    'banned', (select count(*) from public.profiles p where public.is_banned(p.id)),
    'ledger', (select count(*) from public.coin_ledger));

  return jsonb_build_object('accounts', v_cuentas, 'totals', v_totales, 'reset', v_reinicio, 'keep', v_conserva,
    'blockers', to_jsonb(public.beta_reward_blockers(p_pack_type_id)));
end;
$$;

-- ----------------------------------------------------------------------------
-- La ejecución. Una sola transacción: si algo falla, no queda nada a medias.
-- ----------------------------------------------------------------------------
create function public.beta_reward_run(
  p_admin_id uuid,
  p_pack_type_id uuid,
  p_cards_per_pack integer default 6,
  p_coins_per_leftover integer default 10,
  p_base_coins integer default 100,
  p_base_coins_legendary integer default 300)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  c_mensaje constant text := 'Gracias por estar en la beta. Estos son tus sobres BetaRewards.';
  v_impedimentos text[];
  v_ids uuid[];
  v_trades uuid[];
  v_decks uuid[];
  v_patreon_medallas uuid[];
  v_patreon_familias uuid[];
  v_beta uuid;
  v_tabla text;
  v_carta record;
  v_fila record;
  v_max integer;
  v_tanda integer;
  v_cuantos integer;
  v_destino uuid[];
  v_regalos integer := 0;
  v_cartas integer := 0;
  v_mazos integer;
  v_intercambios integer;
begin
  if not coalesce((select is_admin from public.profiles where id = p_admin_id), false) then
    raise exception 'No autorizado: se requiere acceso de administrador.';
  end if;
  if p_cards_per_pack is null or p_cards_per_pack not between 1 and 1000
     or coalesce(p_coins_per_leftover, -1) < 0 or coalesce(p_base_coins, -1) < 0 or coalesce(p_base_coins_legendary, -1) < 0 then
    raise exception 'Revisa los parámetros: cartas por sobre de 1 a 1000 y monedas desde 0.';
  end if;

  -- Dos ejecuciones a la vez pasan de a una; la segunda encuentra el registro lleno.
  perform pg_advisory_xact_lock(hashtext('beta_reward'));
  perform 1 from public.game_settings where id = true for update;

  v_impedimentos := public.beta_reward_blockers(p_pack_type_id);
  if cardinality(v_impedimentos) > 0 then
    raise exception '%', v_impedimentos[1];
  end if;

  select array_agg(a.user_id) into v_ids
  from public.beta_reward_accounts(p_cards_per_pack, p_coins_per_leftover, p_base_coins, p_base_coins_legendary) a;
  if v_ids is null then
    raise exception 'No hay cuentas elegibles.';
  end if;

  -- 1) Intercambios pendientes: rechazados (los vencidos quedan como vencidos). Mazos: vacíos.
  perform public.expire_old_trades();
  select coalesce(array_agg(t.id), '{}') into v_trades
  from public.trades t
  where t.status = 'pendiente' and (t.sender_id = any (v_ids) or t.receiver_id = any (v_ids));
  insert into public.beta_reward_released (user_id, tipo, ref_id, detalle)
  select case when t.sender_id = any (v_ids) then t.sender_id else t.receiver_id end, 'intercambio', t.id,
    jsonb_build_object('trade', to_jsonb(t), 'items', (select coalesce(jsonb_agg(to_jsonb(ti)), '[]'::jsonb) from public.trade_items ti where ti.trade_id = t.id))
  from public.trades t where t.id = any (v_trades);
  update public.trades set status = 'rechazado', resolved_at = now() where id = any (v_trades);
  v_intercambios := cardinality(v_trades);

  select coalesce(array_agg(d.id), '{}') into v_decks
  from public.decks d
  where d.user_id = any (v_ids) and exists (select 1 from public.deck_cards dc where dc.deck_id = d.id);
  insert into public.beta_reward_released (user_id, tipo, ref_id, detalle)
  select d.user_id, 'mazo', d.id,
    jsonb_build_object('deck', to_jsonb(d), 'cards', (select jsonb_agg(to_jsonb(dc)) from public.deck_cards dc where dc.deck_id = d.id))
  from public.decks d where d.id = any (v_decks);
  delete from public.deck_cards where deck_id = any (v_decks);
  update public.decks set is_complete = false, updated_at = now() where id = any (v_decks);
  v_mazos := cardinality(v_decks);

  -- 2) Lo que tenía cada uno, ANTES de quitar nada.
  insert into public.beta_reward_log (user_id, cards_before, packs_granted, leftover_cards, cards_per_pack, coins_granted, had_legendary)
  select a.user_id, a.cards_before, a.packs, a.leftover, p_cards_per_pack, a.coins, a.had_legendary
  from public.beta_reward_accounts(p_cards_per_pack, p_coins_per_leftover, p_base_coins, p_base_coins_legendary) a;

  -- 3) Todas las cartas, siempre con decrease_user_card.
  for v_carta in select * from public.user_cards where user_id = any (v_ids) order by user_id, card_id loop
    insert into public.beta_reward_backup (user_id, tabla, fila) values (v_carta.user_id, 'user_cards', to_jsonb(v_carta));
    insert into public.beta_reward_removed (user_id, card_id, quantity_removed) values (v_carta.user_id, v_carta.card_id, v_carta.quantity);
    perform public.decrease_user_card(v_carta.user_id, v_carta.card_id, v_carta.quantity);
    v_cartas := v_cartas + v_carta.quantity;
  end loop;

  -- 4) El reinicio del progreso, guardando cada fila.
  for v_fila in select * from public.user_wallets where user_id = any (v_ids) and balance > 0 loop
    insert into public.beta_reward_backup (user_id, tabla, fila) values (v_fila.user_id, 'user_wallets', to_jsonb(v_fila));
    perform public.spend_coins(v_fila.user_id, v_fila.balance, 'beta_reset', 'beta', null, 'beta_reset_2026');
  end loop;

  foreach v_tabla in array array['daily_attempts', 'shield_uses', 'weekly_claims', 'user_items', 'forge_runs',
    'user_cosmetics', 'user_equipped_cosmetics', 'shop_purchases', 'season_user_totals', 'season_end_seen', 'season_prize_seen']
  loop
    execute format('insert into public.beta_reward_backup (user_id, tabla, fila)
      select x.user_id, %L, to_jsonb(x) from public.%I x where x.user_id = any ($1)', v_tabla, v_tabla) using v_ids;
    execute format('delete from public.%I where user_id = any ($1)', v_tabla) using v_ids;
  end loop;

  insert into public.beta_reward_backup (user_id, tabla, fila)
  select null, 'shop_items', jsonb_build_object('id', s.id, 'global_sold', s.global_sold) from public.shop_items s where s.global_sold > 0;
  update public.shop_items set global_sold = 0 where global_sold > 0;

  insert into public.beta_reward_backup (user_id, tabla, fila)
  select x.user_id, 'medal_player_state', to_jsonb(x) from public.medal_player_state x where x.user_id = any (v_ids) and x.packs_opened <> 0;
  update public.medal_player_state set packs_opened = 0 where user_id = any (v_ids) and packs_opened <> 0;

  insert into public.beta_reward_backup (user_id, tabla, fila)
  select x.user_id, 'gifts', to_jsonb(x) from public.gifts x where x.user_id = any (v_ids) and x.status = 'pending';
  update public.gifts set status = 'cancelled' where user_id = any (v_ids) and status = 'pending';

  insert into public.beta_reward_backup (user_id, tabla, fila)
  select x.user_id, 'pack_offers', to_jsonb(x) from public.pack_offers x where x.user_id = any (v_ids) and x.status = 'pending';
  delete from public.pack_offers where user_id = any (v_ids) and status = 'pending';

  -- Sobres acumulados a 0. La fecha se adelanta para que lo vencido no vuelva a sumarse; las reglas no se tocan.
  for v_fila in
    select * from public.pack_rule_players
    where user_id = any (v_ids) and removed_at is null and (stored_count > 0 or next_due_at <= public.game_now())
    order by id
  loop
    insert into public.beta_reward_backup (user_id, tabla, fila) values (v_fila.user_id, 'pack_rule_players', to_jsonb(v_fila));
    update public.pack_rule_players set stored_count = 0 where id = v_fila.id;
    perform public.pack_schedule_skip_past(v_fila.id);
  end loop;

  -- Historial de intercambios: oculto para quien se reinicia, sin borrarlo.
  insert into public.beta_reward_backup (user_id, tabla, fila)
  select case when t.sender_id = any (v_ids) then t.sender_id else t.receiver_id end, 'trades',
    jsonb_build_object('id', t.id, 'hidden_by_sender', t.hidden_by_sender, 'hidden_by_receiver', t.hidden_by_receiver)
  from public.trades t where t.sender_id = any (v_ids) or t.receiver_id = any (v_ids);
  update public.trades set hidden_by_sender = true where sender_id = any (v_ids);
  update public.trades set hidden_by_receiver = true where receiver_id = any (v_ids);

  -- 5) Medallas: se van las automáticas (las de Patreon no), vuelve la Beta y las cartas de las que se quedan.
  select coalesce(array_agg(t.medal_id), '{}') into v_patreon_medallas from public.patron_tier_medals t where t.medal_id is not null;
  select coalesce(array_agg(distinct m.family_id), '{}') into v_patreon_familias
  from public.medals m where m.id = any (v_patreon_medallas) and m.family_id is not null;

  insert into public.beta_reward_backup (user_id, tabla, fila)
  select um.user_id, 'user_medals', to_jsonb(um)
  from public.user_medals um join public.medals m on m.id = um.medal_id
  where um.user_id = any (v_ids) and m.is_automatic and m.id <> all (v_patreon_medallas)
    and (m.family_id is null or m.family_id <> all (v_patreon_familias));
  delete from public.user_medals um using public.medals m
  where m.id = um.medal_id and um.user_id = any (v_ids) and m.is_automatic and m.id <> all (v_patreon_medallas)
    and (m.family_id is null or m.family_id <> all (v_patreon_familias));

  insert into public.beta_reward_backup (user_id, tabla, fila)
  select p.id, 'profiles', jsonb_build_object('featured_medal_id', p.featured_medal_id)
  from public.profiles p
  where p.id = any (v_ids) and p.featured_medal_id is not null
    and not exists (select 1 from public.user_medals um where um.user_id = p.id and um.medal_id = p.featured_medal_id);
  update public.profiles p set featured_medal_id = null
  where p.id = any (v_ids) and p.featured_medal_id is not null
    and not exists (select 1 from public.user_medals um where um.user_id = p.id and um.medal_id = p.featured_medal_id);

  insert into public.beta_reward_backup (user_id, tabla, fila)
  select null, 'game_settings', jsonb_build_object('medals_count_since', g.medals_count_since) from public.game_settings g where g.id = true;
  update public.game_settings set medals_count_since = public.game_now() where id = true;

  select id into v_beta from public.medals where slug = 'beta';
  for v_fila in
    select um.user_id, m.reward_card_id
    from public.user_medals um join public.medals m on m.id = um.medal_id
    where um.user_id = any (v_ids) and m.reward_card_id is not null and m.id <> v_beta
    order by um.user_id, m.id
  loop
    perform public.grant_cards_to_user(v_fila.user_id, jsonb_build_array(jsonb_build_object('card_id', v_fila.reward_card_id, 'quantity', 1)));
  end loop;
  for v_fila in select unnest(v_ids) as user_id loop
    perform public.award_medal(v_fila.user_id, v_beta, null);
  end loop;

  -- 6) Monedas y escudo.
  for v_fila in select l.user_id, l.coins_granted from public.beta_reward_log l where l.user_id = any (v_ids) loop
    if v_fila.coins_granted > 0 then
      perform public.grant_coins(v_fila.user_id, v_fila.coins_granted, 'beta_reward', 'beta', null, 'beta_reward_2026');
    end if;
    perform public.grant_item(v_fila.user_id, 'shield', 1, 'Premio de cierre de la beta', 'beta_reward_2026');
  end loop;

  -- 7) Los sobres, como regalos de máximo 5. En cada tanda, un regalo para todos los que reciben la misma cantidad.
  select coalesce(max(packs_granted), 0) into v_max from public.beta_reward_log;
  for v_tanda in 1..ceil(v_max / 5.0)::integer loop
    for v_cuantos in 1..5 loop
      select array_agg(l.user_id) into v_destino
      from public.beta_reward_log l
      where l.user_id = any (v_ids) and least(5, l.packs_granted - 5 * (v_tanda - 1)) = v_cuantos;
      if v_destino is null then
        continue;
      end if;
      perform public.create_gift_batch(p_admin_id, 'Premio de la beta', c_mensaje, p_pack_type_id, '[]'::jsonb, 'emails',
        '{}'::text[], false, jsonb_build_array(jsonb_build_object('pack_type_id', p_pack_type_id, 'quantity', v_cuantos)), v_destino);
      v_regalos := v_regalos + cardinality(v_destino);
    end loop;
  end loop;

  update public.game_settings set beta_reward_armed = false where id = true;

  return (
    select jsonb_build_object(
      'accounts', count(*), 'packs', coalesce(sum(packs_granted), 0), 'coins', coalesce(sum(coins_granted), 0),
      'legendary', count(*) filter (where had_legendary), 'cards_removed', v_cartas, 'gifts', v_regalos,
      'decks', v_mazos, 'trades', v_intercambios, 'listings', 0, 'shields', count(*))
    from public.beta_reward_log);
end;
$$;

-- ----------------------------------------------------------------------------
-- Lo que llama el jugador.
-- ----------------------------------------------------------------------------

-- Para el popup: lo suyo, o null si no entró.
create function public.player_beta_reward()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object('cards_before', l.cards_before, 'packs_granted', l.packs_granted, 'leftover_cards', l.leftover_cards,
    'cards_per_pack', l.cards_per_pack, 'coins_granted', l.coins_granted, 'had_legendary', l.had_legendary)
  from public.beta_reward_log l
  where l.user_id = auth.uid()
$$;

-- El escudo de bienvenida de las cuentas nuevas. Una sola vez por cuenta; se puede llamar en cada visita.
create function public.claim_welcome_shield()
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_creada timestamptz;
  v_filas integer;
begin
  if v_user_id is null or public.is_banned(v_user_id) then
    return false;
  end if;
  select created_at into v_creada from public.profiles where id = v_user_id;
  if v_creada is null or v_creada <= public.beta_reward_cutoff() then
    return false;
  end if;
  if (select access_mode from public.game_settings where id = true) = 'closed' then
    return false;
  end if;
  insert into public.user_notices (user_id, notice_key, seen_at)
  values (v_user_id, 'welcome_shield', public.game_now())
  on conflict (user_id, notice_key) do nothing;
  get diagnostics v_filas = row_count;
  if v_filas = 0 then
    return false;
  end if;
  begin
    perform public.grant_item(v_user_id, 'shield', 1, 'Escudo de bienvenida', 'welcome_shield');
  exception when others then
    -- Ya tiene el máximo: no hay nada que darle. Cualquier otro error deshace la marca y se reintenta en otra visita.
    if sqlerrm <> 'limite_alcanzado' then
      raise;
    end if;
    return false;
  end;
  return true;
end;
$$;

revoke execute on function public.beta_reward_cutoff() from public, anon, authenticated;
revoke execute on function public.beta_reward_accounts(integer, integer, integer, integer) from public, anon, authenticated;
revoke execute on function public.beta_reward_pack_problem(uuid) from public, anon, authenticated;
revoke execute on function public.beta_reward_blockers(uuid) from public, anon, authenticated;
revoke execute on function public.beta_reward_preview(uuid, integer, integer, integer, integer) from public, anon, authenticated;
revoke execute on function public.beta_reward_run(uuid, uuid, integer, integer, integer, integer) from public, anon, authenticated;
revoke execute on function public.player_beta_reward() from public, anon;
revoke execute on function public.claim_welcome_shield() from public, anon;
grant execute on function public.beta_reward_cutoff() to service_role;
grant execute on function public.beta_reward_accounts(integer, integer, integer, integer) to service_role;
grant execute on function public.beta_reward_pack_problem(uuid) to service_role;
grant execute on function public.beta_reward_blockers(uuid) to service_role;
grant execute on function public.beta_reward_preview(uuid, integer, integer, integer, integer) to service_role;
grant execute on function public.beta_reward_run(uuid, uuid, integer, integer, integer, integer) to service_role;
grant execute on function public.player_beta_reward() to authenticated, service_role;
grant execute on function public.claim_welcome_shield() to authenticated, service_role;

-- ----------------------------------------------------------------------------
-- Verificación: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  v_tabla text;
  v_funcion text;
begin
  if (select beta_reward_armed from public.game_settings where id = true) then
    raise exception 'El interruptor tiene que quedar apagado. Se deshace todo.';
  end if;
  foreach v_tabla in array array['beta_reward_log', 'beta_reward_removed', 'beta_reward_released', 'beta_reward_backup'] loop
    if not (select relrowsecurity from pg_class where oid = ('public.' || v_tabla)::regclass)
       or has_any_column_privilege('anon', 'public.' || v_tabla, 'select,insert,update')
       or has_any_column_privilege('authenticated', 'public.' || v_tabla, 'select,insert,update') then
      raise exception 'La tabla % quedó abierta a un jugador. Se deshace todo.', v_tabla;
    end if;
  end loop;
  foreach v_funcion in array array['public.beta_reward_cutoff()', 'public.beta_reward_accounts(integer, integer, integer, integer)',
    'public.beta_reward_pack_problem(uuid)', 'public.beta_reward_blockers(uuid)',
    'public.beta_reward_preview(uuid, integer, integer, integer, integer)',
    'public.beta_reward_run(uuid, uuid, integer, integer, integer, integer)']
  loop
    if has_function_privilege('anon', v_funcion, 'execute') or has_function_privilege('authenticated', v_funcion, 'execute') then
      raise exception 'La función % quedó abierta a un jugador. Se deshace todo.', v_funcion;
    end if;
  end loop;
  if has_function_privilege('anon', 'public.player_beta_reward()', 'execute')
     or has_function_privilege('anon', 'public.claim_welcome_shield()', 'execute')
     or not has_function_privilege('authenticated', 'public.player_beta_reward()', 'execute')
     or not has_function_privilege('authenticated', 'public.claim_welcome_shield()', 'execute') then
    raise exception 'Los permisos de las funciones del jugador no quedaron como deben. Se deshace todo.';
  end if;
end
$verificar$;

-- Regla de CLAUDE.md: ninguna columna que apunte a usuarios sin ON DELETE
-- CASCADE ni SET NULL.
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
