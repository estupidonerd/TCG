-- ============================================================================
-- SOBRES AUTOMÁTICOS (1.4): sobres que llegan solos cada mes o cada N días, sin
-- código. Los códigos no cambian. No crea reglas ni datos.
--
-- Suma:
--   profiles.is_patron, game_settings.schedule_timezone.
--   Tablas pack_rules, pack_rule_players (el contador de cada jugador) y
--   pack_rule_claims (cada sobre reclamado).
--   Funciones del jugador: get_my_pack_schedules, claim_scheduled_pack.
--   Funciones del admin (solo service_role, validan el id del admin):
--   admin_save_pack_rule, set_patron, admin_replace_patrons,
--   admin_lookup_emails, admin_list_pack_schedules, admin_update_pack_schedules,
--   admin_remove_pack_schedules, admin_create_pack_schedule,
--   admin_apply_pack_schedules.
-- Cambia: admin_pack_type_usage y admin_delete_pack_type SOLO para contar las
-- reglas y programaciones que usan el tipo de sobre.
-- NO toca redeem_code ni open_pack_for_user (claim_scheduled_pack la llama, así
-- que las medallas se evalúan igual que en un canje).
--
-- Decisiones:
--   * Las filas de cada jugador se crean al guardar o activar la regla (una sola
--     transacción e idempotente). Las cuentas nuevas, al entrar, contando desde
--     su registro. El jugador no ve nada de una regla antes de su fecha de inicio.
--   * Quitar una programación la marca (removed_at); sigue contando en el índice
--     único, así que nunca se vuelve a crear sola.
--   * Apagar una regla detiene la acumulación de sus filas; lo guardado se puede
--     reclamar y al encender no se repone el tiempo apagado.
--   * Quitar a un patron pausa sus filas de reglas de patrons; al volver, solo se
--     reactivan las que pausó esa acción.
--   * El jugador no lee pack_rule_players ni pack_rule_claims (la nota del admin
--     está ahí): ve sus sobres por get_my_pack_schedules. Las reglas sí las lee.
--
-- Rollback: supabase/rollback/sobres_automaticos_rollback.sql
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase
-- (primero en el proyecto de pruebas), con «Run».
-- ============================================================================

begin;

do $previas$
begin
  if to_regprocedure('public.open_pack_for_user(uuid, uuid)') is null then
    raise exception 'Falta open_pack_for_user (actualización 1.2). Se deshace todo.';
  end if;
  if to_regprocedure('public.admin_pack_type_usage(uuid)') is null then
    raise exception 'Falta la migración de eliminar/archivar tipos de sobre (1.6.D). Se deshace todo.';
  end if;
end
$previas$;

-- ----------------------------------------------------------------------------
-- Columnas nuevas.
-- ----------------------------------------------------------------------------
alter table public.profiles add column is_patron boolean not null default false;
comment on column public.profiles.is_patron is
  'Patron del podcast. Solo lo cambia un admin (set_patron): el jugador no puede escribir esta columna.';

alter table public.game_settings
  add column schedule_timezone text not null default 'America/Bogota'
    constraint game_settings_schedule_timezone_valid check (length(btrim(schedule_timezone)) > 0);
comment on column public.game_settings.schedule_timezone is
  'Zona horaria de los sobres automáticos (las fechas mensuales son a las 00:00 de esta zona). El resto del juego no la usa.';

-- ----------------------------------------------------------------------------
-- Tablas.
-- ----------------------------------------------------------------------------
create table public.pack_rules (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(btrim(name)) between 1 and 80),
  -- Sin ON DELETE: la base se niega a borrar un tipo de sobre en uso.
  pack_type_id uuid not null references public.pack_types (id),
  audience text not null check (audience in ('everyone', 'patrons', 'list')),
  cadence text not null check (cadence in ('monthly', 'every_days')),
  day_of_month integer check (day_of_month between 1 and 28),
  every_days integer check (every_days between 1 and 3650),
  quantity integer not null default 1 check (quantity between 1 and 1000),
  max_stored integer check (max_stored >= 1),
  first_immediately boolean not null default false,
  apply_to_existing boolean not null default false,
  starts_on date,
  is_active boolean not null default true,
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  -- Última vez que quedó activa (hora del juego): quien se registró mientras estaba apagada no recibe ese tiempo.
  activated_at timestamptz not null default now(),
  constraint pack_rules_cadence_value check (
    (cadence = 'monthly' and day_of_month is not null and every_days is null)
    or (cadence = 'every_days' and every_days is not null and day_of_month is null)),
  constraint pack_rules_first_immediately check (not first_immediately or audience in ('everyone', 'patrons')),
  constraint pack_rules_apply_to_existing check (not apply_to_existing or audience = 'everyone')
);
comment on table public.pack_rules is 'Reglas de sobres automáticos: a quién le llegan cuántos sobres de qué tipo y cuándo.';

create table public.pack_rule_players (
  id uuid primary key default gen_random_uuid(),
  -- Null = programación personalizada creada a mano.
  rule_id uuid references public.pack_rules (id),
  user_id uuid not null references public.profiles (id) on delete cascade,
  pack_type_id uuid not null references public.pack_types (id),
  cadence text not null check (cadence in ('monthly', 'every_days')),
  day_of_month integer check (day_of_month between 1 and 28),
  every_days integer check (every_days between 1 and 3650),
  quantity integer not null default 1 check (quantity between 1 and 1000),
  max_stored integer check (max_stored >= 1),
  stored_count integer not null default 0 check (stored_count >= 0),
  next_due_at timestamptz not null,
  is_active boolean not null default true,
  -- Pausada porque se le quitó el patron: es la única que se reactiva sola al volver.
  paused_by_patron boolean not null default false,
  -- Quitada por un admin. La fila se queda para que la regla no la vuelva a crear.
  removed_at timestamptz,
  note text check (length(note) <= 300),
  created_at timestamptz not null default now(),
  created_by uuid references public.profiles (id) on delete set null,
  constraint pack_rule_players_cadence_value check (
    (cadence = 'monthly' and day_of_month is not null and every_days is null)
    or (cadence = 'every_days' and every_days is not null and day_of_month is null))
);
comment on table public.pack_rule_players is 'El contador de sobres automáticos de cada jugador, por regla o personalizado.';

-- Incluye a propósito las filas quitadas.
create unique index pack_rule_players_rule_user on public.pack_rule_players (rule_id, user_id) where rule_id is not null;
create index pack_rule_players_user on public.pack_rule_players (user_id);
create index pack_rule_players_pack_type on public.pack_rule_players (pack_type_id);

create table public.pack_rule_claims (
  id uuid primary key default gen_random_uuid(),
  player_row_id uuid not null references public.pack_rule_players (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  claimed_at timestamptz not null default now()
);
comment on table public.pack_rule_claims is 'Cada sobre automático reclamado. Independiente de los canjes de códigos.';

create index pack_rule_claims_user on public.pack_rule_claims (user_id);
create index pack_rule_claims_row on public.pack_rule_claims (player_row_id);

alter table public.pack_rules enable row level security;
alter table public.pack_rule_players enable row level security;
alter table public.pack_rule_claims enable row level security;

-- Solo las reglas tienen política de lectura. Las programaciones y los reclamos quedan con RLS y SIN política, y sin
-- GRANT: ni las filas propias. Todo lo del jugador pasa por funciones SECURITY DEFINER.
create policy pack_rules_select on public.pack_rules for select to authenticated using (true);

revoke all on table public.pack_rules, public.pack_rule_players, public.pack_rule_claims from public, anon, authenticated;
grant select on table public.pack_rules to authenticated;
grant all on table public.pack_rules, public.pack_rule_players, public.pack_rule_claims to service_role;

-- ----------------------------------------------------------------------------
-- Internas: fechas.
-- ----------------------------------------------------------------------------
-- La siguiente fecha estrictamente posterior a la de referencia.
create or replace function public.pack_schedule_next(p_cadence text, p_day_of_month integer, p_every_days integer, p_ref timestamptz)
returns timestamptz
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_tz text;
  v_local timestamp;
  v_next timestamp;
begin
  select schedule_timezone into v_tz from public.game_settings where id = true;
  v_tz := coalesce(v_tz, 'America/Bogota');
  v_local := p_ref at time zone v_tz;
  if p_cadence = 'every_days' then
    return (v_local + make_interval(days => p_every_days)) at time zone v_tz;
  end if;
  v_next := date_trunc('month', v_local) + make_interval(days => p_day_of_month - 1);
  if (v_next at time zone v_tz) <= p_ref then
    v_next := v_next + interval '1 month';
  end if;
  return v_next at time zone v_tz;
end;
$$;

-- Cuándo llega el primer sobre de una fila que sale de una regla. p_base: desde cuándo le corresponde.
create or replace function public.pack_schedule_first(
  p_cadence text, p_day_of_month integer, p_every_days integer, p_first_immediately boolean, p_starts_on date, p_base timestamptz)
returns timestamptz
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_tz text;
  v_start timestamptz;
begin
  select schedule_timezone into v_tz from public.game_settings where id = true;
  v_tz := coalesce(v_tz, 'America/Bogota');
  if p_starts_on is not null then
    v_start := p_starts_on::timestamp at time zone v_tz;
  end if;

  if v_start is not null and v_start > p_base then
    if p_first_immediately then
      return v_start;
    end if;
    -- En las mensuales, el propio día de inicio cuenta si es el día del mes.
    return public.pack_schedule_next(p_cadence, p_day_of_month, p_every_days,
      case when p_cadence = 'monthly' then v_start - interval '1 microsecond' else v_start end);
  end if;

  if p_first_immediately then
    return p_base;
  end if;
  return public.pack_schedule_next(p_cadence, p_day_of_month, p_every_days, p_base);
end;
$$;

-- Suma los sobres que ya vencieron. No acumula si la fila está quitada o pausada, o su regla apagada.
create or replace function public.pack_schedule_accumulate(p_row_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.pack_rule_players%rowtype;
  v_now timestamptz := public.game_now();
  v_stored integer;
  v_next timestamptz;
  v_turns integer := 0;
begin
  select * into v_row from public.pack_rule_players where id = p_row_id for update;
  if not found or v_row.removed_at is not null or not v_row.is_active then
    return;
  end if;
  if v_row.rule_id is not null and not exists (select 1 from public.pack_rules r where r.id = v_row.rule_id and r.is_active) then
    return;
  end if;

  v_stored := v_row.stored_count;
  v_next := v_row.next_due_at;
  while v_next <= v_now and v_turns < 240 loop
    if v_row.max_stored is null then
      v_stored := v_stored + v_row.quantity;
    else
      -- Lo que exceda del máximo se pierde; bajar el máximo no quita lo ya guardado.
      v_stored := greatest(v_stored, least(v_stored + v_row.quantity, v_row.max_stored));
    end if;
    v_next := public.pack_schedule_next(v_row.cadence, v_row.day_of_month, v_row.every_days, v_next);
    v_turns := v_turns + 1;
  end loop;

  if v_turns > 0 then
    update public.pack_rule_players set stored_count = v_stored, next_due_at = v_next where id = p_row_id;
  end if;
end;
$$;

-- Pasa la siguiente fecha al futuro sin dar nada (al reactivar).
create or replace function public.pack_schedule_skip_past(p_row_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.pack_rule_players%rowtype;
  v_now timestamptz := public.game_now();
  v_next timestamptz;
  v_turns integer := 0;
begin
  select * into v_row from public.pack_rule_players where id = p_row_id for update;
  if not found then
    return;
  end if;
  v_next := v_row.next_due_at;
  while v_next <= v_now and v_turns < 20000 loop
    v_next := public.pack_schedule_next(v_row.cadence, v_row.day_of_month, v_row.every_days, v_next);
    v_turns := v_turns + 1;
  end loop;
  if v_turns > 0 then
    update public.pack_rule_players set next_due_at = v_next where id = p_row_id;
  end if;
end;
$$;

-- Crea las filas que faltan según las reglas activas (nunca las de audiencia «lista») y devuelve las nuevas.
-- p_rule_id / p_user_id / p_audience: null = todas. p_since: desde cuándo le corresponde; null = desde que se
-- registró o desde que la regla quedó activa (lo que sea más reciente).
create or replace function public.pack_rule_create_rows(p_rule_id uuid, p_user_id uuid, p_since timestamptz, p_audience text default null)
returns uuid[]
language plpgsql
security definer
set search_path = public
as $$
declare
  r record;
  v_new uuid;
  v_ids uuid[] := '{}';
begin
  for r in
    select pr.id as rule_id, pr.pack_type_id, pr.cadence, pr.day_of_month, pr.every_days, pr.quantity, pr.max_stored,
           pr.first_immediately, pr.starts_on, pr.activated_at, p.id as user_id, p.created_at as registered_at
    from public.pack_rules pr
    cross join public.profiles p
    where pr.is_active
      and (p_rule_id is null or pr.id = p_rule_id)
      and (p_user_id is null or p.id = p_user_id)
      and (p_audience is null or pr.audience = p_audience)
      and ((pr.audience = 'everyone' and (pr.apply_to_existing or p.created_at > pr.created_at))
        or (pr.audience = 'patrons' and p.is_patron))
      and not exists (select 1 from public.pack_rule_players x where x.rule_id = pr.id and x.user_id = p.id)
    order by pr.sort_order, pr.created_at, p.id
  loop
    insert into public.pack_rule_players
      (rule_id, user_id, pack_type_id, cadence, day_of_month, every_days, quantity, max_stored, next_due_at)
    values
      (r.rule_id, r.user_id, r.pack_type_id, r.cadence, r.day_of_month, r.every_days, r.quantity, r.max_stored,
       public.pack_schedule_first(r.cadence, r.day_of_month, r.every_days, r.first_immediately, r.starts_on,
                                  coalesce(p_since, least(greatest(r.registered_at, r.activated_at), public.game_now()))))
    on conflict (rule_id, user_id) where rule_id is not null do nothing
    returning id into v_new;

    if v_new is not null then
      perform public.pack_schedule_accumulate(v_new);
      v_ids := array_append(v_ids, v_new);
    end if;
  end loop;
  return v_ids;
end;
$$;

-- ----------------------------------------------------------------------------
-- Jugador.
-- ----------------------------------------------------------------------------
create or replace function public.get_my_pack_schedules()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_tz text;
  v_today date;
  v_id uuid;
begin
  if v_user_id is null then
    raise exception 'Tienes que iniciar sesión.';
  end if;

  perform public.pack_rule_create_rows(null, v_user_id, null);
  for v_id in
    select id from public.pack_rule_players
    where user_id = v_user_id and removed_at is null and next_due_at <= public.game_now()
    order by id
  loop
    perform public.pack_schedule_accumulate(v_id);
  end loop;

  select schedule_timezone into v_tz from public.game_settings where id = true;
  v_tz := coalesce(v_tz, 'America/Bogota');
  v_today := (public.game_now() at time zone v_tz)::date;

  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', x.id,
      'pack_type_name', x.pack_type_name,
      'pack_image_url', x.image_url,
      'skin', x.skin,
      'stored_count', x.stored_count,
      'cadence', x.cadence,
      'day_of_month', x.day_of_month,
      'every_days', x.every_days,
      -- Sin fecha si está pausada o su regla apagada.
      'next_due_at', case when x.running then x.next_due_at end,
      'next_due_day', case when x.running then (x.next_due_at at time zone v_tz)::date end,
      'days_left', case when x.running then (x.next_due_at at time zone v_tz)::date - v_today end
    ) order by (x.stored_count > 0) desc, x.next_due_at, x.id)
    from (
      select s.id, s.stored_count, s.cadence, s.day_of_month, s.every_days, s.next_due_at,
             pt.name as pack_type_name, pt.image_url, pt.skin, pr.starts_on,
             s.is_active and coalesce(pr.is_active, true) as running
      from public.pack_rule_players s
      join public.pack_types pt on pt.id = s.pack_type_id
      left join public.pack_rules pr on pr.id = s.rule_id
      where s.user_id = v_user_id and s.removed_at is null
    ) x
    where x.stored_count > 0 or (x.running and (x.starts_on is null or x.starts_on <= v_today))
  ), '[]'::jsonb);
end;
$$;

create or replace function public.claim_scheduled_pack(p_player_row_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_row public.pack_rule_players%rowtype;
  v_claim_id uuid;
  v_result jsonb;
begin
  if v_user_id is null then
    raise exception 'Tienes que iniciar sesión para abrir un sobre.';
  end if;
  if public.is_banned(v_user_id) then
    raise exception 'Tu cuenta está inhabilitada temporalmente y no puede abrir sobres.';
  end if;

  -- El bloqueo hace que dos pestañas pasen de a una.
  select * into v_row from public.pack_rule_players where id = p_player_row_id and user_id = v_user_id for update;
  if not found or v_row.removed_at is not null then
    raise exception 'Ese sobre no existe.';
  end if;

  perform public.pack_schedule_accumulate(p_player_row_id);
  select * into v_row from public.pack_rule_players where id = p_player_row_id;
  if v_row.stored_count < 1 then
    raise exception 'No tienes sobres listos para abrir.';
  end if;

  update public.pack_rule_players set stored_count = stored_count - 1 where id = p_player_row_id;
  insert into public.pack_rule_claims (player_row_id, user_id, claimed_at)
  values (p_player_row_id, v_user_id, public.game_now())
  returning id into v_claim_id;

  -- Si la entrega falla, se deshace todo y el sobre sigue guardado.
  v_result := public.open_pack_for_user(v_user_id, v_row.pack_type_id);

  return v_result || jsonb_build_object('claim_id', v_claim_id, 'stored_count', v_row.stored_count - 1);
end;
$$;

-- ----------------------------------------------------------------------------
-- Internas del admin.
-- ----------------------------------------------------------------------------
create or replace function public.pack_admin_check(p_admin_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not exists (select 1 from public.profiles where id = p_admin_id and is_admin) then
    raise exception 'No autorizado: se requiere acceso de administrador.';
  end if;
end;
$$;

-- Valida lo que comparten reglas y programaciones. p_new_type: se está eligiendo ese tipo de sobre ahora (un
-- archivado se puede conservar, pero no elegir).
create or replace function public.pack_schedule_check(
  p_pack_type_id uuid, p_new_type boolean, p_cadence text, p_day_of_month integer, p_every_days integer, p_quantity integer, p_max_stored integer)
returns void
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_archived timestamptz;
begin
  select archived_at into v_archived from public.pack_types where id = p_pack_type_id;
  if not found then
    raise exception 'Elige un tipo de sobre.';
  end if;
  if p_new_type and v_archived is not null then
    raise exception 'Ese tipo de sobre está archivado.';
  end if;
  if p_cadence is null or p_cadence not in ('monthly', 'every_days') then
    raise exception 'Elige cuándo llega: un día del mes o cada cierta cantidad de días.';
  end if;
  if p_cadence = 'monthly' and (p_day_of_month is null or p_day_of_month not between 1 and 28) then
    raise exception 'El día del mes va de 1 a 28.';
  end if;
  if p_cadence = 'every_days' and (p_every_days is null or p_every_days not between 1 and 3650) then
    raise exception 'La cantidad de días va de 1 a 3650.';
  end if;
  if p_quantity is null or p_quantity not between 1 and 1000 then
    raise exception 'La cantidad de sobres va de 1 a 1000.';
  end if;
  if p_max_stored is not null and p_max_stored < 1 then
    raise exception 'El máximo acumulado es 1 o más, o sin límite.';
  end if;
end;
$$;

-- Correos en minúsculas, sin espacios ni repetidos; máximo 500 por operación.
create or replace function public.pack_clean_emails(p_emails text[])
returns text[]
language plpgsql
immutable
set search_path = public
as $$
declare
  v_emails text[];
begin
  select coalesce(array_agg(distinct e order by e), '{}') into v_emails
  from (select lower(btrim(x)) as e from unnest(coalesce(p_emails, '{}'::text[])) as x) s
  where e <> '';
  if cardinality(v_emails) > 500 then
    raise exception 'Máximo 500 correos por operación.';
  end if;
  return v_emails;
end;
$$;

-- ----------------------------------------------------------------------------
-- Admin: reglas.
-- ----------------------------------------------------------------------------
-- Crea o edita una regla y crea las filas de quienes correspondan, todo en una transacción. p_rule_id lo genera el
-- formulario: guardar dos veces no duplica. p_dry_run hace lo mismo y lo deshace, para avisar con el número exacto.
-- Editar una regla no cambia las filas que ya existen.
create or replace function public.admin_save_pack_rule(
  p_admin_id uuid, p_rule_id uuid, p_data jsonb, p_emails text[] default null, p_dry_run boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_old public.pack_rules%rowtype;
  v_found boolean;
  v_name text := btrim(coalesce(p_data ->> 'name', ''));
  v_pack uuid := nullif(p_data ->> 'pack_type_id', '')::uuid;
  v_audience text := p_data ->> 'audience';
  v_cadence text := p_data ->> 'cadence';
  v_day integer := nullif(p_data ->> 'day_of_month', '')::integer;
  v_every integer := nullif(p_data ->> 'every_days', '')::integer;
  v_quantity integer := coalesce(nullif(p_data ->> 'quantity', '')::integer, 1);
  v_max integer := nullif(p_data ->> 'max_stored', '')::integer;
  v_first boolean := coalesce((p_data ->> 'first_immediately')::boolean, false);
  v_existing boolean := coalesce((p_data ->> 'apply_to_existing')::boolean, false);
  v_starts date := nullif(p_data ->> 'starts_on', '')::date;
  v_active boolean := coalesce((p_data ->> 'is_active')::boolean, true);
  v_sort integer := coalesce(nullif(p_data ->> 'sort_order', '')::integer, 0);
  v_emails text[] := public.pack_clean_emails(p_emails);
  v_not_found text[] := '{}';
  v_ids uuid[] := '{}';
  v_restored uuid[] := '{}';
  v_id uuid;
  v_user uuid;
  v_immediate integer := 0;
  v_total integer := 0;
begin
  perform public.pack_admin_check(p_admin_id);
  perform pg_advisory_xact_lock(hashtext('pack_schedules_admin'));
  if p_rule_id is null then
    raise exception 'Falta el identificador de la regla.';
  end if;
  if length(v_name) not between 1 and 80 then
    raise exception 'El nombre va de 1 a 80 caracteres.';
  end if;
  if v_audience is null or v_audience not in ('everyone', 'patrons', 'list') then
    raise exception 'Elige para quién es la regla.';
  end if;
  v_day := case when v_cadence = 'monthly' then v_day end;
  v_every := case when v_cadence = 'every_days' then v_every end;
  v_first := v_first and v_audience in ('everyone', 'patrons');
  v_existing := v_existing and v_audience = 'everyone';

  begin
    select * into v_old from public.pack_rules where id = p_rule_id for update;
    v_found := found;
    perform public.pack_schedule_check(v_pack, not v_found or v_old.pack_type_id is distinct from v_pack,
                                       v_cadence, v_day, v_every, v_quantity, v_max);

    if v_found and v_old.is_active and not v_active then
      -- Antes de apagarla se guarda lo que ya había vencido.
      for v_id in select id from public.pack_rule_players where rule_id = p_rule_id and removed_at is null order by id loop
        perform public.pack_schedule_accumulate(v_id);
      end loop;
    end if;

    if v_found then
      update public.pack_rules set
        name = v_name, pack_type_id = v_pack, audience = v_audience, cadence = v_cadence, day_of_month = v_day,
        every_days = v_every, quantity = v_quantity, max_stored = v_max, first_immediately = v_first,
        apply_to_existing = v_existing, starts_on = v_starts, is_active = v_active, sort_order = v_sort,
        activated_at = case when v_active and not v_old.is_active then public.game_now() else activated_at end
      where id = p_rule_id;
      if v_active and not v_old.is_active then
        for v_id in select id from public.pack_rule_players where rule_id = p_rule_id and removed_at is null order by id loop
          perform public.pack_schedule_skip_past(v_id);
        end loop;
      end if;
    else
      insert into public.pack_rules
        (id, name, pack_type_id, audience, cadence, day_of_month, every_days, quantity, max_stored, first_immediately,
         apply_to_existing, starts_on, is_active, sort_order, activated_at)
      values
        (p_rule_id, v_name, v_pack, v_audience, v_cadence, v_day, v_every, v_quantity, v_max, v_first,
         v_existing, v_starts, v_active, v_sort, public.game_now());
    end if;

    if v_active then
      v_ids := public.pack_rule_create_rows(p_rule_id, null, public.game_now());
    end if;

    if v_audience = 'list' and cardinality(v_emails) > 0 then
      select coalesce(array_agg(e order by e), '{}') into v_not_found
      from unnest(v_emails) as e
      where not exists (select 1 from auth.users u join public.profiles p on p.id = u.id where lower(u.email) = e);

      for v_user in
        select p.id from auth.users u join public.profiles p on p.id = u.id where lower(u.email) = any (v_emails) order by p.id
      loop
        -- Volver a pegar el correo de alguien a quien se le quitó la programación la devuelve (es a propósito, no sola).
        update public.pack_rule_players set
          removed_at = null, is_active = true, stored_count = 0, pack_type_id = v_pack, cadence = v_cadence,
          day_of_month = v_day, every_days = v_every, quantity = v_quantity, max_stored = v_max,
          next_due_at = public.pack_schedule_first(v_cadence, v_day, v_every, false, v_starts, public.game_now())
        where rule_id = p_rule_id and user_id = v_user and removed_at is not null
        returning id into v_id;
        if v_id is not null then
          v_restored := array_append(v_restored, v_id);
          continue;
        end if;

        insert into public.pack_rule_players
          (rule_id, user_id, pack_type_id, cadence, day_of_month, every_days, quantity, max_stored, next_due_at, created_by)
        values
          (p_rule_id, v_user, v_pack, v_cadence, v_day, v_every, v_quantity, v_max,
           public.pack_schedule_first(v_cadence, v_day, v_every, false, v_starts, public.game_now()), p_admin_id)
        on conflict (rule_id, user_id) where rule_id is not null do nothing
        returning id into v_id;
        if v_id is not null then
          v_ids := array_append(v_ids, v_id);
        end if;
      end loop;
    end if;

    select count(*) into v_immediate from public.pack_rule_players where id = any (v_ids) and stored_count > 0;
    select count(*) into v_total from public.pack_rule_players where rule_id = p_rule_id and removed_at is null;

    if p_dry_run then
      raise exception using errcode = 'PDRY1';
    end if;
  exception
    when sqlstate 'PDRY1' then
      null;
  end;

  return jsonb_build_object(
    'rule_id', p_rule_id,
    'dry_run', p_dry_run,
    'new_players', cardinality(v_ids) + cardinality(v_restored),
    'immediate', v_immediate,
    'total_players', v_total,
    'not_found', to_jsonb(v_not_found));
end;
$$;

-- ----------------------------------------------------------------------------
-- Admin: patrons.
-- ----------------------------------------------------------------------------
create or replace function public.set_patron(p_admin_id uuid, p_user_ids uuid[], p_es_patron boolean)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_changed integer := 0;
  v_paused integer := 0;
  v_resumed integer := 0;
  v_ids uuid[] := '{}';
  v_id uuid;
  v_user uuid;
begin
  perform public.pack_admin_check(p_admin_id);
  perform pg_advisory_xact_lock(hashtext('pack_schedules_admin'));
  if p_es_patron is null then
    raise exception 'Falta decir si quedan como patrons o no.';
  end if;

  if p_es_patron then
    update public.profiles set is_patron = true where id = any (p_user_ids) and not is_patron;
    get diagnostics v_changed = row_count;

    for v_id in
      select s.id from public.pack_rule_players s
      join public.pack_rules r on r.id = s.rule_id and r.audience = 'patrons'
      where s.user_id = any (p_user_ids) and s.paused_by_patron and s.removed_at is null
      order by s.id
    loop
      perform public.pack_schedule_skip_past(v_id);
      update public.pack_rule_players set is_active = true, paused_by_patron = false where id = v_id;
      v_resumed := v_resumed + 1;
    end loop;

    for v_user in select id from public.profiles where id = any (p_user_ids) order by id loop
      v_ids := v_ids || public.pack_rule_create_rows(null, v_user, public.game_now(), 'patrons');
    end loop;
  else
    for v_id in
      select s.id from public.pack_rule_players s
      join public.pack_rules r on r.id = s.rule_id and r.audience = 'patrons'
      where s.user_id = any (p_user_ids) and s.is_active and s.removed_at is null
      order by s.id
    loop
      -- Lo que ya había vencido se queda guardado.
      perform public.pack_schedule_accumulate(v_id);
      update public.pack_rule_players set is_active = false, paused_by_patron = true where id = v_id;
      v_paused := v_paused + 1;
    end loop;

    update public.profiles set is_patron = false where id = any (p_user_ids) and is_patron;
    get diagnostics v_changed = row_count;
  end if;

  return jsonb_build_object(
    'changed', v_changed,
    'created', cardinality(v_ids),
    'resumed', v_resumed,
    'paused', v_paused);
end;
$$;

-- «Reemplazar la lista»: los indicados quedan como patrons y todos los demás dejan de serlo.
create or replace function public.admin_replace_patrons(p_admin_id uuid, p_user_ids uuid[], p_dry_run boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_enter uuid[];
  v_leave uuid[];
  v_stay integer;
begin
  perform public.pack_admin_check(p_admin_id);
  perform pg_advisory_xact_lock(hashtext('pack_schedules_admin'));
  -- Una lista vacía (o de correos mal escritos) dejaría a todos sin patron.
  if not exists (select 1 from public.profiles where id = any (p_user_ids)) then
    raise exception 'La lista no tiene ninguna cuenta. Para quitar patrons usa «Quitar de patrons».';
  end if;

  select coalesce(array_agg(id), '{}') into v_enter from public.profiles where id = any (p_user_ids) and not is_patron;
  select coalesce(array_agg(id), '{}') into v_leave from public.profiles where is_patron and not (id = any (p_user_ids));
  select count(*) into v_stay from public.profiles where id = any (p_user_ids) and is_patron;

  if not p_dry_run then
    if cardinality(v_leave) > 0 then
      perform public.set_patron(p_admin_id, v_leave, false);
    end if;
    -- Se llama con toda la lista: completa las filas de quien ya era patron y le faltara alguna.
    perform public.set_patron(p_admin_id, p_user_ids, true);
  end if;

  return jsonb_build_object('entering', cardinality(v_enter), 'leaving', cardinality(v_leave), 'staying', v_stay, 'dry_run', p_dry_run);
end;
$$;

-- ----------------------------------------------------------------------------
-- Admin: jugadores.
-- ----------------------------------------------------------------------------
create or replace function public.admin_lookup_emails(p_admin_id uuid, p_emails text[], p_pack_type_id uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_emails text[];
begin
  perform public.pack_admin_check(p_admin_id);
  v_emails := public.pack_clean_emails(p_emails);

  return jsonb_build_object(
    'found', coalesce((
      select jsonb_agg(jsonb_build_object(
        'user_id', p.id,
        'email', lower(u.email),
        'name', p.display_name,
        'player_code', p.player_code,
        'is_patron', p.is_patron,
        'has_schedule', p_pack_type_id is not null and exists (
          select 1 from public.pack_rule_players s
          where s.user_id = p.id and s.pack_type_id = p_pack_type_id and s.removed_at is null)
      ) order by lower(u.email))
      from auth.users u join public.profiles p on p.id = u.id
      where lower(u.email) = any (v_emails)), '[]'::jsonb),
    'not_found', coalesce((
      select jsonb_agg(e order by e) from unnest(v_emails) as e
      where not exists (select 1 from auth.users u join public.profiles p on p.id = u.id where lower(u.email) = e)), '[]'::jsonb));
end;
$$;

-- Todas las programaciones sin las quitadas, con los contadores al día.
create or replace function public.admin_list_pack_schedules(p_admin_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tz text;
  v_id uuid;
begin
  perform public.pack_admin_check(p_admin_id);
  for v_id in
    select id from public.pack_rule_players where removed_at is null and next_due_at <= public.game_now() order by id
  loop
    perform public.pack_schedule_accumulate(v_id);
  end loop;

  select schedule_timezone into v_tz from public.game_settings where id = true;
  v_tz := coalesce(v_tz, 'America/Bogota');

  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', s.id,
      'user_id', s.user_id,
      'name', p.display_name,
      'player_code', p.player_code,
      'email', lower(u.email),
      'rule_id', s.rule_id,
      'rule_name', r.name,
      'rule_active', r.is_active,
      'pack_type_id', s.pack_type_id,
      'pack_type_name', pt.name,
      'cadence', s.cadence,
      'day_of_month', s.day_of_month,
      'every_days', s.every_days,
      'quantity', s.quantity,
      'max_stored', s.max_stored,
      'stored_count', s.stored_count,
      'next_due_at', s.next_due_at,
      'next_due_day', (s.next_due_at at time zone v_tz)::date,
      'is_active', s.is_active,
      'paused_by_patron', s.paused_by_patron,
      'note', s.note
    ) order by lower(coalesce(p.display_name, '')), lower(u.email), pt.name, s.id)
    from public.pack_rule_players s
    join public.profiles p on p.id = s.user_id
    join auth.users u on u.id = s.user_id
    join public.pack_types pt on pt.id = s.pack_type_id
    left join public.pack_rules r on r.id = s.rule_id
    where s.removed_at is null), '[]'::jsonb);
end;
$$;

-- Edita una o muchas programaciones. p_patch solo trae lo que cambia: pack_type_id, cadence, day_of_month,
-- every_days, quantity, max_stored (null = sin límite), is_active, note.
create or replace function public.admin_update_pack_schedules(p_admin_id uuid, p_row_ids uuid[], p_patch jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.pack_rule_players%rowtype;
  v_id uuid;
  v_key text;
  v_pack uuid;
  v_cadence text;
  v_day integer;
  v_every integer;
  v_quantity integer;
  v_max integer;
  v_active boolean;
  v_note text;
  v_count integer := 0;
begin
  perform public.pack_admin_check(p_admin_id);
  perform pg_advisory_xact_lock(hashtext('pack_schedules_admin'));
  for v_key in select jsonb_object_keys(coalesce(p_patch, '{}'::jsonb)) loop
    if v_key not in ('pack_type_id', 'cadence', 'day_of_month', 'every_days', 'quantity', 'max_stored', 'is_active', 'note') then
      raise exception 'No se puede cambiar «%».', v_key;
    end if;
  end loop;

  for v_id in
    select id from public.pack_rule_players where id = any (p_row_ids) and removed_at is null order by id
  loop
    -- Lo vencido se guarda con los valores de antes.
    perform public.pack_schedule_accumulate(v_id);
    select * into v_row from public.pack_rule_players where id = v_id for update;

    v_pack := coalesce(nullif(p_patch ->> 'pack_type_id', '')::uuid, v_row.pack_type_id);
    v_cadence := coalesce(p_patch ->> 'cadence', v_row.cadence);
    v_day := case when v_cadence = 'monthly' then coalesce(nullif(p_patch ->> 'day_of_month', '')::integer, v_row.day_of_month) end;
    v_every := case when v_cadence = 'every_days' then coalesce(nullif(p_patch ->> 'every_days', '')::integer, v_row.every_days) end;
    v_quantity := coalesce(nullif(p_patch ->> 'quantity', '')::integer, v_row.quantity);
    v_max := case when p_patch ? 'max_stored' then nullif(p_patch ->> 'max_stored', '')::integer else v_row.max_stored end;
    v_active := coalesce((p_patch ->> 'is_active')::boolean, v_row.is_active);
    v_note := case when p_patch ? 'note' then nullif(btrim(coalesce(p_patch ->> 'note', '')), '') else v_row.note end;
    if length(v_note) > 300 then
      raise exception 'La nota admite hasta 300 caracteres.';
    end if;
    perform public.pack_schedule_check(v_pack, v_pack is distinct from v_row.pack_type_id, v_cadence, v_day, v_every, v_quantity, v_max);

    update public.pack_rule_players set
      pack_type_id = v_pack, cadence = v_cadence, day_of_month = v_day, every_days = v_every, quantity = v_quantity,
      max_stored = v_max, is_active = v_active, note = v_note,
      paused_by_patron = case when p_patch ? 'is_active' then false else paused_by_patron end,
      next_due_at = case
        when v_cadence is distinct from v_row.cadence or v_day is distinct from v_row.day_of_month
             or v_every is distinct from v_row.every_days
          then public.pack_schedule_next(v_cadence, v_day, v_every, public.game_now())
        else next_due_at end
    where id = v_id;

    if v_active and not v_row.is_active then
      perform public.pack_schedule_skip_past(v_id);
    end if;
    v_count := v_count + 1;
  end loop;

  return jsonb_build_object('updated', v_count);
end;
$$;

-- Quita programaciones: los sobres sin reclamar se pierden. p_dry_run solo cuenta, para la confirmación.
create or replace function public.admin_remove_pack_schedules(p_admin_id uuid, p_row_ids uuid[], p_dry_run boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
  v_rows integer;
  v_unclaimed integer;
begin
  perform public.pack_admin_check(p_admin_id);
  perform pg_advisory_xact_lock(hashtext('pack_schedules_admin'));
  for v_id in select id from public.pack_rule_players where id = any (p_row_ids) and removed_at is null order by id loop
    perform public.pack_schedule_accumulate(v_id);
  end loop;

  select count(*), coalesce(sum(stored_count), 0) into v_rows, v_unclaimed
  from public.pack_rule_players where id = any (p_row_ids) and removed_at is null;

  if not p_dry_run then
    update public.pack_rule_players
    set removed_at = public.game_now(), is_active = false, paused_by_patron = false, stored_count = 0
    where id = any (p_row_ids) and removed_at is null;
  end if;

  return jsonb_build_object('removed', v_rows, 'unclaimed', v_unclaimed, 'dry_run', p_dry_run);
end;
$$;

-- Una programación personalizada. p_row_id lo genera el formulario (guardar dos veces no duplica). p_data: lo mismo
-- que una regla, más note y first: 'now' (de inmediato), 'days' (dentro de first_days) o 'schedule' (según la cadencia).
create or replace function public.admin_create_pack_schedule(p_admin_id uuid, p_row_id uuid, p_user_id uuid, p_data jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_pack uuid := nullif(p_data ->> 'pack_type_id', '')::uuid;
  v_cadence text := p_data ->> 'cadence';
  v_day integer := nullif(p_data ->> 'day_of_month', '')::integer;
  v_every integer := nullif(p_data ->> 'every_days', '')::integer;
  v_quantity integer := coalesce(nullif(p_data ->> 'quantity', '')::integer, 1);
  v_max integer := nullif(p_data ->> 'max_stored', '')::integer;
  v_note text := nullif(btrim(coalesce(p_data ->> 'note', '')), '');
  v_first text := coalesce(p_data ->> 'first', 'schedule');
  v_first_days integer := nullif(p_data ->> 'first_days', '')::integer;
  v_due timestamptz;
  v_new uuid;
begin
  perform public.pack_admin_check(p_admin_id);
  perform pg_advisory_xact_lock(hashtext('pack_schedules_admin'));
  if p_row_id is null then
    raise exception 'Falta el identificador de la programación.';
  end if;
  if not exists (select 1 from public.profiles where id = p_user_id) then
    raise exception 'Esa cuenta no existe.';
  end if;
  v_day := case when v_cadence = 'monthly' then v_day end;
  v_every := case when v_cadence = 'every_days' then v_every end;
  perform public.pack_schedule_check(v_pack, true, v_cadence, v_day, v_every, v_quantity, v_max);
  if length(v_note) > 300 then
    raise exception 'La nota admite hasta 300 caracteres.';
  end if;

  if v_first = 'now' then
    v_due := public.game_now();
  elsif v_first = 'days' then
    if v_first_days is null or v_first_days not between 1 and 3650 then
      raise exception 'Escribe dentro de cuántos días llega el primero (1 a 3650).';
    end if;
    v_due := public.game_now() + make_interval(days => v_first_days);
  elsif v_first = 'schedule' then
    v_due := public.pack_schedule_next(v_cadence, v_day, v_every, public.game_now());
  else
    raise exception 'Elige cuándo llega el primer sobre.';
  end if;

  insert into public.pack_rule_players
    (id, user_id, pack_type_id, cadence, day_of_month, every_days, quantity, max_stored, next_due_at, note, created_by)
  values
    (p_row_id, p_user_id, v_pack, v_cadence, v_day, v_every, v_quantity, v_max, v_due, v_note, p_admin_id)
  on conflict (id) do nothing
  returning id into v_new;

  if v_new is not null then
    perform public.pack_schedule_accumulate(v_new);
  end if;

  return jsonb_build_object(
    'created', case when v_new is null then 0 else 1 end,
    'row_id', p_row_id,
    'stored_count', (select stored_count from public.pack_rule_players where id = p_row_id));
end;
$$;

-- Masivo: aplica los mismos valores a muchos jugadores. Quien ya tiene una programación de ese tipo de sobre se
-- actualiza (p_existing = 'update') o se omite ('skip'); a los demás se les crea una personalizada.
create or replace function public.admin_apply_pack_schedules(
  p_admin_id uuid, p_user_ids uuid[], p_data jsonb, p_existing text default 'skip', p_dry_run boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_pack uuid := nullif(p_data ->> 'pack_type_id', '')::uuid;
  v_patch jsonb;
  v_rows uuid[];
  v_user uuid;
  v_new jsonb;
  v_created integer := 0;
  v_updated integer := 0;
  v_skipped integer := 0;
  v_immediate integer := 0;
begin
  perform public.pack_admin_check(p_admin_id);
  perform pg_advisory_xact_lock(hashtext('pack_schedules_admin'));
  if p_existing is null or p_existing not in ('update', 'skip') then
    raise exception 'Elige qué hacer con quien ya tiene una programación.';
  end if;
  if cardinality(coalesce(p_user_ids, '{}')) > 500 then
    raise exception 'Máximo 500 jugadores por operación.';
  end if;

  select coalesce(jsonb_object_agg(key, value), '{}'::jsonb) into v_patch
  from jsonb_each(p_data)
  where key in ('cadence', 'day_of_month', 'every_days', 'quantity', 'max_stored');

  begin
    for v_user in select id from public.profiles where id = any (p_user_ids) order by id loop
      select coalesce(array_agg(id), '{}') into v_rows
      from public.pack_rule_players where user_id = v_user and pack_type_id = v_pack and removed_at is null;

      if cardinality(v_rows) = 0 then
        v_new := public.admin_create_pack_schedule(p_admin_id, gen_random_uuid(), v_user, p_data);
        v_created := v_created + 1;
        if (v_new ->> 'stored_count')::integer > 0 then
          v_immediate := v_immediate + 1;
        end if;
      elsif p_existing = 'update' then
        perform public.admin_update_pack_schedules(p_admin_id, v_rows, v_patch);
        v_updated := v_updated + 1;
      else
        v_skipped := v_skipped + 1;
      end if;
    end loop;

    if p_dry_run then
      raise exception using errcode = 'PDRY1';
    end if;
  exception
    when sqlstate 'PDRY1' then
      null;
  end;

  return jsonb_build_object(
    'created', v_created, 'updated', v_updated, 'skipped', v_skipped, 'immediate', v_immediate, 'dry_run', p_dry_run);
end;
$$;

-- ----------------------------------------------------------------------------
-- Tipos de sobre (1.6.D): igual que en 20261004000000, sumando al conteo las
-- reglas y las programaciones que usan el tipo.
-- ----------------------------------------------------------------------------
create or replace function public.admin_pack_type_usage(p_pack_type_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_archived timestamptz;
  v_codes bigint;
  v_redemptions bigint;
  v_gifts bigint;
  v_active bigint;
  v_rules bigint;
  v_schedules bigint;
begin
  select archived_at into v_archived from public.pack_types where id = p_pack_type_id;
  if not found then
    raise exception 'Ese tipo de sobre no existe.';
  end if;
  select
    (select count(*) from public.codes c where c.pack_type_id = p_pack_type_id),
    (select count(*) from public.redemptions r join public.codes c on c.id = r.code_id where c.pack_type_id = p_pack_type_id),
    (select count(*) from public.gift_batches b
       where b.pack_type_id = p_pack_type_id
          or exists (select 1 from public.gift_batch_packs gp where gp.batch_id = b.id and gp.pack_type_id = p_pack_type_id)),
    (select count(*) from public.codes c
       where c.pack_type_id = p_pack_type_id and c.is_active and c.uses_count < c.max_uses
         and (c.expires_at is null or c.expires_at > public.game_now()))
  into v_codes, v_redemptions, v_gifts, v_active;
  select count(*) into v_rules from public.pack_rules where pack_type_id = p_pack_type_id;
  -- Las quitadas también cuentan: la base no deja borrar el tipo mientras existan.
  select count(*) into v_schedules from public.pack_rule_players where pack_type_id = p_pack_type_id;

  return jsonb_build_object(
    'archived_at', v_archived,
    'codes', v_codes,
    'redemptions', v_redemptions,
    'gift_batches', v_gifts,
    'active_unused_codes', v_active,
    'rules', v_rules,
    'schedules', v_schedules
  );
end;
$$;

revoke execute on function public.admin_pack_type_usage(uuid) from public, anon, authenticated;
grant execute on function public.admin_pack_type_usage(uuid) to service_role;

create or replace function public.admin_delete_pack_type(p_pack_type_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_image text;
  v_codes bigint;
  v_redemptions bigint;
  v_gifts bigint;
  v_active bigint;
  v_rules bigint;
  v_schedules bigint;
begin
  -- Bloquea la fila: un código o regalo nuevo con este sobre tiene que esperar
  -- y, si el sobre se borra, falla en vez de quedar huérfano.
  select image_url into v_image from public.pack_types where id = p_pack_type_id for update;
  if not found then
    raise exception 'Ese tipo de sobre no existe.';
  end if;
  select
    (select count(*) from public.codes c where c.pack_type_id = p_pack_type_id),
    (select count(*) from public.redemptions r join public.codes c on c.id = r.code_id where c.pack_type_id = p_pack_type_id),
    (select count(*) from public.gift_batches b
       where b.pack_type_id = p_pack_type_id
          or exists (select 1 from public.gift_batch_packs gp where gp.batch_id = b.id and gp.pack_type_id = p_pack_type_id)),
    (select count(*) from public.codes c
       where c.pack_type_id = p_pack_type_id and c.is_active and c.uses_count < c.max_uses
         and (c.expires_at is null or c.expires_at > public.game_now()))
  into v_codes, v_redemptions, v_gifts, v_active;
  select count(*) into v_rules from public.pack_rules where pack_type_id = p_pack_type_id;
  select count(*) into v_schedules from public.pack_rule_players where pack_type_id = p_pack_type_id;

  if v_codes > 0 or v_redemptions > 0 or v_gifts > 0 or v_rules > 0 or v_schedules > 0 then
    return jsonb_build_object(
      'deleted', false,
      'codes', v_codes,
      'redemptions', v_redemptions,
      'gift_batches', v_gifts,
      'active_unused_codes', v_active,
      'rules', v_rules,
      'schedules', v_schedules
    );
  end if;

  delete from public.pack_types where id = p_pack_type_id;

  return jsonb_build_object('deleted', true, 'image_url', v_image);
end;
$$;

revoke execute on function public.admin_delete_pack_type(uuid) from public, anon, authenticated;
grant execute on function public.admin_delete_pack_type(uuid) to service_role;

-- ----------------------------------------------------------------------------
-- Permisos de las funciones nuevas.
-- ----------------------------------------------------------------------------
revoke execute on function public.pack_schedule_next(text, integer, integer, timestamptz) from public, anon, authenticated;
revoke execute on function public.pack_schedule_first(text, integer, integer, boolean, date, timestamptz) from public, anon, authenticated;
revoke execute on function public.pack_schedule_accumulate(uuid) from public, anon, authenticated;
revoke execute on function public.pack_schedule_skip_past(uuid) from public, anon, authenticated;
revoke execute on function public.pack_rule_create_rows(uuid, uuid, timestamptz, text) from public, anon, authenticated;
revoke execute on function public.pack_admin_check(uuid) from public, anon, authenticated;
revoke execute on function public.pack_schedule_check(uuid, boolean, text, integer, integer, integer, integer) from public, anon, authenticated;
revoke execute on function public.pack_clean_emails(text[]) from public, anon, authenticated;
revoke execute on function public.get_my_pack_schedules() from public, anon;
revoke execute on function public.claim_scheduled_pack(uuid) from public, anon;
revoke execute on function public.admin_save_pack_rule(uuid, uuid, jsonb, text[], boolean) from public, anon, authenticated;
revoke execute on function public.set_patron(uuid, uuid[], boolean) from public, anon, authenticated;
revoke execute on function public.admin_replace_patrons(uuid, uuid[], boolean) from public, anon, authenticated;
revoke execute on function public.admin_lookup_emails(uuid, text[], uuid) from public, anon, authenticated;
revoke execute on function public.admin_list_pack_schedules(uuid) from public, anon, authenticated;
revoke execute on function public.admin_update_pack_schedules(uuid, uuid[], jsonb) from public, anon, authenticated;
revoke execute on function public.admin_remove_pack_schedules(uuid, uuid[], boolean) from public, anon, authenticated;
revoke execute on function public.admin_create_pack_schedule(uuid, uuid, uuid, jsonb) from public, anon, authenticated;
revoke execute on function public.admin_apply_pack_schedules(uuid, uuid[], jsonb, text, boolean) from public, anon, authenticated;

grant execute on function public.pack_schedule_next(text, integer, integer, timestamptz) to service_role;
grant execute on function public.pack_schedule_first(text, integer, integer, boolean, date, timestamptz) to service_role;
grant execute on function public.pack_schedule_accumulate(uuid) to service_role;
grant execute on function public.pack_schedule_skip_past(uuid) to service_role;
grant execute on function public.pack_rule_create_rows(uuid, uuid, timestamptz, text) to service_role;
grant execute on function public.pack_admin_check(uuid) to service_role;
grant execute on function public.pack_schedule_check(uuid, boolean, text, integer, integer, integer, integer) to service_role;
grant execute on function public.pack_clean_emails(text[]) to service_role;
grant execute on function public.get_my_pack_schedules() to authenticated, service_role;
grant execute on function public.claim_scheduled_pack(uuid) to authenticated, service_role;
grant execute on function public.admin_save_pack_rule(uuid, uuid, jsonb, text[], boolean) to service_role;
grant execute on function public.set_patron(uuid, uuid[], boolean) to service_role;
grant execute on function public.admin_replace_patrons(uuid, uuid[], boolean) to service_role;
grant execute on function public.admin_lookup_emails(uuid, text[], uuid) to service_role;
grant execute on function public.admin_list_pack_schedules(uuid) to service_role;
grant execute on function public.admin_update_pack_schedules(uuid, uuid[], jsonb) to service_role;
grant execute on function public.admin_remove_pack_schedules(uuid, uuid[], boolean) to service_role;
grant execute on function public.admin_create_pack_schedule(uuid, uuid, uuid, jsonb) to service_role;
grant execute on function public.admin_apply_pack_schedules(uuid, uuid[], jsonb, text, boolean) to service_role;

-- ----------------------------------------------------------------------------
-- Verificación: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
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

do $verificar$
declare
  v_tabla text;
  v_fn record;
  v_jugador text[] := array['get_my_pack_schedules', 'claim_scheduled_pack'];
begin
  foreach v_tabla in array array['public.pack_rules', 'public.pack_rule_players', 'public.pack_rule_claims'] loop
    if not (select relrowsecurity from pg_class where oid = v_tabla::regclass)
       or has_table_privilege('anon', v_tabla, 'select')
       -- El jugador solo lee las reglas.
       or has_table_privilege('authenticated', v_tabla, 'select') <> (v_tabla = 'public.pack_rules')
       or has_any_column_privilege('anon', v_tabla, 'select')
       or has_table_privilege('authenticated', v_tabla, 'insert')
       or has_table_privilege('authenticated', v_tabla, 'update')
       or has_table_privilege('authenticated', v_tabla, 'delete')
       or not has_table_privilege('service_role', v_tabla, 'insert') then
      raise exception 'Permisos o RLS incorrectos en %. Se deshace todo.', v_tabla;
    end if;
  end loop;

  for v_fn in
    select p.oid, p.proname from pg_proc p
    where p.pronamespace = 'public'::regnamespace
      and p.proname = any (array['pack_schedule_next', 'pack_schedule_first', 'pack_schedule_accumulate',
        'pack_schedule_skip_past', 'pack_rule_create_rows', 'pack_admin_check', 'pack_schedule_check', 'pack_clean_emails',
        'get_my_pack_schedules', 'claim_scheduled_pack', 'admin_save_pack_rule', 'set_patron', 'admin_replace_patrons',
        'admin_lookup_emails', 'admin_list_pack_schedules', 'admin_update_pack_schedules', 'admin_remove_pack_schedules',
        'admin_create_pack_schedule', 'admin_apply_pack_schedules', 'admin_pack_type_usage', 'admin_delete_pack_type'])
  loop
    if has_function_privilege('anon', v_fn.oid, 'execute')
       or has_function_privilege('authenticated', v_fn.oid, 'execute') <> (v_fn.proname = any (v_jugador))
       or not has_function_privilege('service_role', v_fn.oid, 'execute') then
      raise exception 'Permisos incorrectos en la función %. Se deshace todo.', v_fn.proname;
    end if;
  end loop;

  if has_any_column_privilege('authenticated', 'public.pack_rule_players', 'select')
     or has_any_column_privilege('authenticated', 'public.pack_rule_claims', 'select') then
    raise exception 'El jugador puede leer columnas de las programaciones o de los reclamos. Se deshace todo.';
  end if;

  if has_column_privilege('authenticated', 'public.profiles', 'is_patron', 'update') then
    raise exception 'Un jugador podría marcarse como patron. Se deshace todo.';
  end if;

  if position('evaluate_collection_medals' in pg_get_functiondef('public.open_pack_for_user(uuid, uuid)'::regprocedure)) = 0 then
    raise exception 'open_pack_for_user no está evaluando las medallas. Se deshace todo.';
  end if;
end
$verificar$;

commit;

notify pgrst, 'reload schema';
