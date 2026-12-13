-- ============================================================================
-- FORJA DE CARTAS (subpestaña «Forja» de Arcade)
--
-- El jugador pone de 3 a 6 copias SOBRANTES (nunca legendarias, nunca las reservadas por un
-- mazo o por un intercambio pendiente, nunca la última copia), y la forja las consume y sortea:
-- una variante, una carta rara, una carta épica o nada («falla»). Si falla, se pierden las cartas
-- y se devuelve un consuelo en monedas según la rareza de lo puesto. Todo es nuevo y se suma:
-- dos tablas, cuatro columnas en game_settings y las funciones de abajo. No renombra, elimina ni
-- cambia el tipo de nada existente, y NO toca accept_trade, create_trade, open_pack_for_user,
-- redeem_code, grant_cards_to_user ni las funciones del reto diario o de la semana.
--
-- Depende de 2.3 (game_now, game_day, grant_coins, consume_item, el objeto «forge_token» y el
-- motivo «forge_consolation», que NO cuenta para la temporada), de 2.5 (la subpestaña Forja:
-- usa la clave «forge» de challenges_tabs_enabled; no se crea ningún ajuste de sección nuevo) y
-- de grant_cards_to_user (1.11).
--
--   Tablas (RLS activado en las dos; los jugadores no las leen directo):
--     forge_runs                 el historial de cada forja: quién, qué día de juego, qué cartas
--                                puso (JSON), qué salió, qué carta recibió, cuánto consuelo y si
--                                usó una forja extra.
--     forge_consolation_values   las monedas de consuelo por rareza (editables).
--   game_settings: forge_min_cards (3), forge_max_cards (6), forge_keep_copies (1) y forge_odds
--   (los pesos, los bonos, los topes y los umbrales de los medidores; todo editable).
--
--   Para el jugador (EXECUTE a authenticated; usan auth.uid(), nunca reciben el usuario):
--     forge_cards(p_inputs), get_forge_preview(p_inputs), get_my_forge_cards()
--   Para el admin (EXECUTE solo service_role; se llaman desde Server Actions con requireAdmin()):
--     admin_forge_simulate(p_inputs, p_runs), admin_forge_stats(p_days)
--   Internas (EXECUTE solo service_role):
--     forge_odds_is_valid(jsonb), forge_spare_copies(usuario, carta),
--     forge_validate_inputs(usuario, cartas, exigir_rango, bloquear),
--     forge_compute_weights(cartas)
--
-- Reglas (lo que se acordó):
--   * Copias que sobran de una carta = cantidad − máximo(forge_keep_copies, copias reservadas por
--     mazos) − copias comprometidas en intercambios pendientes (las ofrecidas por el jugador y las
--     que le piden). Los mazos reservan el MÁXIMO entre sus mazos, no la suma. No se usan cartas
--     legendarias ni ocultas (cards.is_active = false).
--   * La primera forja de cada día de juego (game_day) es gratis. Las siguientes consumen 1
--     «forge_token» (si no hay, error «sin_forja_disponible») y quedan marcadas como used_extra.
--   * Pesos: se parte de forge_odds.weights (fail, variant, rare, epic) y se suman bonos por cada
--     copia puesta: una carta RARA suma a rare y a epic lo de per_copy.rare_card; una ÉPICA, lo de
--     per_copy.epic_card; una VARIANTE, lo de per_copy.variant_no_other, SOLO si no hay otra variante
--     posible en la mezcla (una variante puesta no suma el bono de su rareza). Después, por cada carta
--     puesta por encima de forge_min_cards se suma per_extra_card. rare y epic no pasan de caps.
--   * «Variante posible» = hay una variante activa (de una expansión activa) cuya carta base está
--     entre las cartas puestas. Si no la hay, el peso de variant vale 0. La variante que sale se
--     elige entre esas, ponderando por las copias puestas de su carta base (aunque el jugador ya la
--     tenga: recibe una copia más).
--   * Una rareza que no tiene ninguna carta visible (activa, de una expansión activa, no variante)
--     pesa 0. Si no queda ningún resultado posible, sale «falla».
--   * Rara o épica: una carta al azar de esa rareza entre las visibles (nunca variantes, ocultas ni
--     legendarias). El sorteo usa random() del servidor.
--   * Una sola forja por jugador a la vez (candado por jugador + filas de user_cards bloqueadas):
--     dos forjas simultáneas con las mismas cartas, solo una pasa.
--   * El medidor (get_forge_preview) NUNCA devuelve porcentajes ni pesos: solo «bajas», «medias» o
--     «altas» según los umbrales de forge_odds.levels.
--
-- Llaves (ON DELETE): forge_runs.user_id CASCADE (historial propio del jugador: borrar una cuenta
-- no se bloquea); forge_runs.result_card_id SET NULL (borrar una carta no se bloquea). Las cartas
-- consumidas van como JSON dentro de forge_runs.input_cards (con su nombre y rareza de ese
-- momento), sin llave a cards: el historial nunca impide borrar una carta.
--
-- Hora: usa game_now() y game_day() (reloj de pruebas), nunca now().
--
-- Rollback: supabase/rollback/forja_rollback.sql
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase (primero en Pruebas).
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- Una validación para forge_odds (la usa una restricción de game_settings).
-- ----------------------------------------------------------------------------
create or replace function public.forge_odds_is_valid(p jsonb)
returns boolean
language plpgsql
immutable
set search_path = public
as $$
declare
  k text;
  v numeric;
begin
  if p is null or jsonb_typeof(p) <> 'object' then
    return false;
  end if;
  foreach k in array array[
    'weights,fail', 'weights,variant', 'weights,rare', 'weights,epic',
    'per_copy,rare_card,rare', 'per_copy,rare_card,epic',
    'per_copy,epic_card,rare', 'per_copy,epic_card,epic',
    'per_copy,variant_no_other,rare', 'per_copy,variant_no_other,epic',
    'per_extra_card,rare', 'per_extra_card,epic',
    'caps,rare', 'caps,epic',
    'levels,rare,medias', 'levels,rare,altas', 'levels,epic,medias', 'levels,epic,altas'
  ] loop
    if jsonb_typeof(p #> string_to_array(k, ',')) is distinct from 'number' then
      return false;
    end if;
    v := (p #>> string_to_array(k, ','))::numeric;
    if v < 0 or v > 100000 then
      return false;
    end if;
  end loop;
  if (p #>> '{levels,rare,medias}')::numeric > (p #>> '{levels,rare,altas}')::numeric
     or (p #>> '{levels,epic,medias}')::numeric > (p #>> '{levels,epic,altas}')::numeric then
    return false;
  end if;
  return true;
exception when others then
  return false;
end;
$$;

-- ----------------------------------------------------------------------------
-- game_settings
-- ----------------------------------------------------------------------------
alter table public.game_settings
  add column forge_min_cards integer not null default 3
    constraint game_settings_forge_min_cards check (forge_min_cards between 1 and 20),
  add column forge_max_cards integer not null default 6
    constraint game_settings_forge_max_cards check (forge_max_cards between 1 and 20),
  add column forge_keep_copies integer not null default 1
    constraint game_settings_forge_keep_copies check (forge_keep_copies between 0 and 10),
  add column forge_odds jsonb not null default '{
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

alter table public.game_settings
  add constraint game_settings_forge_cards_range check (forge_min_cards <= forge_max_cards),
  add constraint game_settings_forge_odds_valid check (public.forge_odds_is_valid(forge_odds));

comment on column public.game_settings.forge_min_cards is 'Mínimo de cartas que se ponen en una forja (suma de copias).';
comment on column public.game_settings.forge_max_cards is 'Máximo de cartas que se ponen en una forja (suma de copias).';
comment on column public.game_settings.forge_keep_copies is 'Copias que el jugador siempre conserva de cada carta (0 a 10); los mazos pueden reservar más.';
comment on column public.game_settings.forge_odds is
  'Pesos, bonos por copia y por carta extra, topes y umbrales de los medidores de la forja. Solo lo ve el admin: los jugadores ven niveles, nunca porcentajes.';

-- ----------------------------------------------------------------------------
-- Tablas
-- ----------------------------------------------------------------------------
create table public.forge_consolation_values (
  rarity text primary key check (rarity in ('comun', 'rara', 'epica', 'legendaria')),
  coins integer not null check (coins >= 0)
);

comment on table public.forge_consolation_values is
  'Monedas de consuelo por cada carta de esa rareza que se pierde en una forja fallida.';

insert into public.forge_consolation_values (rarity, coins) values
  ('comun', 1), ('rara', 3), ('epica', 8), ('legendaria', 0);

create table public.forge_runs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  game_day date not null,
  -- [{card_id, quantity, rarity, name}]: sin llave a cards a propósito (ver el encabezado).
  input_cards jsonb not null check (jsonb_typeof(input_cards) = 'array'),
  outcome text not null check (outcome in ('variant', 'rare', 'epic', 'fail')),
  result_card_id uuid references public.cards (id) on delete set null,
  coins_returned integer not null default 0 check (coins_returned >= 0),
  used_extra boolean not null default false,
  created_at timestamptz not null default public.game_now()
);

comment on table public.forge_runs is 'Historial de forjas. Los jugadores no lo leen directo.';

create index idx_forge_runs_user_day on public.forge_runs (user_id, game_day);
create index idx_forge_runs_day on public.forge_runs (game_day);

-- ----------------------------------------------------------------------------
-- RLS + GRANTS. Nada de acceso directo para jugadores ni anon.
-- ----------------------------------------------------------------------------
alter table public.forge_runs enable row level security;
alter table public.forge_consolation_values enable row level security;

revoke all on table public.forge_runs, public.forge_consolation_values
  from public, anon, authenticated;
grant all on table public.forge_runs, public.forge_consolation_values to service_role;

-- ============================================================================
-- FUNCIONES INTERNAS (solo service_role)
-- ============================================================================

-- Cuántas copias de una carta SOBRAN para forjar: cantidad menos lo que se conserva (el máximo
-- entre forge_keep_copies y la reserva de mazo) menos lo comprometido en intercambios pendientes.
create or replace function public.forge_spare_copies(p_user_id uuid, p_card_id uuid)
returns integer
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((
    select greatest(0,
      uc.quantity
      - greatest(gs.forge_keep_copies, public.deck_reserved_quantity(p_user_id, p_card_id))
      - coalesce((select sum(ti.quantity)
                  from public.trade_items ti
                  join public.trades t on t.id = ti.trade_id
                  where ti.user_id = p_user_id and ti.card_id = p_card_id and t.status = 'pendiente'), 0)
    )::integer
    from public.user_cards uc
    cross join public.game_settings gs
    where uc.user_id = p_user_id and uc.card_id = p_card_id and gs.id = true
  ), 0);
$$;

-- Revisa y normaliza las cartas puestas: suma por carta, comprueba que existan, estén activas, no
-- sean legendarias y que al jugador le sobren esas copias, y (si se pide) que el total esté en el
-- rango. Devuelve [{card_id, quantity, rarity, name, variant_of}] o lanza un error en español.
-- Con p_lock bloquea las filas de user_cards implicadas (en orden, para no cruzarse con otro).
create or replace function public.forge_validate_inputs(
  p_user_id uuid,
  p_inputs jsonb,
  p_enforce_range boolean,
  p_lock boolean
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_min integer;
  v_max integer;
  v_rows jsonb;
  v_total integer;
  v_item record;
  v_card record;
  v_spare integer;
begin
  select forge_min_cards, forge_max_cards into v_min, v_max from public.game_settings where id = true;

  if p_inputs is null or jsonb_typeof(p_inputs) <> 'array' then
    raise exception 'El formato de las cartas no es válido.';
  end if;

  begin
    select coalesce(jsonb_agg(jsonb_build_object('card_id', card_id, 'quantity', qty) order by card_id), '[]'::jsonb)
      into v_rows
    from (
      select (e ->> 'card_id')::uuid as card_id, sum((e ->> 'quantity')::integer) as qty
      from jsonb_array_elements(p_inputs) e
      group by 1
    ) x;
  exception when others then
    raise exception 'El formato de las cartas no es válido.';
  end;

  if exists (select 1 from jsonb_array_elements(v_rows) e
             where (e ->> 'quantity')::integer < 1 or (e ->> 'quantity')::integer > 100) then
    raise exception 'Cada carta necesita una cantidad válida.';
  end if;

  select coalesce(sum((e ->> 'quantity')::integer), 0) into v_total from jsonb_array_elements(v_rows) e;
  if p_enforce_range and (v_total < v_min or v_total > v_max) then
    raise exception 'Elige entre % y % cartas para forjar.', v_min, v_max;
  end if;

  if p_lock then
    perform 1
    from public.user_cards
    where user_id = p_user_id
      and card_id in (select (e ->> 'card_id')::uuid from jsonb_array_elements(v_rows) e)
    order by card_id
    for update;
  end if;

  for v_item in
    select (e ->> 'card_id')::uuid as card_id, (e ->> 'quantity')::integer as qty
    from jsonb_array_elements(v_rows) e
    order by 1
  loop
    select c.id, c.name, c.rarity, c.is_active, c.variant_of into v_card
    from public.cards c where c.id = v_item.card_id;
    if not found then
      raise exception 'Una de las cartas no existe.';
    end if;
    if v_card.rarity = 'legendaria' then
      raise exception 'Las cartas legendarias no se pueden forjar.';
    end if;
    if not v_card.is_active then
      raise exception 'La carta "%" no se puede forjar.', v_card.name;
    end if;
    v_spare := public.forge_spare_copies(p_user_id, v_item.card_id);
    if v_item.qty > v_spare then
      raise exception 'No puedes usar % % de "%": solo puedes usar hasta %.',
        v_item.qty, case when v_item.qty = 1 then 'copia' else 'copias' end, v_card.name, v_spare;
    end if;
  end loop;

  return (
    select coalesce(jsonb_agg(jsonb_build_object(
             'card_id', c.id, 'quantity', (e ->> 'quantity')::integer,
             'rarity', c.rarity, 'name', c.name, 'variant_of', c.variant_of)
           order by c.id), '[]'::jsonb)
    from jsonb_array_elements(v_rows) e
    join public.cards c on c.id = (e ->> 'card_id')::uuid
  );
end;
$$;

-- Los pesos efectivos de una mezcla de cartas: {weights, has_variant, candidates, probabilities,
-- cards}. No mira quién es el jugador ni qué tiene (la usan la forja, el medidor y el simulador
-- del admin). Recibe [{card_id, quantity}].
create or replace function public.forge_compute_weights(p_inputs jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_odds jsonb;
  v_min integer;
  v_rows jsonb;
  v_n integer;
  v_extra integer;
  v_w_fail numeric;
  v_w_variant numeric;
  v_w_rare numeric;
  v_w_epic numeric;
  v_bonus_rare numeric := 0;
  v_bonus_epic numeric := 0;
  v_candidates jsonb;
  v_total numeric;
  v_has_rare_card boolean;
  v_has_epic_card boolean;
begin
  select forge_odds, forge_min_cards into v_odds, v_min from public.game_settings where id = true;

  -- Las cartas puestas, sumadas por carta: [{card_id, qty, rarity, variant_of}].
  select coalesce(jsonb_agg(jsonb_build_object(
           'card_id', c.id, 'qty', s.qty, 'rarity', c.rarity::text, 'variant_of', c.variant_of)), '[]'::jsonb)
    into v_rows
  from (
    select (e ->> 'card_id')::uuid as card_id, sum((e ->> 'quantity')::integer) as qty
    from jsonb_array_elements(p_inputs) e
    group by 1
  ) s
  join public.cards c on c.id = s.card_id;

  select coalesce(sum(i.qty), 0) into v_n
  from jsonb_to_recordset(v_rows) as i(card_id uuid, qty integer, rarity text, variant_of uuid);
  v_extra := greatest(0, v_n - v_min);

  -- Variantes posibles: activas, de una expansión activa, con su base entre las cartas puestas.
  select coalesce(jsonb_agg(jsonb_build_object('card_id', v.id, 'weight', i.qty) order by v.id), '[]'::jsonb)
    into v_candidates
  from public.cards v
  join jsonb_to_recordset(v_rows) as i(card_id uuid, qty integer, rarity text, variant_of uuid)
    on i.card_id = v.variant_of
  join public.card_sets s on s.id = v.set_id
  where v.variant_of is not null and v.is_active and s.is_active;

  -- Bonos por cada copia puesta. Una variante suma el bono de variante solo si no hay OTRA variante
  -- posible en la mezcla (y no suma el de su rareza); una carta rara o épica suma el suyo.
  select coalesce(sum(i.qty * case
           when i.variant_of is not null then
             case when exists (select 1 from jsonb_array_elements(v_candidates) cand
                               where (cand ->> 'card_id')::uuid <> i.card_id)
                  then 0 else (v_odds #>> '{per_copy,variant_no_other,rare}')::numeric end
           when i.rarity = 'rara' then (v_odds #>> '{per_copy,rare_card,rare}')::numeric
           when i.rarity = 'epica' then (v_odds #>> '{per_copy,epic_card,rare}')::numeric
           else 0 end), 0),
         coalesce(sum(i.qty * case
           when i.variant_of is not null then
             case when exists (select 1 from jsonb_array_elements(v_candidates) cand
                               where (cand ->> 'card_id')::uuid <> i.card_id)
                  then 0 else (v_odds #>> '{per_copy,variant_no_other,epic}')::numeric end
           when i.rarity = 'rara' then (v_odds #>> '{per_copy,rare_card,epic}')::numeric
           when i.rarity = 'epica' then (v_odds #>> '{per_copy,epic_card,epic}')::numeric
           else 0 end), 0)
    into v_bonus_rare, v_bonus_epic
  from jsonb_to_recordset(v_rows) as i(card_id uuid, qty integer, rarity text, variant_of uuid);

  v_w_fail := (v_odds #>> '{weights,fail}')::numeric;
  v_w_variant := case when jsonb_array_length(v_candidates) > 0 then (v_odds #>> '{weights,variant}')::numeric else 0 end;
  v_w_rare := least((v_odds #>> '{caps,rare}')::numeric,
                    (v_odds #>> '{weights,rare}')::numeric + v_bonus_rare + v_extra * (v_odds #>> '{per_extra_card,rare}')::numeric);
  v_w_epic := least((v_odds #>> '{caps,epic}')::numeric,
                    (v_odds #>> '{weights,epic}')::numeric + v_bonus_epic + v_extra * (v_odds #>> '{per_extra_card,epic}')::numeric);

  -- Una rareza sin ninguna carta visible no se puede sortear.
  select exists (select 1 from public.cards c join public.card_sets s on s.id = c.set_id
                 where c.is_active and s.is_active and c.variant_of is null and c.rarity = 'rara'),
         exists (select 1 from public.cards c join public.card_sets s on s.id = c.set_id
                 where c.is_active and s.is_active and c.variant_of is null and c.rarity = 'epica')
    into v_has_rare_card, v_has_epic_card;
  if not v_has_rare_card then v_w_rare := 0; end if;
  if not v_has_epic_card then v_w_epic := 0; end if;

  v_total := v_w_variant + v_w_rare + v_w_epic;
  -- Sin ningún resultado posible, la falla es segura (aunque su peso sea 0).
  if v_total = 0 then
    v_w_fail := greatest(v_w_fail, 1);
  end if;
  v_total := v_total + v_w_fail;

  return jsonb_build_object(
    'weights', jsonb_build_object('fail', v_w_fail, 'variant', v_w_variant, 'rare', v_w_rare, 'epic', v_w_epic),
    'probabilities', jsonb_build_object(
      'fail', round(v_w_fail / v_total, 4), 'variant', round(v_w_variant / v_total, 4),
      'rare', round(v_w_rare / v_total, 4), 'epic', round(v_w_epic / v_total, 4)),
    'has_variant', jsonb_array_length(v_candidates) > 0,
    'candidates', v_candidates,
    'cards', v_n
  );
end;
$$;

-- ============================================================================
-- PARA EL JUGADOR (usan auth.uid(); nunca reciben el usuario como dato)
-- ============================================================================

-- Las cartas que el jugador puede forjar: activas, no legendarias y con copias sobrantes.
create or replace function public.get_my_forge_cards()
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
  return coalesce((
    select jsonb_agg(
             public.weekly_card_json(x.card_id, v_uid, false) || jsonb_build_object('available', x.spare)
             order by x.rarity_order, x.name)
    from (
      select uc.card_id, c.name,
             case c.rarity when 'comun' then 1 when 'rara' then 2 when 'epica' then 3 else 4 end as rarity_order,
             public.forge_spare_copies(v_uid, uc.card_id) as spare
      from public.user_cards uc
      join public.cards c on c.id = uc.card_id
      where uc.user_id = v_uid and c.is_active and c.rarity <> 'legendaria'
    ) x
    where x.spare > 0
  ), '[]'::jsonb);
end;
$$;

-- El medidor: solo lectura y SOLO niveles (nunca porcentajes ni pesos).
create or replace function public.get_forge_preview(p_inputs jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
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
$$;

-- Forja. La primera de cada día de juego es gratis; las siguientes gastan una «forja extra».
create or replace function public.forge_cards(p_inputs jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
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
    where c.is_active and s.is_active and c.variant_of is null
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
$$;

-- ============================================================================
-- PARA EL ADMIN (solo service_role; se llaman desde Server Actions con requireAdmin())
-- ============================================================================

-- Simula p_runs forjas con esas cartas SIN tocar ningún dato (no mira qué tiene ningún jugador).
-- Devuelve cuántas veces salió cada resultado y los pesos y probabilidades efectivos.
create or replace function public.admin_forge_simulate(p_inputs jsonb, p_runs integer default 1000)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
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
$$;

-- Estadísticas de los últimos p_days días de juego.
create or replace function public.admin_forge_stats(p_days integer default 14)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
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
$$;

-- ============================================================================
-- PERMISOS DE LAS FUNCIONES: nada para PUBLIC ni anon; las del jugador a
-- authenticated (y service_role); todas las demás solo a service_role.
-- ============================================================================
revoke execute on function
  public.forge_odds_is_valid(jsonb), public.forge_spare_copies(uuid, uuid),
  public.forge_validate_inputs(uuid, jsonb, boolean, boolean), public.forge_compute_weights(jsonb),
  public.forge_cards(jsonb), public.get_forge_preview(jsonb), public.get_my_forge_cards(),
  public.admin_forge_simulate(jsonb, integer), public.admin_forge_stats(integer)
  from public, anon, authenticated;
grant execute on function
  public.forge_odds_is_valid(jsonb), public.forge_spare_copies(uuid, uuid),
  public.forge_validate_inputs(uuid, jsonb, boolean, boolean), public.forge_compute_weights(jsonb),
  public.admin_forge_simulate(jsonb, integer), public.admin_forge_stats(integer)
  to service_role;
grant execute on function
  public.forge_cards(jsonb), public.get_forge_preview(jsonb), public.get_my_forge_cards()
  to authenticated, service_role;

-- ----------------------------------------------------------------------------
-- Verificación: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  t text;
  f text;
  v_abierta text;
  v_internas text[] := array[
    'public.forge_odds_is_valid(jsonb)', 'public.forge_spare_copies(uuid, uuid)',
    'public.forge_validate_inputs(uuid, jsonb, boolean, boolean)', 'public.forge_compute_weights(jsonb)',
    'public.admin_forge_simulate(jsonb, integer)', 'public.admin_forge_stats(integer)'
  ];
  v_jugador text[] := array['public.forge_cards(jsonb)', 'public.get_forge_preview(jsonb)', 'public.get_my_forge_cards()'];
begin
  foreach t in array array['forge_runs', 'forge_consolation_values'] loop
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
    and p.proname in ('forge_odds_is_valid', 'forge_spare_copies', 'forge_validate_inputs', 'forge_compute_weights',
                      'forge_cards', 'get_forge_preview', 'get_my_forge_cards', 'admin_forge_simulate', 'admin_forge_stats')
    and (not p.prosecdef and p.proname <> 'forge_odds_is_valid'
         or exists (select 1 from aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
                    where a.grantee = 0 and a.privilege_type = 'EXECUTE'));
  if v_abierta is not null then
    raise exception 'Funciones con EXECUTE para PUBLIC o sin SECURITY DEFINER: %. Se deshace todo.', v_abierta;
  end if;

  if (select (forge_min_cards, forge_max_cards, forge_keep_copies)::text from public.game_settings where id = true) <> '(3,6,1)' then
    raise exception 'Los ajustes de la forja no quedaron con sus valores por defecto. Se deshace todo.';
  end if;
  if (select count(*) from public.forge_consolation_values) <> 4
     or (select string_agg(rarity || ':' || coins, ',' order by rarity) from public.forge_consolation_values)
        <> 'comun:1,epica:8,legendaria:0,rara:3' then
    raise exception 'Los valores de consuelo no quedaron como deben. Se deshace todo.';
  end if;

  foreach f in array array[
    'update public.game_settings set forge_min_cards = 0',
    'update public.game_settings set forge_max_cards = 21',
    'update public.game_settings set forge_min_cards = 7',
    'update public.game_settings set forge_keep_copies = 11',
    'update public.game_settings set forge_odds = ''[]''::jsonb',
    'update public.game_settings set forge_odds = jsonb_set(forge_odds, ''{weights,fail}'', ''-1'')',
    'update public.game_settings set forge_odds = jsonb_set(forge_odds, ''{levels,rare,medias}'', ''99'')',
    'update public.game_settings set forge_odds = forge_odds - ''caps''',
    'insert into public.forge_consolation_values (rarity, coins) values (''mitica'', 1)',
    'update public.forge_consolation_values set coins = -1 where rarity = ''comun'''
  ] loop
    begin
      execute f;
      raise exception 'Se aceptó un valor inválido (%). Se deshace todo.', f;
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
