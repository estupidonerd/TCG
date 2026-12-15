-- ============================================================================
-- TEMPORADAS (parte 1 de 2: base de datos). Un ranking PRIVADO de monedas generadas: el jugador
-- nunca ve posiciones, nombres ni totales de otros; solo su total, un «ritmo» y, con suficientes
-- jugadores, una franja («estás en el top 10 %»). La interfaz (jugador y admin) va en la parte 2.
--
-- Una temporada es un rango de fechas [starts_at, ends_at). ends_at nulo = temporada abierta (modo
-- «ritmo»: sin fecha de fin todavía); con fecha de fin es modo «temporada». Las temporadas no se
-- solapan (restricción de exclusión, con un ends_at nulo tratado como infinito: así solo puede haber
-- una abierta y es siempre la última). Al ponerle fecha de fin a la abierta se crea la siguiente, que
-- empieza justo en ese instante y queda abierta.
--
--   Tablas (RLS activado en todas):
--     seasons              la temporada (nombre, portada, fechas, premio y anuncio).
--     season_user_totals   lo que lleva cada jugador (total, desempate, exclusión, puesto y franja finales).
--     season_winners       los ganadores anunciados (copia del nombre en ese momento y la carta entregada).
--     season_prize_seen    el jugador ya vio el premio (versión vista).
--     season_end_seen      el jugador ya vio la ventana de fin de temporada.
--   game_settings: season_min_players_for_bands (30), season_band_thresholds ([1, 5, 10, 25, 50]),
--     season_warning_days (30), season_chest_image_url (el cofre genérico) y season_announcement_days (7).
--
--   Cambio mínimo y aditivo en grant_coins: si el motivo cuenta para la temporada, el monto es positivo
--   y hay una temporada abierta que contiene game_now(), suma a season_user_totals en la misma
--   transacción. Nada más de la función cambia (ni su firma). La definición anterior está en
--   supabase/rollback/temporadas_rollback.sql.
--
--   Para el jugador (EXECUTE a authenticated; usan auth.uid()):
--     get_my_season_progress(), mark_season_prize_seen(uuid), mark_season_end_seen(uuid),
--     get_my_past_seasons()
--   Para el admin (EXECUTE solo service_role; se llaman desde Server Actions con requireAdmin()):
--     admin_create_season, admin_update_season, admin_set_season_end, admin_season_leaderboard,
--     admin_set_season_exclusion, admin_close_season, admin_preview_winners, admin_announce_season,
--     admin_season_warnings, admin_rebuild_season_totals
--   Internas (EXECUTE solo service_role): season_band_list, season_band, season_ranking,
--     draw_default_season_prize_card. Y season_is_announced(uuid), con EXECUTE también para
--     authenticated: la usa la política de lectura de season_winners (los jugadores no leen seasons).
--
-- Decisiones (ver el informe): season_winners.user_id es parte de la clave primaria, así que va con
-- ON DELETE CASCADE (si un ganador borra su cuenta, su fila sale del anuncio). grant_coins y
-- grant_cards_to_user: este último no tiene clave de idempotencia; que anunciar dos veces no duplique
-- el premio lo garantiza el bloqueo de la fila de la temporada y el rechazo de un segundo anuncio.
--
-- Hora: game_now() y game_day() (reloj de pruebas), nunca now().
-- Rollback: supabase/rollback/temporadas_rollback.sql
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase (primero en Pruebas).
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- game_settings
-- ----------------------------------------------------------------------------
alter table public.game_settings
  add column season_min_players_for_bands integer not null default 30
    constraint game_settings_season_min_players_min check (season_min_players_for_bands >= 1),
  add column season_band_thresholds jsonb not null default '[1, 5, 10, 25, 50]'::jsonb
    constraint game_settings_season_bands_shape check (
      jsonb_typeof(season_band_thresholds) = 'array' and jsonb_array_length(season_band_thresholds) between 1 and 10),
  add column season_warning_days integer not null default 30
    constraint game_settings_season_warning_days_min check (season_warning_days >= 0),
  add column season_chest_image_url text,
  add column season_announcement_days integer not null default 7
    constraint game_settings_season_announcement_days_min check (season_announcement_days >= 1);

comment on column public.game_settings.season_min_players_for_bands is
  'Cuántos jugadores con monedas tiene que haber en la temporada para mostrar la franja de cada jugador.';
comment on column public.game_settings.season_band_thresholds is
  'Las franjas, en porcentaje del ranking: [1, 5, 10, 25, 50] = top 1 %, 5 %, 10 %, 25 % y 50 %.';
comment on column public.game_settings.season_warning_days is
  'Con cuántos días de antelación el admin recibe el aviso rojo de una temporada que termina sin premio configurado.';
comment on column public.game_settings.season_chest_image_url is 'Imagen del cofre genérico (el premio todavía sin revelar).';
comment on column public.game_settings.season_announcement_days is 'Cuántos días se muestra el anuncio de ganadores en la subpestaña.';

-- ----------------------------------------------------------------------------
-- Tablas
-- ----------------------------------------------------------------------------
create table public.seasons (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(btrim(name)) between 1 and 80),
  cover_url text,
  starts_at timestamptz not null,
  -- Nulo = temporada abierta (todavía sin fecha de fin).
  ends_at timestamptz,
  closed_at timestamptz,
  announced_at timestamptz,
  -- Nulo hasta que se configura el premio; con valor, 1 o más.
  winners_count integer check (winners_count is null or winners_count >= 1),
  prize_text text check (prize_text is null or char_length(prize_text) <= 1000),
  prize_image_url text,
  -- El instante en que quedaron configurados prize_text y winners_count: desde ahí el premio está revelado.
  prize_set_at timestamptz,
  -- Sube en 1 cada vez que cambian la imagen o el texto del premio ya configurado.
  prize_version integer not null default 0 check (prize_version >= 0),
  announcement_text text check (announcement_text is null or char_length(announcement_text) <= 2000),
  created_at timestamptz not null default public.game_now(),
  constraint seasons_dates_order check (ends_at is null or ends_at > starts_at),
  constraint seasons_closed_needs_end check (closed_at is null or ends_at is not null),
  constraint seasons_announced_needs_closed check (announced_at is null or closed_at is not null),
  constraint seasons_prize_set_consistent check (
    (prize_set_at is null and prize_version = 0)
    or (prize_set_at is not null and prize_version >= 1
        and prize_text is not null and char_length(btrim(prize_text)) >= 1 and winners_count >= 1)),
  -- Sin solapes (un ends_at nulo es infinito): solo puede haber una abierta y es la última.
  constraint seasons_no_overlap exclude using gist (
    (tstzrange(starts_at, coalesce(ends_at, 'infinity'::timestamptz), '[)')) with &&)
);

comment on table public.seasons is 'Temporadas del ranking privado de monedas. Los jugadores no la leen directo: get_my_season_progress.';

create table public.season_user_totals (
  season_id uuid not null references public.seasons (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  total integer not null default 0 check (total >= 0),
  last_earned_at timestamptz,
  excluded boolean not null default false,
  excluded_reason text,
  final_rank integer check (final_rank is null or final_rank >= 1),
  -- El corte de la franja final como texto («10» = top 10 %); nulo si no hubo franja.
  final_band text,
  primary key (season_id, user_id)
);

comment on table public.season_user_totals is 'Lo que lleva cada jugador en cada temporada. Los jugadores no la leen directo.';

create index idx_season_totals_ranking on public.season_user_totals (season_id, total desc, last_earned_at asc);
create index idx_season_totals_user on public.season_user_totals (user_id);

create table public.season_winners (
  season_id uuid not null references public.seasons (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  rank integer not null check (rank >= 1),
  total integer not null check (total >= 0),
  display_name_snapshot text not null,
  -- La carta entregada con el premio por defecto (nula con un premio personalizado).
  prize_card_id uuid references public.cards (id) on delete set null,
  primary key (season_id, user_id),
  constraint season_winners_rank_unique unique (season_id, rank)
);

comment on table public.season_winners is 'Ganadores anunciados de cada temporada (con el nombre tal como estaba al anunciar).';

create table public.season_prize_seen (
  season_id uuid not null references public.seasons (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  version_seen integer not null check (version_seen >= 0),
  seen_at timestamptz not null default public.game_now(),
  primary key (season_id, user_id)
);

create table public.season_end_seen (
  season_id uuid not null references public.seasons (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  seen_at timestamptz not null default public.game_now(),
  primary key (season_id, user_id)
);

-- ----------------------------------------------------------------------------
-- RLS + GRANTS. service_role todo. Los jugadores no leen nada directo salvo los ganadores ya anunciados.
-- ----------------------------------------------------------------------------
alter table public.seasons enable row level security;
alter table public.season_user_totals enable row level security;
alter table public.season_winners enable row level security;
alter table public.season_prize_seen enable row level security;
alter table public.season_end_seen enable row level security;

revoke all on table public.seasons, public.season_user_totals, public.season_winners,
  public.season_prize_seen, public.season_end_seen from public, anon, authenticated;
grant all on table public.seasons, public.season_user_totals, public.season_winners,
  public.season_prize_seen, public.season_end_seen to service_role;
grant select on table public.season_winners to authenticated;

-- ¿La temporada ya se anunció? La usa la política de lectura de season_winners: los jugadores no tienen
-- SELECT en seasons, así que la política no puede consultarla directamente.
create or replace function public.season_is_announced(p_season_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (select 1 from public.seasons where id = p_season_id and announced_at is not null);
$$;

create policy season_winners_select_announced
  on public.season_winners for select
  to authenticated
  using (public.season_is_announced(season_id));

-- ============================================================================
-- grant_coins: CAMBIO MÍNIMO Y ADITIVO. Es la misma función de 20261006000000_coins_base; lo único nuevo
-- es el bloque «Temporada» después de insertar el movimiento. Misma firma, mismos permisos.
-- ============================================================================
create or replace function public.grant_coins(
  p_user_id uuid,
  p_amount integer,
  p_reason text,
  p_ref_type text default null,
  p_ref_id text default null,
  p_idem_key text default null
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_balance integer;
  v_season_id uuid;
begin
  if p_amount is null or p_amount <= 0 or p_amount > 100000000 then
    raise exception 'monto_invalido';
  end if;
  if p_user_id is null or not exists (select 1 from auth.users where id = p_user_id) then
    raise exception 'usuario_inexistente';
  end if;
  if not exists (select 1 from public.coin_reasons where reason = p_reason) then
    raise exception 'motivo_invalido';
  end if;

  -- La fila del saldo se crea si no existe y se bloquea: dos operaciones del mismo
  -- jugador se hacen una detrás de la otra (la idempotencia y el saldo quedan a salvo).
  insert into public.user_wallets (user_id) values (p_user_id) on conflict (user_id) do nothing;
  select balance into v_balance from public.user_wallets where user_id = p_user_id for update;

  if p_idem_key is not null
     and exists (select 1 from public.coin_ledger where user_id = p_user_id and idem_key = p_idem_key) then
    return v_balance;
  end if;

  insert into public.coin_ledger (user_id, amount, reason, ref_type, ref_id, idem_key)
  values (p_user_id, p_amount, p_reason, p_ref_type, p_ref_id, p_idem_key);

  -- Temporada: si el motivo cuenta para la temporada y hay una temporada abierta que contiene game_now(),
  -- suma al total del jugador (y marca cuándo fue lo último que ganó, para desempatar). Misma transacción.
  if exists (select 1 from public.coin_reasons where reason = p_reason and counts_for_season) then
    select id into v_season_id
    from public.seasons
    where starts_at <= public.game_now()
      and (ends_at is null or ends_at > public.game_now())
      and closed_at is null
    limit 1;
    if v_season_id is not null then
      insert into public.season_user_totals (season_id, user_id, total, last_earned_at)
      values (v_season_id, p_user_id, p_amount, public.game_now())
      on conflict (season_id, user_id) do update
        set total = public.season_user_totals.total + excluded.total,
            last_earned_at = public.game_now();
    end if;
  end if;

  update public.user_wallets
  set balance = balance + p_amount, updated_at = public.game_now()
  where user_id = p_user_id
  returning balance into v_balance;

  return v_balance;
end;
$$;

-- ============================================================================
-- FUNCIONES INTERNAS
-- ============================================================================

-- Las franjas configuradas (porcentajes de 1 a 100, sin repetir, de menor a mayor). Ignora lo que no sea un número.
create or replace function public.season_band_list()
returns integer[]
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(array_agg(distinct v order by v), array[]::integer[])
  from (
    select e::numeric::integer as v
    from public.game_settings gs, jsonb_array_elements_text(gs.season_band_thresholds) e
    where gs.id = true and e ~ '^[0-9]{1,3}$'
  ) q
  where v between 1 and 100;
$$;

-- La franja (el corte más pequeño que lo contiene) de la posición p_pos entre p_n participantes, o nulo.
-- Está en la franja t si p_pos <= p_n × t / 100.
create or replace function public.season_band(p_n integer, p_pos integer)
returns integer
language sql
stable
security definer
set search_path = public
as $$
  select min(t) from unnest(public.season_band_list()) t where p_pos <= floor(p_n * t / 100.0);
$$;

-- El ranking de una temporada: solo los que tienen monedas y no están excluidos ni baneados. Se ordena por
-- total (de mayor a menor) y, si empatan, gana el que llegó antes (last_earned_at menor); al final el id para
-- que el orden sea siempre el mismo.
create or replace function public.season_ranking(p_season_id uuid)
returns table (user_id uuid, total integer, last_earned_at timestamptz, pos integer)
language sql
stable
security definer
set search_path = public
as $$
  select t.user_id, t.total, t.last_earned_at,
         (row_number() over (order by t.total desc, t.last_earned_at asc nulls last, t.user_id))::integer
  from public.season_user_totals t
  where t.season_id = p_season_id and t.total > 0 and not t.excluded and not public.is_banned(t.user_id);
$$;

-- Elige una carta al azar del grupo del premio por defecto. Grupos:
--   'legendaria'  rareza legendaria (nunca una que sea la legendaria de un ciclo actual o futuro de la tienda)
--   'alta'        épicas, variantes y cartas secretas (hasta que exista la regla de las secretas, son las variantes)
--   'rara'        rareza rara, sin variantes
-- Solo cartas activas de una expansión activa. Evita las de p_exclude_ids (las ya sorteadas a otros
-- ganadores del mismo grupo) si todavía quedan otras. Devuelve nulo si el grupo no tiene ninguna.
create or replace function public.draw_default_season_prize_card(p_user_id uuid, p_group text, p_exclude_ids uuid[])
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_card uuid;
  v_exclude uuid[] := coalesce(p_exclude_ids, '{}');
begin
  if p_group not in ('legendaria', 'alta', 'rara') then
    raise exception 'El grupo del premio no es válido.';
  end if;

  for i in 1..2 loop
    select c.id into v_card
    from public.cards c
    join public.card_sets s on s.id = c.set_id
    where c.is_active and s.is_active
      and (
        (p_group = 'legendaria' and c.rarity = 'legendaria'
          and not exists (
            select 1 from public.shop_items si
            where si.kind = 'legendary' and si.active and si.ref_id = c.id
              and (si.ends_at is null or si.ends_at > public.game_now())))
        or (p_group = 'alta' and c.rarity <> 'legendaria' and (c.rarity = 'epica' or c.variant_of is not null))
        or (p_group = 'rara' and c.rarity = 'rara' and c.variant_of is null)
      )
      -- La primera vuelta evita las ya sorteadas; la segunda (si no quedó ninguna) las permite.
      and (i = 2 or c.id <> all (v_exclude))
    order by random()
    limit 1;
    exit when v_card is not null;
  end loop;

  return v_card;
end;
$$;

-- ============================================================================
-- PARA EL JUGADOR (usan auth.uid(); nunca devuelven posiciones, nombres ni totales de otros, salvo los
-- ganadores ya anunciados)
-- ============================================================================

-- Todo lo que la subpestaña necesita del jugador: la temporada actual, su total y su ritmo, su franja, el
-- premio, el anuncio de la temporada anterior y la ventana de fin.
create or replace function public.get_my_season_progress()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_now timestamptz := public.game_now();
  v_today date := public.game_day(v_now);
  v_gs public.game_settings;
  s public.seasons;
  p public.seasons;
  v_total integer := 0;
  v_per_day integer;
  v_start_day date;
  v_days integer;
  v_wed integer;
  v_max_to_date integer;
  v_max_total integer;
  v_n integer := 0;
  v_pos integer;
  v_band integer;
  v_next integer;
  v_cut integer;
  v_cut_total integer;
  v_to_next integer;
  v_reason text;
  v_me jsonb;
  v_season jsonb;
  v_prize jsonb;
  v_previous jsonb := null;
  v_seconds_left integer;
  v_is_participant boolean;
  v_seen_version integer;
  v_winners jsonb;
  v_my_winner public.season_winners;
  v_my_total integer;
  v_my_band text;
  v_announced_recent boolean;
  v_end_window boolean;
begin
  if v_uid is null then
    raise exception 'Necesitas iniciar sesión.';
  end if;
  select * into v_gs from public.game_settings where id = true;
  v_per_day := v_gs.daily_question_count * v_gs.daily_coins_per_correct + v_gs.daily_perfect_bonus;

  -- La temporada actual: la que contiene game_now().
  select * into s from public.seasons
  where starts_at <= v_now and (ends_at is null or ends_at > v_now)
  order by starts_at desc limit 1;

  if s.id is not null then
    select coalesce((select total from public.season_user_totals where season_id = s.id and user_id = v_uid), 0) into v_total;
    v_start_day := public.game_day(s.starts_at);
    v_days := greatest(1, v_today - v_start_day + 1);
    select count(*)::integer into v_wed
    from generate_series(v_start_day, v_today, interval '1 day') g where extract(isodow from g) = 3;
    v_max_to_date := v_days * v_per_day + v_gs.weekly_streak_bonus_credits * v_wed;

    if s.ends_at is not null then
      v_seconds_left := greatest(0, floor(extract(epoch from (s.ends_at - v_now)))::integer);
      v_days := greatest(1, public.game_day(s.ends_at - interval '1 microsecond') - v_start_day + 1);
      select count(*)::integer into v_wed
      from generate_series(v_start_day, public.game_day(s.ends_at - interval '1 microsecond'), interval '1 day') g
      where extract(isodow from g) = 3;
      v_max_total := v_days * v_per_day + v_gs.weekly_streak_bonus_credits * v_wed;
    end if;

    -- Franja: solo con suficientes jugadores con monedas y si el jugador está en el ranking.
    select count(*)::integer into v_n from public.season_ranking(s.id);
    select r.pos into v_pos from public.season_ranking(s.id) r where r.user_id = v_uid;
    v_is_participant := v_pos is not null;
    if v_n < v_gs.season_min_players_for_bands then
      v_reason := 'pocos_jugadores';
    elsif v_total = 0 then
      v_reason := 'sin_monedas';
    elsif not v_is_participant then
      v_reason := 'sin_franja';
    else
      v_band := public.season_band(v_n, v_pos);
      if v_band is null then
        v_reason := 'sin_franja';
      else
        -- Cuántas monedas le faltan para la franja mejor: el total del que está justo en ese corte, menos el suyo, más 1.
        select max(t) into v_next from unnest(public.season_band_list()) t
        where t < v_band and floor(v_n * t / 100.0) >= 1;
        if v_next is not null then
          v_cut := floor(v_n * v_next / 100.0)::integer;
          select r.total into v_cut_total from public.season_ranking(s.id) r where r.pos = v_cut;
          v_to_next := greatest(1, v_cut_total - v_total + 1);
        end if;
      end if;
    end if;

    v_me := jsonb_build_object(
      'total', v_total,
      'max_to_date', v_max_to_date,
      'below_pace', greatest(0, v_max_to_date - v_total),
      'band', jsonb_build_object(
        'threshold', v_band,
        'reason', case when v_band is null then v_reason end,
        'coins_to_next_band', v_to_next,
        'next_band', v_next
      )
    ) || case when s.ends_at is not null then jsonb_build_object('max_total', v_max_total) else '{}'::jsonb end;

    v_season := jsonb_build_object(
      'id', s.id, 'name', s.name, 'cover_url', s.cover_url, 'starts_at', s.starts_at, 'ends_at', s.ends_at,
      'days_left', case when s.ends_at is null then null else ceil(v_seconds_left / 86400.0)::integer end,
      'seconds_left', v_seconds_left,
      'status', 'activa',
      'mode', case when s.ends_at is null then 'ritmo' else 'temporada' end
    );

    -- Premio: revelado (configurado) o el cofre genérico.
    if s.prize_set_at is not null then
      select version_seen into v_seen_version from public.season_prize_seen where season_id = s.id and user_id = v_uid;
      v_prize := jsonb_build_object(
        'configured', true, 'image_url', s.prize_image_url, 'text', s.prize_text, 'winners_count', s.winners_count,
        'seen', coalesce(v_seen_version = s.prize_version, false));
    else
      v_prize := jsonb_build_object('configured', false, 'chest_image_url', v_gs.season_chest_image_url);
    end if;
  end if;

  -- La temporada anterior: la última que terminó.
  select * into p from public.seasons where ends_at is not null and ends_at <= v_now order by ends_at desc limit 1;
  if p.id is not null then
    v_announced_recent := p.announced_at is not null
      and p.announced_at > v_now - make_interval(days => v_gs.season_announcement_days);
    select coalesce(total, 0), final_band into v_my_total, v_my_band
    from public.season_user_totals where season_id = p.id and user_id = v_uid;
    v_my_total := coalesce(v_my_total, 0);
    v_end_window := p.announced_at is not null and v_my_total > 0
      and not exists (select 1 from public.season_end_seen where season_id = p.id and user_id = v_uid);

    v_previous := jsonb_build_object(
      'id', p.id, 'name', p.name, 'cover_url', p.cover_url, 'ended_at', p.ends_at,
      'announced', p.announced_at is not null,
      'my_final', jsonb_build_object('total', v_my_total, 'band', v_my_band),
      'end_window', coalesce(v_end_window, false)
    );
    if v_announced_recent then
      select coalesce(jsonb_agg(jsonb_build_object('rank', w.rank, 'display_name', w.display_name_snapshot) order by w.rank), '[]'::jsonb)
        into v_winners from public.season_winners w where w.season_id = p.id;
      select * into v_my_winner from public.season_winners where season_id = p.id and user_id = v_uid;
      v_previous := v_previous || jsonb_build_object('announcement', jsonb_build_object(
        'text', p.announcement_text,
        'announced_at', p.announced_at,
        'winners', v_winners,
        'is_winner', v_my_winner.user_id is not null,
        'my_prize_card', case when v_my_winner.prize_card_id is not null
                              then public.weekly_card_json(v_my_winner.prize_card_id, v_uid, false) end));
    end if;
  end if;

  return jsonb_build_object(
    'season', v_season,
    'me', v_me,
    'prize', v_prize,
    'previous', v_previous,
    -- Para la tercera pantalla de la ventana de fin: la temporada que sigue (la actual).
    'next', case when s.id is null then null else jsonb_build_object(
      'name', s.name, 'cover_url', s.cover_url, 'starts_at', s.starts_at,
      'prize_configured', s.prize_set_at is not null,
      'prize_image_url', case when s.prize_set_at is not null then s.prize_image_url end,
      'prize_text', case when s.prize_set_at is not null then s.prize_text end,
      'chest_image_url', case when s.prize_set_at is null then v_gs.season_chest_image_url end) end
  );
end;
$$;

-- El jugador vio el premio de la temporada (en la versión que hay ahora).
create or replace function public.mark_season_prize_seen(p_season_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_version integer;
begin
  if v_uid is null then
    raise exception 'Necesitas iniciar sesión.';
  end if;
  select prize_version into v_version from public.seasons where id = p_season_id and prize_set_at is not null;
  if not found then
    raise exception 'Esa temporada no tiene un premio para ver.';
  end if;
  insert into public.season_prize_seen (season_id, user_id, version_seen, seen_at)
  values (p_season_id, v_uid, v_version, public.game_now())
  on conflict (season_id, user_id) do update set version_seen = excluded.version_seen, seen_at = excluded.seen_at;
end;
$$;

-- El jugador vio la ventana de fin de temporada.
create or replace function public.mark_season_end_seen(p_season_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'Necesitas iniciar sesión.';
  end if;
  if not exists (select 1 from public.seasons where id = p_season_id and announced_at is not null) then
    raise exception 'Esa temporada todavía no se anunció.';
  end if;
  insert into public.season_end_seen (season_id, user_id, seen_at)
  values (p_season_id, v_uid, public.game_now())
  on conflict (season_id, user_id) do nothing;
end;
$$;

-- Las temporadas cerradas con el total final del jugador y su franja final (nunca otros jugadores).
create or replace function public.get_my_past_seasons()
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
    select jsonb_agg(jsonb_build_object(
             'id', s.id, 'name', s.name, 'cover_url', s.cover_url, 'starts_at', s.starts_at, 'ends_at', s.ends_at,
             'total', coalesce(t.total, 0), 'band', t.final_band)
           order by s.ends_at desc)
    from public.seasons s
    left join public.season_user_totals t on t.season_id = s.id and t.user_id = v_uid
    where s.closed_at is not null
  ), '[]'::jsonb);
end;
$$;

-- ============================================================================
-- PARA EL ADMIN (solo service_role; se llaman desde Server Actions con requireAdmin())
-- ============================================================================

-- Crea una temporada (con fecha de fin o abierta). Con fecha de fin, el nombre de la siguiente es
-- obligatorio y se crea también (empieza justo en p_ends_at, abierta), todo en una transacción.
create or replace function public.admin_create_season(
  p_name text,
  p_cover_url text,
  p_starts_at timestamptz,
  p_ends_at timestamptz,
  p_next_name text,
  p_next_cover_url text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_start timestamptz := coalesce(p_starts_at, public.game_now());
  v_season public.seasons;
  v_next public.seasons;
begin
  if p_name is null or char_length(btrim(p_name)) not between 1 and 80 then
    raise exception 'El nombre es obligatorio y puede tener hasta 80 letras.';
  end if;
  if exists (select 1 from public.seasons where ends_at is null) then
    raise exception 'Hay una temporada abierta: ponle fecha de fin para programar la siguiente.';
  end if;
  if p_ends_at is not null then
    if p_ends_at <= v_start then
      raise exception 'La fecha de fin tiene que ser posterior a la de inicio.';
    end if;
    if p_next_name is null or char_length(btrim(p_next_name)) not between 1 and 80 then
      raise exception 'Con fecha de fin, el nombre de la temporada siguiente es obligatorio.';
    end if;
  end if;

  begin
    insert into public.seasons (name, cover_url, starts_at, ends_at)
    values (btrim(p_name), nullif(btrim(p_cover_url), ''), v_start, p_ends_at)
    returning * into v_season;
    if p_ends_at is not null then
      insert into public.seasons (name, cover_url, starts_at, ends_at)
      values (btrim(p_next_name), nullif(btrim(p_next_cover_url), ''), p_ends_at, null)
      returning * into v_next;
    end if;
  exception when exclusion_violation then
    raise exception 'Las fechas se solapan con otra temporada.';
  end;

  return jsonb_build_object('season', to_jsonb(v_season), 'next', case when v_next.id is not null then to_jsonb(v_next) end);
end;
$$;

-- Edita el nombre, la portada y el premio. p_name nulo = no cambia; la portada se guarda tal cual (nulo = sin
-- portada); el premio: al quedar configurado (texto y 1 o más ganadores) por primera vez, prize_set_at = ahora y
-- prize_version = 1; si después cambian el texto o la imagen, prize_version sube en 1; winners_count solo puede subir
-- y el premio ya configurado no se puede quitar. No cambia ends_at (eso es admin_set_season_end).
create or replace function public.admin_update_season(
  p_season_id uuid,
  p_name text,
  p_cover_url text,
  p_prize_text text,
  p_prize_image_url text,
  p_winners_count integer
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  s public.seasons;
  v_text text := nullif(btrim(coalesce(p_prize_text, '')), '');
  v_image text := nullif(btrim(coalesce(p_prize_image_url, '')), '');
  v_row public.seasons;
begin
  select * into s from public.seasons where id = p_season_id for update;
  if not found then
    raise exception 'Esa temporada no existe.';
  end if;
  if p_name is not null and char_length(btrim(p_name)) not between 1 and 80 then
    raise exception 'El nombre es obligatorio y puede tener hasta 80 letras.';
  end if;
  if p_winners_count is not null and p_winners_count < 1 then
    raise exception 'La cantidad de ganadores tiene que ser 1 o más.';
  end if;
  if v_text is not null and char_length(v_text) > 1000 then
    raise exception 'El texto del premio puede tener hasta 1000 letras.';
  end if;

  if s.prize_set_at is not null then
    -- Premio ya configurado: no se quita, los ganadores solo suben.
    if v_text is null or p_winners_count is null then
      raise exception 'El premio ya configurado no se puede quitar.';
    end if;
    if p_winners_count < s.winners_count then
      raise exception 'La cantidad de ganadores solo puede subir (ahora es %).', s.winners_count;
    end if;
    update public.seasons
    set name = coalesce(btrim(p_name), name),
        cover_url = nullif(btrim(coalesce(p_cover_url, '')), ''),
        prize_text = v_text,
        prize_image_url = v_image,
        winners_count = p_winners_count,
        prize_version = prize_version + case when v_text is distinct from s.prize_text
                                              or v_image is distinct from s.prize_image_url then 1 else 0 end
    where id = p_season_id
    returning * into v_row;
  else
    update public.seasons
    set name = coalesce(btrim(p_name), name),
        cover_url = nullif(btrim(coalesce(p_cover_url, '')), ''),
        prize_text = v_text,
        prize_image_url = v_image,
        winners_count = p_winners_count,
        prize_set_at = case when v_text is not null and p_winners_count >= 1 then public.game_now() end,
        prize_version = case when v_text is not null and p_winners_count >= 1 then 1 else 0 end
    where id = p_season_id
    returning * into v_row;
  end if;
  return to_jsonb(v_row);
end;
$$;

-- Pone o mueve la fecha de fin (igual o posterior a game_now() y posterior al inicio). Si la temporada todavía
-- no tiene siguiente, p_next_name es obligatorio y la crea (empieza en p_ends_at, abierta, sin premio); si ya la
-- tiene, solo mueve su inicio. Se puede mover o adelantar mientras ends_at no haya pasado.
create or replace function public.admin_set_season_end(
  p_season_id uuid,
  p_ends_at timestamptz,
  p_next_name text,
  p_next_cover_url text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  s public.seasons;
  nx public.seasons;
  v_now timestamptz := public.game_now();
begin
  select * into s from public.seasons where id = p_season_id for update;
  if not found then
    raise exception 'Esa temporada no existe.';
  end if;
  if s.ends_at is not null and s.ends_at <= v_now then
    raise exception 'Esa temporada ya terminó: su fecha de fin no se puede mover.';
  end if;
  if p_ends_at is null or p_ends_at < v_now then
    raise exception 'La fecha de fin tiene que ser desde ahora en adelante.';
  end if;
  if p_ends_at <= s.starts_at then
    raise exception 'La fecha de fin tiene que ser posterior a la de inicio.';
  end if;

  -- La siguiente: la que empieza donde termina esta (o, si esta era abierta, no hay).
  select * into nx from public.seasons
  where id <> s.id and starts_at >= s.starts_at
  order by starts_at limit 1
  for update;

  if nx.id is null then
    if p_next_name is null or char_length(btrim(p_next_name)) not between 1 and 80 then
      raise exception 'Con fecha de fin, el nombre de la temporada siguiente es obligatorio.';
    end if;
  elsif nx.ends_at is not null and p_ends_at >= nx.ends_at then
    raise exception 'La fecha de fin no puede alcanzar el fin de la temporada siguiente.';
  end if;

  begin
    if nx.id is null then
      update public.seasons set ends_at = p_ends_at where id = s.id;
      insert into public.seasons (name, cover_url, starts_at, ends_at)
      values (btrim(p_next_name), nullif(btrim(p_next_cover_url), ''), p_ends_at, null)
      returning * into nx;
    elsif p_ends_at < coalesce(s.ends_at, 'infinity'::timestamptz) then
      -- Se adelanta: primero esta, luego el inicio de la siguiente.
      update public.seasons set ends_at = p_ends_at where id = s.id;
      update public.seasons set starts_at = p_ends_at where id = nx.id returning * into nx;
    else
      -- Se atrasa: primero el inicio de la siguiente, luego esta.
      update public.seasons set starts_at = p_ends_at where id = nx.id returning * into nx;
      update public.seasons set ends_at = p_ends_at where id = s.id;
    end if;
  exception when exclusion_violation then
    raise exception 'Las fechas se solapan con otra temporada.';
  end;

  select * into s from public.seasons where id = s.id;
  return jsonb_build_object('season', to_jsonb(s), 'next', to_jsonb(nx));
end;
$$;

-- La lista privada del admin: posición (solo de los que cuentan), correo, nombre, total y desempate.
create or replace function public.admin_season_leaderboard(p_season_id uuid, p_limit integer default 100)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if p_limit is null or p_limit < 1 or p_limit > 1000 then
    raise exception 'Se pueden pedir de 1 a 1000 filas.';
  end if;
  return coalesce((
    select jsonb_agg(q.row_json order by q.ord) from (
      select row_number() over (order by t.total desc, t.last_earned_at asc nulls last, t.user_id) as ord,
             jsonb_build_object(
               'position', r.pos,
               'user_id', t.user_id,
               'email', u.email,
               'display_name', coalesce(p.display_name, p.player_code),
               'total', t.total,
               'last_earned_at', t.last_earned_at,
               'excluded', t.excluded,
               'excluded_reason', t.excluded_reason,
               'banned', public.is_banned(t.user_id)) as row_json
      from public.season_user_totals t
      join auth.users u on u.id = t.user_id
      left join public.profiles p on p.id = t.user_id
      left join public.season_ranking(p_season_id) r on r.user_id = t.user_id
      where t.season_id = p_season_id
      order by t.total desc, t.last_earned_at asc nulls last, t.user_id
      limit p_limit
    ) q
  ), '[]'::jsonb);
end;
$$;

-- Excluye (o vuelve a incluir) a un jugador del ranking de una temporada (no se puede en una cerrada).
create or replace function public.admin_set_season_exclusion(
  p_season_id uuid,
  p_user_id uuid,
  p_excluded boolean,
  p_reason text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  s public.seasons;
begin
  select * into s from public.seasons where id = p_season_id for update;
  if not found then
    raise exception 'Esa temporada no existe.';
  end if;
  if s.closed_at is not null then
    raise exception 'Esa temporada ya está cerrada: no se puede cambiar el ranking.';
  end if;
  if p_user_id is null or not exists (select 1 from auth.users where id = p_user_id) then
    raise exception 'Ese jugador no existe.';
  end if;
  insert into public.season_user_totals (season_id, user_id, total, excluded, excluded_reason)
  values (p_season_id, p_user_id, 0, coalesce(p_excluded, false),
          case when coalesce(p_excluded, false) then nullif(btrim(coalesce(p_reason, '')), '') end)
  on conflict (season_id, user_id) do update
    set excluded = excluded.excluded, excluded_reason = excluded.excluded_reason;
  return jsonb_build_object('season_id', p_season_id, 'user_id', p_user_id, 'excluded', coalesce(p_excluded, false));
end;
$$;

-- Cierra la temporada: solo después de su fecha de fin. Guarda puesto y franja finales de los que cuentan.
create or replace function public.admin_close_season(p_season_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  s public.seasons;
  v_now timestamptz := public.game_now();
  v_n integer;
  v_min integer;
begin
  select * into s from public.seasons where id = p_season_id for update;
  if not found then
    raise exception 'Esa temporada no existe.';
  end if;
  if s.ends_at is null then
    raise exception 'Ponle fecha de fin primero';
  end if;
  if s.closed_at is not null then
    raise exception 'Esa temporada ya está cerrada.';
  end if;
  if v_now < s.ends_at then
    raise exception 'Todavía no termina la temporada: no se puede cerrar antes de su fecha de fin.';
  end if;

  select season_min_players_for_bands into v_min from public.game_settings where id = true;
  select count(*)::integer into v_n from public.season_ranking(p_season_id);

  update public.season_user_totals set final_rank = null, final_band = null where season_id = p_season_id;
  update public.season_user_totals t
  set final_rank = r.pos,
      final_band = case when v_n >= v_min then public.season_band(v_n, r.pos)::text end
  from public.season_ranking(p_season_id) r
  where t.season_id = p_season_id and t.user_id = r.user_id;

  update public.seasons set closed_at = v_now where id = p_season_id returning * into s;
  return jsonb_build_object('season', to_jsonb(s), 'participants', v_n);
end;
$$;

-- Los que ganarían hoy: los primeros según winners_count (o los 10 primeros si no hay premio configurado), sin
-- excluidos ni baneados, con correo para contactarlos. Con el premio por defecto indica el grupo de cada puesto.
-- No sortea cartas ni guarda nada.
create or replace function public.admin_preview_winners(p_season_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  s public.seasons;
  v_count integer;
begin
  select * into s from public.seasons where id = p_season_id;
  if not found then
    raise exception 'Esa temporada no existe.';
  end if;
  v_count := case when s.prize_set_at is not null then s.winners_count else 10 end;
  return jsonb_build_object(
    'default_prize', s.prize_set_at is null,
    'winners_count', v_count,
    'winners', coalesce((
      select jsonb_agg(jsonb_build_object(
               'position', r.pos, 'user_id', r.user_id, 'email', u.email,
               'display_name', coalesce(p.display_name, p.player_code), 'total', r.total,
               'group', case when s.prize_set_at is null then
                          case when r.pos = 1 then 'legendaria' when r.pos <= 5 then 'alta' else 'rara' end end)
             order by r.pos)
      from public.season_ranking(p_season_id) r
      join auth.users u on u.id = r.user_id
      left join public.profiles p on p.id = r.user_id
      where r.pos <= v_count
    ), '[]'::jsonb));
end;
$$;

-- Anuncia a los ganadores (solo con la temporada cerrada), todo en UNA transacción: guarda los ganadores con el
-- nombre de ese momento y pone announced_at. Sin premio configurado, sortea y entrega el premio por defecto (puesto
-- 1: legendaria; del 2 al 5: épica, variante o secreta; del 6 al 10: rara). Si algún grupo no tiene cartas, falla y
-- no se guarda nada. Un segundo anuncio se rechaza (nada se entrega dos veces). Con p_show_prize_banner pone
-- show_alt en el banner de la subpestaña de temporada.
create or replace function public.admin_announce_season(
  p_season_id uuid,
  p_announcement_text text,
  p_show_prize_banner boolean
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  s public.seasons;
  r record;
  v_default boolean;
  v_count integer;
  v_group text;
  v_card uuid;
  v_ex_leg uuid[] := '{}';
  v_ex_alta uuid[] := '{}';
  v_ex_rara uuid[] := '{}';
  v_out jsonb := '[]'::jsonb;
  v_name text;
begin
  select * into s from public.seasons where id = p_season_id for update;
  if not found then
    raise exception 'Esa temporada no existe.';
  end if;
  if s.closed_at is null then
    raise exception 'La temporada tiene que estar cerrada para anunciarla.';
  end if;
  if s.announced_at is not null then
    raise exception 'Esta temporada ya se anunció.';
  end if;
  if p_announcement_text is not null and char_length(p_announcement_text) > 2000 then
    raise exception 'El anuncio puede tener hasta 2000 letras.';
  end if;

  v_default := s.prize_set_at is null;
  v_count := case when v_default then 10 else s.winners_count end;

  for r in
    select rk.user_id, rk.pos, rk.total from public.season_ranking(p_season_id) rk where rk.pos <= v_count order by rk.pos
  loop
    v_card := null;
    if v_default then
      v_group := case when r.pos = 1 then 'legendaria' when r.pos <= 5 then 'alta' else 'rara' end;
      v_card := public.draw_default_season_prize_card(
        r.user_id, v_group,
        case v_group when 'legendaria' then v_ex_leg when 'alta' then v_ex_alta else v_ex_rara end);
      if v_card is null then
        raise exception 'No hay cartas elegibles para el premio por defecto del grupo «%». Agrega cartas o configura un premio y vuelve a intentarlo.',
          case v_group when 'legendaria' then 'legendaria' when 'alta' then 'épica, variante o secreta' else 'rara' end;
      end if;
      if v_group = 'legendaria' then v_ex_leg := v_ex_leg || v_card;
      elsif v_group = 'alta' then v_ex_alta := v_ex_alta || v_card;
      else v_ex_rara := v_ex_rara || v_card;
      end if;
      perform public.grant_cards_to_user(r.user_id, jsonb_build_array(jsonb_build_object('card_id', v_card, 'quantity', 1)));
    end if;

    select coalesce(display_name, player_code, 'Jugador') into v_name from public.profiles where id = r.user_id;
    insert into public.season_winners (season_id, user_id, rank, total, display_name_snapshot, prize_card_id)
    values (p_season_id, r.user_id, r.pos, r.total, coalesce(v_name, 'Jugador'), v_card);
    v_out := v_out || jsonb_build_array(jsonb_build_object('position', r.pos, 'user_id', r.user_id, 'prize_card_id', v_card));
  end loop;

  update public.seasons
  set announced_at = public.game_now(), announcement_text = nullif(btrim(coalesce(p_announcement_text, '')), '')
  where id = p_season_id;

  if coalesce(p_show_prize_banner, false) then
    update public.challenge_banners set show_alt = true where slot = 'season';
  end if;

  return jsonb_build_object('season_id', p_season_id, 'default_prize', v_default, 'winners', v_out);
end;
$$;

-- Las advertencias de las barras del admin: ROJA si una temporada con fecha de fin está a season_warning_days días
-- o menos de terminar y no tiene premio configurado; AMARILLA si una temporada ya terminó y no está anunciada.
create or replace function public.admin_season_warnings()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_now timestamptz := public.game_now();
  v_days integer;
  r record;
  v_out jsonb := '[]'::jsonb;
begin
  select season_warning_days into v_days from public.game_settings where id = true;

  for r in
    select id, name, ends_at from public.seasons
    where ends_at is not null and ends_at > v_now and prize_set_at is null
      and ends_at <= v_now + make_interval(days => v_days)
    order by ends_at
  loop
    v_out := v_out || jsonb_build_array(jsonb_build_object(
      'level', 'red', 'code', 'premio_sin_configurar', 'season_id', r.id, 'season_name', r.name, 'date', r.ends_at,
      'message', format('La temporada «%s» termina el %s y todavía no tiene premio configurado.',
                        r.name, to_char(r.ends_at at time zone 'America/Bogota', 'DD/MM/YYYY'))));
  end loop;

  for r in
    select id, name, ends_at from public.seasons
    where ends_at is not null and ends_at <= v_now and announced_at is null
    order by ends_at
  loop
    v_out := v_out || jsonb_build_array(jsonb_build_object(
      'level', 'yellow', 'code', 'sin_anunciar', 'season_id', r.id, 'season_name', r.name, 'date', r.ends_at,
      'message', format('La temporada «%s» ya terminó y todavía no se anunció.', r.name)));
  end loop;

  return v_out;
end;
$$;

-- Recalcula los totales de una temporada desde coin_ledger (movimientos positivos con motivo que cuenta, entre
-- starts_at y ends_at —o hasta game_now() si está abierta—), por si hace falta corregir. Conserva las exclusiones;
-- quien ya no tiene movimientos queda en 0. No se puede en una temporada cerrada.
create or replace function public.admin_rebuild_season_totals(p_season_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  s public.seasons;
  v_rows integer;
begin
  select * into s from public.seasons where id = p_season_id for update;
  if not found then
    raise exception 'Esa temporada no existe.';
  end if;
  if s.closed_at is not null then
    raise exception 'Esa temporada ya está cerrada: sus totales no se recalculan.';
  end if;

  update public.season_user_totals set total = 0, last_earned_at = null where season_id = p_season_id;

  insert into public.season_user_totals (season_id, user_id, total, last_earned_at)
  select p_season_id, l.user_id, sum(l.amount)::integer, max(l.created_at)
  from public.coin_ledger l
  join public.coin_reasons cr on cr.reason = l.reason and cr.counts_for_season
  where l.amount > 0 and l.created_at >= s.starts_at
    -- Con fecha de fin, hasta ella (sin incluirla); abierta, hasta game_now() (incluido).
    and ((s.ends_at is not null and l.created_at < s.ends_at) or (s.ends_at is null and l.created_at <= public.game_now()))
  group by l.user_id
  on conflict (season_id, user_id) do update set total = excluded.total, last_earned_at = excluded.last_earned_at;

  select count(*)::integer into v_rows from public.season_user_totals where season_id = p_season_id and total > 0;
  return jsonb_build_object('season_id', p_season_id, 'participants', v_rows);
end;
$$;

-- ============================================================================
-- PERMISOS DE LAS FUNCIONES: nada para PUBLIC ni anon; las del jugador a authenticated (y service_role);
-- season_is_announced también a authenticated (la usa la política); todas las demás solo a service_role.
-- ============================================================================
revoke execute on function
  public.season_is_announced(uuid), public.season_band_list(), public.season_band(integer, integer),
  public.season_ranking(uuid), public.draw_default_season_prize_card(uuid, text, uuid[]),
  public.get_my_season_progress(), public.mark_season_prize_seen(uuid), public.mark_season_end_seen(uuid),
  public.get_my_past_seasons(),
  public.admin_create_season(text, text, timestamptz, timestamptz, text, text),
  public.admin_update_season(uuid, text, text, text, text, integer),
  public.admin_set_season_end(uuid, timestamptz, text, text),
  public.admin_season_leaderboard(uuid, integer),
  public.admin_set_season_exclusion(uuid, uuid, boolean, text),
  public.admin_close_season(uuid), public.admin_preview_winners(uuid),
  public.admin_announce_season(uuid, text, boolean), public.admin_season_warnings(),
  public.admin_rebuild_season_totals(uuid)
  from public, anon, authenticated;

grant execute on function
  public.season_band_list(), public.season_band(integer, integer), public.season_ranking(uuid),
  public.draw_default_season_prize_card(uuid, text, uuid[]),
  public.admin_create_season(text, text, timestamptz, timestamptz, text, text),
  public.admin_update_season(uuid, text, text, text, text, integer),
  public.admin_set_season_end(uuid, timestamptz, text, text),
  public.admin_season_leaderboard(uuid, integer),
  public.admin_set_season_exclusion(uuid, uuid, boolean, text),
  public.admin_close_season(uuid), public.admin_preview_winners(uuid),
  public.admin_announce_season(uuid, text, boolean), public.admin_season_warnings(),
  public.admin_rebuild_season_totals(uuid)
  to service_role;

grant execute on function
  public.season_is_announced(uuid), public.get_my_season_progress(), public.mark_season_prize_seen(uuid),
  public.mark_season_end_seen(uuid), public.get_my_past_seasons()
  to authenticated, service_role;

-- ----------------------------------------------------------------------------
-- Verificación: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  t text;
  f text;
  v_abierta text;
  v_solo_servicio text[] := array[
    'public.season_band_list()', 'public.season_band(integer, integer)', 'public.season_ranking(uuid)',
    'public.draw_default_season_prize_card(uuid, text, uuid[])',
    'public.admin_create_season(text, text, timestamptz, timestamptz, text, text)',
    'public.admin_update_season(uuid, text, text, text, text, integer)',
    'public.admin_set_season_end(uuid, timestamptz, text, text)',
    'public.admin_season_leaderboard(uuid, integer)',
    'public.admin_set_season_exclusion(uuid, uuid, boolean, text)',
    'public.admin_close_season(uuid)', 'public.admin_preview_winners(uuid)',
    'public.admin_announce_season(uuid, text, boolean)', 'public.admin_season_warnings()',
    'public.admin_rebuild_season_totals(uuid)'];
  v_jugador text[] := array[
    'public.season_is_announced(uuid)', 'public.get_my_season_progress()', 'public.mark_season_prize_seen(uuid)',
    'public.mark_season_end_seen(uuid)', 'public.get_my_past_seasons()'];
begin
  foreach t in array array['seasons', 'season_user_totals', 'season_winners', 'season_prize_seen', 'season_end_seen'] loop
    if not (select relrowsecurity from pg_class where oid = ('public.' || t)::regclass) then
      raise exception 'La tabla % no tiene RLS activado. Se deshace todo.', t;
    end if;
    if has_table_privilege('anon', 'public.' || t, 'select, insert, update, delete')
       or has_table_privilege('authenticated', 'public.' || t, 'insert, update, delete')
       or not has_table_privilege('service_role', 'public.' || t, 'select, insert, update, delete') then
      raise exception 'Los permisos de la tabla % no quedaron como deben. Se deshace todo.', t;
    end if;
    -- Solo season_winners se puede leer (los ganadores ya anunciados).
    if has_table_privilege('authenticated', 'public.' || t, 'select') <> (t = 'season_winners') then
      raise exception 'authenticated no debería poder leer la tabla % directo. Se deshace todo.', t;
    end if;
  end loop;

  foreach f in array v_solo_servicio loop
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
  -- grant_coins sigue cerrada para el navegador.
  if has_function_privilege('anon', 'public.grant_coins(uuid, integer, text, text, text, text)', 'execute')
     or has_function_privilege('authenticated', 'public.grant_coins(uuid, integer, text, text, text, text)', 'execute') then
    raise exception 'grant_coins quedó abierta al navegador. Se deshace todo.';
  end if;

  select string_agg(p.oid::regprocedure::text, ', ') into v_abierta
  from pg_proc p
  where p.pronamespace = 'public'::regnamespace
    and p.proname in ('season_is_announced', 'season_band_list', 'season_band', 'season_ranking',
                      'draw_default_season_prize_card', 'get_my_season_progress', 'mark_season_prize_seen',
                      'mark_season_end_seen', 'get_my_past_seasons', 'admin_create_season', 'admin_update_season',
                      'admin_set_season_end', 'admin_season_leaderboard', 'admin_set_season_exclusion',
                      'admin_close_season', 'admin_preview_winners', 'admin_announce_season', 'admin_season_warnings',
                      'admin_rebuild_season_totals', 'grant_coins')
    and (not p.prosecdef
         or exists (select 1 from aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
                    where a.grantee = 0 and a.privilege_type = 'EXECUTE'));
  if v_abierta is not null then
    raise exception 'Funciones con EXECUTE para PUBLIC o sin SECURITY DEFINER: %. Se deshace todo.', v_abierta;
  end if;

  -- Las franjas por defecto y el cálculo de la franja.
  if public.season_band_list() <> array[1, 5, 10, 25, 50] then
    raise exception 'Las franjas por defecto no son 1, 5, 10, 25 y 50. Se deshace todo.';
  end if;
  if public.season_band(100, 1) <> 1 or public.season_band(100, 5) <> 5 or public.season_band(100, 6) <> 10
     or public.season_band(100, 50) <> 50 or public.season_band(100, 51) is not null
     or public.season_band(30, 1) <> 5 or public.season_band(30, 15) <> 50 or public.season_band(30, 16) is not null then
    raise exception 'El cálculo de las franjas no quedó como debe. Se deshace todo.';
  end if;

  -- Las restricciones de las temporadas: solapes, fechas y premio.
  insert into public.seasons (name, starts_at, ends_at) values ('a', timestamptz '2090-01-01', null);
  begin
    insert into public.seasons (name, starts_at, ends_at) values ('b', timestamptz '2090-06-01', null);
    raise exception 'Se aceptaron dos temporadas abiertas. Se deshace todo.';
  exception when exclusion_violation then
    null;
  end;
  begin
    insert into public.seasons (name, starts_at, ends_at) values ('c', timestamptz '2090-03-01', timestamptz '2090-04-01');
    raise exception 'Se aceptó una temporada que se solapa. Se deshace todo.';
  exception when exclusion_violation then
    null;
  end;
  begin
    insert into public.seasons (name, starts_at, ends_at) values ('d', timestamptz '2080-02-01', timestamptz '2080-01-01');
    raise exception 'Se aceptó una temporada que termina antes de empezar. Se deshace todo.';
  exception when check_violation then
    null;
  end;
  begin
    insert into public.seasons (name, starts_at, winners_count) values ('e', timestamptz '2070-01-01', 0);
    raise exception 'Se aceptó winners_count 0. Se deshace todo.';
  exception when check_violation then
    null;
  end;
  delete from public.seasons where name in ('a', 'b', 'c', 'd', 'e');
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
