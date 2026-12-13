-- ============================================================================
-- RACHA, ESCUDO Y CARTA DE LA SEMANA (2.7)
--
-- Una semana de juego va de jueves a miércoles (hora de Colombia, game_week_start).
-- Si el jugador completa el reto diario los siete días (o cubre un día perdido con
-- un escudo), recibe la carta de la semana y un bono de monedas, una sola vez y sin
-- pulsar nada. Todo es nuevo y se suma: tres tablas, una columna en game_settings, un
-- trigger y las funciones de abajo. No renombra, elimina ni cambia el tipo de nada
-- existente, y NO toca open_pack_for_user, redeem_code, create_trade ni las funciones
-- del reto diario de 2.6 (la entrega sale de un trigger sobre daily_attempts).
--
-- Depende de 2.3 (game_now, game_day, game_week_start, grant_coins, consume_item, el
-- objeto «shield» y el motivo weekly_streak_bonus), de 2.5 (la subpestaña Semanal), de
-- 2.6 (daily_attempts.completed_at) y de grant_cards_to_user (1.11).
--
--   Tablas (RLS activado en todas):
--     weekly_cards    la carta de cada semana (semana = su jueves). La eligió el admin
--                     o el sistema. Los jugadores solo leen la de la semana en curso y
--                     las pasadas, nunca las que aún no empiezan.
--     weekly_claims   la entrega de cada jugador por semana. La clave (jugador, semana)
--                     garantiza que ocurre una sola vez. revealed_at queda nulo hasta
--                     que el jugador vio la animación.
--     shield_uses     los días que un jugador cubrió con un escudo.
--   game_settings.weekly_streak_bonus_credits  el bono de monedas (150 por defecto).
--
--   Internas (EXECUTE solo service_role):
--     ensure_weekly_card(p_week_start)           la carta de la semana (la crea si falta).
--     settle_week_if_complete(p_user_id, p_week) entrega la semana si está completa.
--     weekly_card_json(...)                      una carta con los datos de la colección.
--     weekly_settle_on_daily_completed()         el trigger sobre daily_attempts.
--
--   Para el jugador (EXECUTE a authenticated; usan auth.uid(), nunca reciben el usuario):
--     get_my_week(), use_shield(p_day), mark_weekly_reveal_seen(p_week_start)
--
--   Para el admin (EXECUTE solo service_role; se llaman desde Server Actions con
--   requireAdmin()):
--     admin_set_weekly_card(p_week_start, p_card_id), admin_week_overview(p_weeks)
--
-- Reglas de la entrega (lo que se acordó):
--   * La entrega NUNCA bloquea el reto diario: va en un bloque con su propio manejo de
--     errores. Si falla, se deshace solo la entrega (ni carta sin monedas ni monedas
--     sin carta), se deja un aviso (WARNING) en los registros y el reto se guarda igual.
--     Como weekly_claims no queda creada, se reintenta sola: get_my_week (semana en
--     curso y la anterior), el siguiente reto completado y use_shield vuelven a llamar
--     a settle_week_if_complete, que es idempotente.
--   * Sin carta elegible (ninguna común o rara visible): no se entrega nada, no se
--     registra la entrega, se deja un aviso y admin_week_overview marca la semana como
--     «sin carta posible». Se reintenta igual.
--   * Con el bono en 0 se entrega solo la carta.
--   * El trigger no existe para el jugador: se dispara solo cuando completed_at pasa de
--     nulo a un valor.
--
-- Cambios respecto de lo pedido (para que no sorprendan):
--   * weekly_claims lleva además card_is_new: si la carta fue nueva para el jugador (lo
--     necesita la animación de revelar cuando el jugador la ve después).
--   * weekly_cards.card_id y weekly_claims.week_start son llaves ON DELETE RESTRICT:
--     no se puede borrar una carta que es la de alguna semana.
--   * admin_set_weekly_card con p_card_id nulo vuelve a elegir al azar esa semana (es
--     el botón «Elegir al azar»). Rechaza variantes y cartas ocultas; cualquier rareza
--     vale para el admin (el azar nunca elige legendarias).
--   * get_my_week crea la fila de la semana en curso la primera vez que alguien la ve (si
--     el admin no eligió), para poder mostrar la carta como meta. El admin puede
--     cambiarla hasta que haya una primera entrega.
--   * Los escudos solo los da el admin por ahora (admin_grant_item de 2.3): no hay una
--     forma de ganarlos dentro del juego en esta pieza.
--
-- Hora: usa game_now() (reloj de pruebas), nunca now().
--
-- Rollback: supabase/rollback/racha_semana_rollback.sql
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase
-- (primero en el proyecto de pruebas).
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- TABLAS
-- ----------------------------------------------------------------------------
create table public.weekly_cards (
  week_start date primary key,
  card_id uuid not null references public.cards (id) on delete restrict,
  chosen_by text not null check (chosen_by in ('admin', 'auto')),
  created_at timestamptz not null default public.game_now(),
  constraint weekly_cards_week_is_thursday check (extract(dow from week_start) = 4)
);

comment on table public.weekly_cards is
  'La carta de cada semana de juego (week_start = su jueves). Los jugadores solo leen la de la semana en curso y las pasadas.';

create table public.weekly_claims (
  user_id uuid not null references auth.users (id) on delete cascade,
  week_start date not null references public.weekly_cards (week_start) on delete restrict,
  delivered_at timestamptz not null default public.game_now(),
  credits_granted integer not null default 0 check (credits_granted >= 0),
  -- Si la carta era nueva para el jugador cuando se le entregó (para la animación).
  card_is_new boolean not null default false,
  -- Nulo hasta que el jugador vio la animación de revelar.
  revealed_at timestamptz,
  primary key (user_id, week_start)
);

comment on table public.weekly_claims is
  'La entrega de la semana a cada jugador. La clave (user_id, week_start) garantiza que ocurre una sola vez.';

create table public.shield_uses (
  user_id uuid not null references auth.users (id) on delete cascade,
  day date not null,
  used_at timestamptz not null default public.game_now(),
  primary key (user_id, day)
);

comment on table public.shield_uses is
  'Los días que un jugador cubrió con un escudo de racha.';

alter table public.game_settings
  add column weekly_streak_bonus_credits integer not null default 150
    constraint game_settings_weekly_streak_bonus_credits
    check (weekly_streak_bonus_credits between 0 and 10000);

comment on column public.game_settings.weekly_streak_bonus_credits is
  'Monedas que acompañan a la carta cuando el jugador completa la semana (0 = solo la carta).';

-- ----------------------------------------------------------------------------
-- RLS + GRANTS. Escribir solo por funciones.
-- ----------------------------------------------------------------------------
alter table public.weekly_cards enable row level security;
alter table public.weekly_claims enable row level security;
alter table public.shield_uses enable row level security;

-- La carta de una semana que todavía no empieza no se lee desde el navegador.
create policy weekly_cards_select_started
  on public.weekly_cards for select to authenticated
  using (week_start <= public.game_week_start(public.game_day()));
create policy weekly_claims_select_own
  on public.weekly_claims for select to authenticated using (user_id = auth.uid());
create policy shield_uses_select_own
  on public.shield_uses for select to authenticated using (user_id = auth.uid());

revoke all on table public.weekly_cards, public.weekly_claims, public.shield_uses
  from public, anon, authenticated;
grant all on table public.weekly_cards, public.weekly_claims, public.shield_uses to service_role;
grant select on table public.weekly_cards, public.weekly_claims, public.shield_uses to authenticated;

-- ============================================================================
-- FUNCIONES INTERNAS (solo service_role)
-- ============================================================================

-- Una carta con los datos que usa la colección para mostrarla (igual que lo que
-- devuelve grant_cards_to_user), más cuántas copias tiene el jugador.
create or replace function public.weekly_card_json(
  p_card_id uuid,
  p_user_id uuid default null,
  p_is_new boolean default false
)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'card_id', c.id,
    'slug', c.slug,
    'name', c.name,
    'rarity', c.rarity,
    'image_front_url', c.image_front_url,
    'is_new', p_is_new,
    'quantity', coalesce((select uc.quantity from public.user_cards uc
                          where uc.user_id = p_user_id and uc.card_id = c.id), 0),
    'genre_id', c.genre_id,
    'trait_id', c.trait_id,
    'power', c.power,
    'score', c.score,
    'use_card_name_as_display', c.use_card_name_as_display,
    'display_line_1', c.display_line_1,
    'display_line_2', c.display_line_2,
    'display_line_3', c.display_line_3,
    'apply_art_template', c.apply_art_template,
    'name_shadow_intensity', c.name_shadow_intensity,
    'name_font_size', c.name_font_size,
    'name_line_height', c.name_line_height,
    'variant_of', c.variant_of
  )
  from public.cards c
  where c.id = p_card_id;
$$;

-- La fila de la carta de una semana. Si no existe, elige una al azar entre las comunes
-- y raras visibles (activas, de una expansión activa; nunca una variante ni una
-- legendaria) y la crea con chosen_by 'auto'. Si no hay ninguna elegible devuelve una
-- fila con todo nulo (card_id nulo): quien llama decide qué hacer.
create or replace function public.ensure_weekly_card(p_week_start date)
returns public.weekly_cards
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.weekly_cards;
  v_card_id uuid;
begin
  if p_week_start is null or extract(dow from p_week_start) <> 4 then
    raise exception 'La semana tiene que empezar un jueves.';
  end if;

  select * into v_row from public.weekly_cards where week_start = p_week_start;
  if found then
    return v_row;
  end if;

  select c.id into v_card_id
  from public.cards c
  join public.card_sets s on s.id = c.set_id
  where c.is_active and s.is_active
    and c.variant_of is null
    and c.rarity in ('comun', 'rara')
  order by random()
  limit 1;

  if v_card_id is null then
    return null;
  end if;

  -- Si otro jugador la creó justo ahora, gana la primera: se relee.
  insert into public.weekly_cards (week_start, card_id, chosen_by)
  values (p_week_start, v_card_id, 'auto')
  on conflict (week_start) do nothing;

  select * into v_row from public.weekly_cards where week_start = p_week_start;
  return v_row;
end;
$$;

-- Entrega la semana si sus siete días están completados (daily_attempts.completed_at) o
-- cubiertos (shield_uses). Idempotente: nunca da nada dos veces. NUNCA lanza un error: si
-- algo falla, deshace solo la entrega, avisa en los registros y devuelve 'failed'.
-- Devuelve: 'delivered', 'already', 'incomplete', 'no_card', 'failed' o 'invalid'.
create or replace function public.settle_week_if_complete(p_user_id uuid, p_week_start date)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_covered integer;
  v_row public.weekly_cards;
  v_card_id uuid;
  v_bonus integer;
  v_inserted integer;
  v_granted jsonb;
begin
  if p_user_id is null or p_week_start is null or extract(dow from p_week_start) <> 4 then
    return 'invalid';
  end if;

  select count(*) into v_covered
  from generate_series(0, 6) as i
  where exists (select 1 from public.daily_attempts a
                where a.user_id = p_user_id and a.day = p_week_start + i and a.completed_at is not null)
     or exists (select 1 from public.shield_uses s
                where s.user_id = p_user_id and s.day = p_week_start + i);
  if v_covered < 7 then
    return 'incomplete';
  end if;

  if exists (select 1 from public.weekly_claims
             where user_id = p_user_id and week_start = p_week_start) then
    return 'already';
  end if;

  -- Todo lo de aquí abajo es una sola unidad: si algo falla, no queda nada a medias.
  begin
    v_row := public.ensure_weekly_card(p_week_start);
    if v_row.card_id is null then
      raise warning 'racha_semana: no hay ninguna carta común o rara visible para la semana % (jugador %). No se registra la entrega; se reintenta luego.',
        p_week_start, p_user_id;
      return 'no_card';
    end if;

    select coalesce(weekly_streak_bonus_credits, 0) into v_bonus
    from public.game_settings where id = true;

    insert into public.weekly_claims (user_id, week_start, credits_granted)
    values (p_user_id, p_week_start, v_bonus)
    on conflict (user_id, week_start) do nothing;
    get diagnostics v_inserted = row_count;
    if v_inserted = 0 then
      return 'already';
    end if;

    -- La carta se relee DESPUÉS de insertar la entrega: esa fila bloquea la de la semana
    -- y el admin ya no puede cambiarla mientras se entrega.
    select card_id into v_card_id from public.weekly_cards where week_start = p_week_start;

    v_granted := public.grant_cards_to_user(
      p_user_id,
      jsonb_build_array(jsonb_build_object('card_id', v_card_id, 'quantity', 1))
    );
    update public.weekly_claims
    set card_is_new = coalesce((v_granted -> 0 ->> 'is_new')::boolean, false)
    where user_id = p_user_id and week_start = p_week_start;

    if v_bonus > 0 then
      perform public.grant_coins(
        p_user_id, v_bonus, 'weekly_streak_bonus', 'weekly', p_week_start::text,
        'week:' || p_week_start::text
      );
    end if;

    return 'delivered';
  exception when others then
    raise warning 'racha_semana: falló la entrega de la semana % al jugador %: % (%). Se deshizo la entrega; se reintenta luego.',
      p_week_start, p_user_id, sqlerrm, sqlstate;
    return 'failed';
  end;
end;
$$;

-- El trigger: cuando un reto diario pasa a completado, intenta entregar la semana de ese
-- día. Aunque algo falle por dentro, el reto diario se guarda igual.
create or replace function public.weekly_settle_on_daily_completed()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.completed_at is not null and (tg_op = 'INSERT' or old.completed_at is null) then
    begin
      perform public.settle_week_if_complete(new.user_id, public.game_week_start(new.day));
    exception when others then
      raise warning 'racha_semana: el trigger de la semana falló para el jugador % (día %): % (%)',
        new.user_id, new.day, sqlerrm, sqlstate;
    end;
  end if;
  return null;
end;
$$;

create trigger daily_attempts_settle_week
  after insert or update on public.daily_attempts
  for each row
  when (new.completed_at is not null)
  execute function public.weekly_settle_on_daily_completed();

-- ============================================================================
-- PARA EL JUGADOR (usan auth.uid(); nunca reciben el usuario como dato)
-- ============================================================================

-- La semana en curso con sus siete días, la racha, los escudos, la carta de la semana y
-- las entregas pendientes de revelar. Reintenta la entrega de la semana en curso y de la
-- anterior (por si una falló antes).
create or replace function public.get_my_week()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_today date := public.game_day();
  v_ws date := public.game_week_start(public.game_day());
  v_row public.weekly_cards;
  v_card jsonb;
  v_days jsonb;
  v_complete boolean;
  v_prev_complete boolean;
  v_claimed boolean;
  v_prev_claimed boolean;
  v_streak integer;
  v_best integer;
  v_shields integer;
  v_shields_max integer;
  v_bonus integer;
  v_no_card boolean := false;
  v_pending jsonb;
  v_seconds integer;
begin
  if v_uid is null then
    raise exception 'Necesitas iniciar sesión.';
  end if;

  -- Reintentos (son idempotentes y nunca lanzan error).
  perform public.settle_week_if_complete(v_uid, v_ws - 7);
  perform public.settle_week_if_complete(v_uid, v_ws);

  -- La carta de la semana en curso (se crea al azar la primera vez si el admin no eligió).
  begin
    v_row := public.ensure_weekly_card(v_ws);
  exception when others then
    raise warning 'racha_semana: no se pudo leer la carta de la semana %: %', v_ws, sqlerrm;
    v_row := null;
  end;
  if v_row.card_id is not null then
    v_card := public.weekly_card_json(v_row.card_id, v_uid, false);
  else
    v_no_card := true;
  end if;

  select jsonb_agg(
           jsonb_build_object(
             'day', d.day,
             'status', case
               when exists (select 1 from public.daily_attempts a
                            where a.user_id = v_uid and a.day = d.day and a.completed_at is not null) then 'completed'
               when exists (select 1 from public.shield_uses s
                            where s.user_id = v_uid and s.day = d.day) then 'covered'
               when d.day = v_today then 'today'
               when d.day < v_today then 'missed'
               else 'future'
             end)
           order by d.day)
    into v_days
  from (select v_ws + i as day from generate_series(0, 6) as i) d;

  select (select count(*) from jsonb_array_elements(v_days) e
          where e ->> 'status' in ('completed', 'covered')) = 7
    into v_complete;
  select exists (select 1 from public.weekly_claims where user_id = v_uid and week_start = v_ws)
    into v_claimed;

  -- ¿La semana anterior quedó completa y sin entrega (porque falló)?
  select count(*) = 7 into v_prev_complete
  from generate_series(0, 6) as i
  where exists (select 1 from public.daily_attempts a
                where a.user_id = v_uid and a.day = v_ws - 7 + i and a.completed_at is not null)
     or exists (select 1 from public.shield_uses s where s.user_id = v_uid and s.day = v_ws - 7 + i);
  select exists (select 1 from public.weekly_claims where user_id = v_uid and week_start = v_ws - 7)
    into v_prev_claimed;

  -- Racha: días seguidos completados o cubiertos hasta hoy (o hasta ayer si hoy aún no).
  with good as (
    select a.day from public.daily_attempts a
    where a.user_id = v_uid and a.completed_at is not null
    union
    select s.day from public.shield_uses s where s.user_id = v_uid
  ), grp as (
    select day, day - (row_number() over (order by day))::integer as g from good
  ), runs as (
    select count(*)::integer as n, max(day) as last_day from grp group by g
  )
  select coalesce(max(n) filter (where last_day >= v_today - 1), 0), coalesce(max(n), 0)
    into v_streak, v_best
  from runs;

  select coalesce((select quantity from public.user_items where user_id = v_uid and item_key = 'shield'), 0),
         coalesce((select max_quantity from public.item_catalog where item_key = 'shield'), 0)
    into v_shields, v_shields_max;

  select coalesce(weekly_streak_bonus_credits, 0) into v_bonus
  from public.game_settings where id = true;

  select coalesce(jsonb_agg(
           jsonb_build_object(
             'week_start', wc.week_start,
             'credits_granted', wc.credits_granted,
             'card', public.weekly_card_json(w.card_id, v_uid, wc.card_is_new))
           order by wc.week_start), '[]'::jsonb)
    into v_pending
  from public.weekly_claims wc
  join public.weekly_cards w on w.week_start = wc.week_start
  where wc.user_id = v_uid and wc.revealed_at is null;

  -- Hasta el fin de la semana (el siguiente jueves 00:00 de Colombia).
  v_seconds := greatest(0, extract(epoch from
    (((v_ws + 7)::timestamp at time zone 'America/Bogota') - public.game_now()))::integer);

  return jsonb_build_object(
    'week_start', v_ws,
    'week_end', v_ws + 6,
    'today', v_today,
    'days', v_days,
    'streak', v_streak,
    'best_streak', v_best,
    'shields', v_shields,
    'shields_max', v_shields_max,
    'card', v_card,
    'no_card_possible', v_no_card,
    'bonus_credits', v_bonus,
    'claimed', v_claimed,
    -- Una semana completa sin entrega (porque falló): la pantalla dice «Tu premio está en camino».
    'delivery_pending', (v_complete and not v_claimed) or (v_prev_complete and not v_prev_claimed),
    'pending_reveals', v_pending,
    'seconds_left', v_seconds
  );
end;
$$;

-- Cubre un día perdido de la semana en curso con un escudo. Solo días ya pasados, no
-- completados ni cubiertos. Nunca consume dos escudos por el mismo día. Al terminar,
-- intenta entregar la semana (cubrir el último día puede completarla).
create or replace function public.use_shield(p_day date)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_today date := public.game_day();
  v_ws date := public.game_week_start(public.game_day());
  v_inserted integer;
  v_status text;
begin
  if v_uid is null then
    raise exception 'Necesitas iniciar sesión.';
  end if;
  if p_day is null then
    raise exception 'Elige el día que quieres cubrir.';
  end if;
  if p_day >= v_today then
    raise exception 'Solo puedes cubrir días que ya pasaron.';
  end if;
  if p_day < v_ws then
    raise exception 'Solo puedes cubrir días de esta semana.';
  end if;
  if exists (select 1 from public.daily_attempts a
             where a.user_id = v_uid and a.day = p_day and a.completed_at is not null) then
    raise exception 'Ese día ya lo completaste.';
  end if;
  if exists (select 1 from public.shield_uses where user_id = v_uid and day = p_day) then
    raise exception 'Ese día ya está cubierto.';
  end if;
  if coalesce((select quantity from public.user_items
               where user_id = v_uid and item_key = 'shield'), 0) < 1 then
    raise exception 'No tienes escudos.';
  end if;

  insert into public.shield_uses (user_id, day) values (v_uid, p_day)
  on conflict (user_id, day) do nothing;
  get diagnostics v_inserted = row_count;
  if v_inserted = 0 then
    raise exception 'Ese día ya está cubierto.';
  end if;

  -- Si falla (por ejemplo, otro uso simultáneo se llevó el último escudo), se deshace todo.
  perform public.consume_item(v_uid, 'shield', 1, 'weekly_shield');

  v_status := public.settle_week_if_complete(v_uid, v_ws);

  return jsonb_build_object('ok', true, 'day', p_day, 'delivered', v_status = 'delivered');
end;
$$;

-- El jugador vio la animación de la entrega: no se repite.
create or replace function public.mark_weekly_reveal_seen(p_week_start date)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_updated integer;
begin
  if v_uid is null then
    raise exception 'Necesitas iniciar sesión.';
  end if;
  update public.weekly_claims
  set revealed_at = public.game_now()
  where user_id = v_uid and week_start = p_week_start and revealed_at is null;
  get diagnostics v_updated = row_count;
  return v_updated > 0;
end;
$$;

-- ============================================================================
-- PARA EL ADMIN (solo service_role; se llaman desde Server Actions con requireAdmin())
-- ============================================================================

-- Fija (o cambia) la carta de una semana que aún no empezó o está en curso. Con
-- p_card_id nulo vuelve a elegirla al azar. Se rechaza si esa semana ya tiene entregas.
create or replace function public.admin_set_weekly_card(p_week_start date, p_card_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.weekly_cards;
  v_card record;
  v_updated integer;
begin
  if p_week_start is null or extract(dow from p_week_start) <> 4 then
    raise exception 'La semana tiene que empezar un jueves.';
  end if;
  if p_week_start < public.game_week_start(public.game_day()) then
    raise exception 'Solo se puede cambiar la carta de la semana en curso o de las que vienen.';
  end if;

  -- Bloquea la fila (si existe) para que una entrega simultánea espere o se vea.
  perform 1 from public.weekly_cards where week_start = p_week_start for update;
  if exists (select 1 from public.weekly_claims where week_start = p_week_start) then
    raise exception 'Esa semana ya tiene entregas: no se puede cambiar su carta.';
  end if;

  if p_card_id is null then
    delete from public.weekly_cards where week_start = p_week_start;
    v_row := public.ensure_weekly_card(p_week_start);
    if v_row.card_id is null then
      raise exception 'No hay ninguna carta común o rara visible para elegir.';
    end if;
  else
    select c.id, c.is_active, c.variant_of into v_card from public.cards c where c.id = p_card_id;
    if not found then
      raise exception 'Esa carta no existe.';
    end if;
    if not v_card.is_active then
      raise exception 'Esa carta está oculta.';
    end if;
    if v_card.variant_of is not null then
      raise exception 'Una variante no puede ser la carta de la semana.';
    end if;

    insert into public.weekly_cards (week_start, card_id, chosen_by)
    values (p_week_start, p_card_id, 'admin')
    on conflict (week_start) do update
      set card_id = excluded.card_id, chosen_by = 'admin'
      where not exists (select 1 from public.weekly_claims wc where wc.week_start = weekly_cards.week_start);
    get diagnostics v_updated = row_count;
    if v_updated = 0 then
      raise exception 'Esa semana ya tiene entregas: no se puede cambiar su carta.';
    end if;
    select * into v_row from public.weekly_cards where week_start = p_week_start;
  end if;

  return jsonb_build_object(
    'week_start', v_row.week_start,
    'card_id', v_row.card_id,
    'chosen_by', v_row.chosen_by
  );
end;
$$;

-- Las próximas semanas (empezando por la en curso): su carta, quién la eligió, cuántas
-- entregas lleva cada una y si no hay carta posible.
create or replace function public.admin_week_overview(p_weeks integer default 6)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_ws date := public.game_week_start(public.game_day());
  v_n integer := least(greatest(coalesce(p_weeks, 6), 1), 26);
  v_eligible boolean;
begin
  select exists (
    select 1 from public.cards c join public.card_sets s on s.id = c.set_id
    where c.is_active and s.is_active and c.variant_of is null and c.rarity in ('comun', 'rara')
  ) into v_eligible;

  return coalesce((
    select jsonb_agg(
      jsonb_build_object(
        'week_start', w.week_start,
        'is_current', w.week_start = v_ws,
        'card', case when wc.card_id is not null then jsonb_build_object(
                  'card_id', c.id, 'slug', c.slug, 'name', c.name, 'rarity', c.rarity,
                  'image_front_url', c.image_front_url) end,
        'chosen_by', wc.chosen_by,
        'claims', (select count(*) from public.weekly_claims cl where cl.week_start = w.week_start),
        'no_card_possible', wc.card_id is null and not v_eligible)
      order by w.week_start)
    from (select v_ws + 7 * i as week_start from generate_series(0, v_n - 1) as i) w
    left join public.weekly_cards wc on wc.week_start = w.week_start
    left join public.cards c on c.id = wc.card_id
  ), '[]'::jsonb);
end;
$$;

-- ============================================================================
-- PERMISOS DE LAS FUNCIONES: nada para PUBLIC ni anon; las del jugador a
-- authenticated (y service_role); todas las demás solo a service_role.
-- ============================================================================
revoke execute on function
  public.weekly_card_json(uuid, uuid, boolean), public.ensure_weekly_card(date),
  public.settle_week_if_complete(uuid, date), public.weekly_settle_on_daily_completed(),
  public.get_my_week(), public.use_shield(date), public.mark_weekly_reveal_seen(date),
  public.admin_set_weekly_card(date, uuid), public.admin_week_overview(integer)
  from public, anon, authenticated;
grant execute on function
  public.weekly_card_json(uuid, uuid, boolean), public.ensure_weekly_card(date),
  public.settle_week_if_complete(uuid, date), public.weekly_settle_on_daily_completed(),
  public.admin_set_weekly_card(date, uuid), public.admin_week_overview(integer)
  to service_role;
grant execute on function
  public.get_my_week(), public.use_shield(date), public.mark_weekly_reveal_seen(date)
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
    'public.weekly_card_json(uuid, uuid, boolean)', 'public.ensure_weekly_card(date)',
    'public.settle_week_if_complete(uuid, date)', 'public.weekly_settle_on_daily_completed()',
    'public.admin_set_weekly_card(date, uuid)', 'public.admin_week_overview(integer)'
  ];
  v_jugador text[] := array[
    'public.get_my_week()', 'public.use_shield(date)', 'public.mark_weekly_reveal_seen(date)'
  ];
begin
  foreach t in array array['weekly_cards', 'weekly_claims', 'shield_uses'] loop
    if not (select relrowsecurity from pg_class
            where oid = ('public.' || t)::regclass) then
      raise exception 'La tabla % no tiene RLS activado. Se deshace todo.', t;
    end if;
    if has_table_privilege('anon', 'public.' || t, 'select, insert, update, delete')
       or has_table_privilege('authenticated', 'public.' || t, 'insert, update, delete')
       or not has_table_privilege('authenticated', 'public.' || t, 'select')
       or not has_table_privilege('service_role', 'public.' || t, 'select, insert, update, delete') then
      raise exception 'Los permisos de la tabla % no quedaron como deben. Se deshace todo.', t;
    end if;
  end loop;

  foreach f in array v_internas loop
    if has_function_privilege('anon', f, 'execute')
       or has_function_privilege('authenticated', f, 'execute')
       or not has_function_privilege('service_role', f, 'execute') then
      raise exception 'La función interna % no quedó solo para service_role. Se deshace todo.', f;
    end if;
  end loop;
  foreach f in array v_jugador loop
    if has_function_privilege('anon', f, 'execute')
       or not has_function_privilege('authenticated', f, 'execute')
       or not has_function_privilege('service_role', f, 'execute') then
      raise exception 'La función del jugador % no quedó para authenticated y service_role. Se deshace todo.', f;
    end if;
  end loop;

  -- Nada queda abierto a PUBLIC.
  select string_agg(p.oid::regprocedure::text, ', ') into v_abierta
  from pg_proc p
  where p.pronamespace = 'public'::regnamespace
    and p.proname in ('weekly_card_json', 'ensure_weekly_card', 'settle_week_if_complete',
                      'weekly_settle_on_daily_completed', 'get_my_week', 'use_shield',
                      'mark_weekly_reveal_seen', 'admin_set_weekly_card', 'admin_week_overview')
    and exists (select 1 from aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
                where a.grantee = 0 and a.privilege_type = 'EXECUTE');
  if v_abierta is not null then
    raise exception 'Funciones con EXECUTE para PUBLIC: %. Se deshace todo.', v_abierta;
  end if;

  if (select count(*) from pg_trigger
      where tgrelid = 'public.daily_attempts'::regclass and tgname = 'daily_attempts_settle_week') <> 1 then
    raise exception 'El trigger de la semana no quedó creado. Se deshace todo.';
  end if;

  if (select weekly_streak_bonus_credits from public.game_settings where id = true) <> 150 then
    raise exception 'El bono semanal no quedó en 150 por defecto. Se deshace todo.';
  end if;
  begin
    update public.game_settings set weekly_streak_bonus_credits = -1;
    raise exception 'Se aceptó un bono semanal negativo. Se deshace todo.';
  exception when check_violation then
    null;
  end;
  begin
    update public.game_settings set weekly_streak_bonus_credits = 10001;
    raise exception 'Se aceptó un bono semanal de más de 10000. Se deshace todo.';
  exception when check_violation then
    null;
  end;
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
