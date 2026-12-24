-- ============================================================================
-- PATREON (2.16, parte B): botón «Soy Patreon» con verificación por cruce con el
-- CSV de miembros de Patreon, y sobres por nivel.
--
--   * is_patron es la identidad (medalla y tarjeta); profiles.patron_tier decide
--     los sobres. Toda regla «Solo Patreons» nueva exige un nivel.
--   * Reglas de sobres: día 0 = último día del mes; 0 sobres permitido en las de
--     nivel; «extra» por regla y fecha de reparto (se usa una sola vez).
--   * Tablas nuevas cerradas a anon y authenticated: todo pasa por funciones.
--
-- Cambia funciones existentes: pack_schedule_next, pack_schedule_check,
-- pack_schedule_accumulate, pack_rule_create_rows, get_my_pack_schedules,
-- admin_save_pack_rule, admin_update_pack_schedules, admin_create_pack_schedule
-- y set_patron.
--
-- Rollback: supabase/rollback/patreon_rollback.sql
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase
-- (primero en el proyecto de pruebas), con «Run».
-- ============================================================================

begin;

do $previas$
begin
  if to_regprocedure('public.set_patron(uuid, uuid[], boolean)') is null then
    raise exception 'Faltan los sobres automáticos (20261113000000). Se deshace todo.';
  end if;
  if to_regprocedure('public.medal_evaluate_player(uuid, boolean)') is null then
    raise exception 'Faltan las medallas por familias (20261118000000). Se deshace todo.';
  end if;
  if to_regclass('public.patron_links') is not null then
    raise exception 'La actualización de Patreon ya está corrida. Se deshace todo.';
  end if;
end
$previas$;

-- ----------------------------------------------------------------------------
-- Columnas y restricciones.
-- ----------------------------------------------------------------------------
alter table public.profiles
  add column patron_tier text
    constraint profiles_patron_tier_value check (patron_tier in ('gratis', 'iniciado', 'acolito', 'heraldo'));
comment on column public.profiles.patron_tier is
  'Nivel de Patreon que da sobres (nulo = ninguno). Solo lo cambian funciones; el jugador no puede escribirlo.';

alter table public.pack_rules
  add column patron_tier text
    constraint pack_rules_patron_tier_value check (patron_tier in ('gratis', 'iniciado', 'acolito', 'heraldo'));
alter table public.pack_rules
  add constraint pack_rules_patron_tier_audience check (patron_tier is null or audience = 'patrons');

alter table public.pack_rules drop constraint pack_rules_day_of_month_check;
alter table public.pack_rules add constraint pack_rules_day_of_month_check check (day_of_month between 0 and 28);
alter table public.pack_rules drop constraint pack_rules_quantity_check;
alter table public.pack_rules add constraint pack_rules_quantity_check check (quantity between 0 and 1000);
alter table public.pack_rules add constraint pack_rules_quantity_zero check (quantity >= 1 or patron_tier is not null);

alter table public.pack_rule_players drop constraint pack_rule_players_day_of_month_check;
alter table public.pack_rule_players add constraint pack_rule_players_day_of_month_check check (day_of_month between 0 and 28);
alter table public.pack_rule_players drop constraint pack_rule_players_quantity_check;
alter table public.pack_rule_players add constraint pack_rule_players_quantity_check check (quantity between 0 and 1000);

alter table public.game_settings
  add column patreon_message_url text
    constraint game_settings_patreon_url_valid check (
      patreon_message_url is null
      or (patreon_message_url ~ '^https://[^[:space:]]+$' and char_length(patreon_message_url) <= 500)),
  add column patreon_message_template text not null
    default 'Hola, soy {nombre}. Mi código de jugador del TCG es {codigo} y mi correo en Patreon es {correo}. Quiero activar mis ventajas.'
    constraint game_settings_patreon_template_valid check (char_length(btrim(patreon_message_template)) between 1 and 600),
  add column patron_cut_acolito numeric(8, 2) not null default 5
    constraint game_settings_patron_cut_acolito_valid check (patron_cut_acolito > 0),
  add column patron_cut_heraldo numeric(8, 2) not null default 9;
alter table public.game_settings
  add constraint game_settings_patron_cuts_order check (patron_cut_heraldo > patron_cut_acolito);

-- ----------------------------------------------------------------------------
-- Tablas.
-- ----------------------------------------------------------------------------
create table public.patron_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  status text not null check (status in ('pending', 'approved', 'rejected', 'conflict', 'review')),
  reason text,
  claimed_patreon_name text check (char_length(claimed_patreon_name) <= 80),
  claimed_patreon_email text check (char_length(claimed_patreon_email) <= 254),
  patreon_name text,
  patreon_email text,
  note text check (char_length(note) <= 300),
  -- Correcciones del jugador en el día (hora del juego, zona de los sobres).
  edits_day date,
  edits_count integer not null default 0,
  -- El popup sale mientras esto sea distinto del estado actual.
  popup_seen_status text,
  created_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid references public.profiles (id) on delete set null
);
comment on table public.patron_requests is 'Solicitudes del botón «Soy Patreon».';
create unique index patron_requests_one_pending on public.patron_requests (user_id) where status = 'pending';
create index patron_requests_user on public.patron_requests (user_id, created_at);
create index patron_requests_email on public.patron_requests (claimed_patreon_email);

create table public.patron_links (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  patreon_email text unique constraint patron_links_email_clean check (patreon_email = lower(btrim(patreon_email))),
  patreon_name text,
  discord text,
  tier text check (tier in ('gratis', 'iniciado', 'acolito', 'heraldo')),
  -- Lo resolvió un admin: desde ahí solo un admin puede reasignar ese correo.
  locked boolean not null default false,
  -- En conflicto: sin nivel ni sobres hasta que un admin lo resuelva.
  suspended boolean not null default false,
  source text not null check (source in ('auto', 'manual')),
  linked_at timestamptz not null default now(),
  -- «Fijado a mano»: el CSV no le cambia el nivel hasta que un admin lo suelte.
  pinned boolean not null default false,
  pinned_by uuid references public.profiles (id) on delete set null,
  pinned_at timestamptz
);
comment on table public.patron_links is 'Qué cuenta del juego corresponde a qué correo de Patreon.';

create table public.patron_tier_map (
  tier_name text primary key constraint patron_tier_map_name_clean check (tier_name = lower(btrim(tier_name)) and tier_name <> ''),
  game_tier text not null check (game_tier in ('gratis', 'iniciado', 'acolito', 'heraldo'))
);
comment on table public.patron_tier_map is 'Nombre del nivel en Patreon -> nivel del juego. Editable en el admin.';

create table public.patron_tier_medals (
  game_tier text primary key check (game_tier in ('gratis', 'iniciado', 'acolito', 'heraldo')),
  medal_id uuid references public.medals (id) on delete set null
);
comment on table public.patron_tier_medals is 'Qué medalla corresponde a cada nivel de Patreon (acumulativas).';

create table public.patron_csv_members (
  email text primary key constraint patron_csv_members_email_clean check (email = lower(btrim(email)) and email <> ''),
  name text,
  discord text,
  patreon_tier text,
  amount numeric(10, 2),
  tier text check (tier in ('gratis', 'iniciado', 'acolito', 'heraldo')),
  reason text check (reason in ('moneda_distinta', 'tier_desconocido')),
  constraint patron_csv_members_tier_or_reason check ((tier is null) <> (reason is null))
);
comment on table public.patron_csv_members is
  'Copia de la última importación: solo miembros activos o gratis con correo. Nunca direcciones ni teléfonos.';

create table public.patron_import_runs (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  admin_id uuid references public.profiles (id) on delete set null,
  summary jsonb not null default '{}'::jsonb
);

create table public.pack_rule_extras (
  rule_id uuid not null references public.pack_rules (id) on delete cascade,
  due_day date not null,
  quantity integer not null check (quantity between 1 and 1000),
  primary key (rule_id, due_day)
);
comment on table public.pack_rule_extras is 'Sobres extra de una regla de Patreon para UNA fecha de reparto.';

create table public.patron_medal_log (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  medal_id uuid references public.medals (id) on delete set null,
  medal_name text not null,
  reason text not null,
  admin_id uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now()
);
comment on table public.patron_medal_log is 'Medallas de Patreon quitadas por fraude.';

do $cerrar$
declare v_tabla text;
begin
  foreach v_tabla in array array['patron_requests', 'patron_links', 'patron_tier_map', 'patron_tier_medals',
    'patron_csv_members', 'patron_import_runs', 'pack_rule_extras', 'patron_medal_log'] loop
    execute format('alter table public.%I enable row level security', v_tabla);
    execute format('revoke all on table public.%I from public, anon, authenticated', v_tabla);
    execute format('grant all on table public.%I to service_role', v_tabla);
  end loop;
end
$cerrar$;

insert into public.patron_tier_map (tier_name, game_tier) values
  ('iniciado', 'iniciado'),
  ('old super', 'iniciado'),
  ('old mega', 'iniciado'),
  ('mega estúpido', 'iniciado'),
  ('acólito', 'acolito'),
  ('heraldo', 'heraldo'),
  ('free', 'gratis');

-- Las medallas de la familia Patreon, por nombre. Lo que no se encuentre queda sin elegir (se elige en el admin).
insert into public.patron_tier_medals (game_tier, medal_id)
select t.game_tier, (
  select m.id from public.medals m
  where not m.is_automatic
    and m.family_id = (select p.family_id from public.medals p where p.slug = 'patreon')
    and case when t.game_tier = 'gratis' then m.slug = 'patreon' else lower(m.name) = t.medal_name end
  order by m.created_at limit 1)
from (values ('gratis', 'patreon'), ('iniciado', 'iniciado'), ('acolito', 'acólito'), ('heraldo', 'heraldo'))
  as t(game_tier, medal_name);

-- ----------------------------------------------------------------------------
-- Motor de sobres (cambios sobre 20261113000000).
-- ----------------------------------------------------------------------------
-- La siguiente fecha estrictamente posterior a la de referencia. Día 0 = último día del mes.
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
  if p_day_of_month = 0 then
    v_next := date_trunc('month', v_local) + interval '1 month' - interval '1 day';
    if (v_next at time zone v_tz) <= p_ref then
      v_next := date_trunc('month', v_local) + interval '2 months' - interval '1 day';
    end if;
    return v_next at time zone v_tz;
  end if;
  v_next := date_trunc('month', v_local) + make_interval(days => p_day_of_month - 1);
  if (v_next at time zone v_tz) <= p_ref then
    v_next := v_next + interval '1 month';
  end if;
  return v_next at time zone v_tz;
end;
$$;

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
  if p_cadence = 'monthly' and (p_day_of_month is null or p_day_of_month not between 0 and 28) then
    raise exception 'El día del mes va de 1 a 28, o el último día.';
  end if;
  if p_cadence = 'every_days' and (p_every_days is null or p_every_days not between 1 and 3650) then
    raise exception 'La cantidad de días va de 1 a 3650.';
  end if;
  -- El 0 solo vale en las reglas de nivel de Patreon: eso lo revisa quien guarda.
  if p_quantity is null or p_quantity not between 0 and 1000 then
    raise exception 'La cantidad de sobres va de 1 a 1000.';
  end if;
  if p_max_stored is not null and p_max_stored < 1 then
    raise exception 'El máximo acumulado es 1 o más, o sin límite.';
  end if;
end;
$$;

-- Suma los sobres que ya vencieron, con el extra de cada fecha. No acumula si la fila está quitada o pausada, o su
-- regla apagada.
create or replace function public.pack_schedule_accumulate(p_row_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.pack_rule_players%rowtype;
  v_now timestamptz := public.game_now();
  v_tz text;
  v_stored integer;
  v_give integer;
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
  select schedule_timezone into v_tz from public.game_settings where id = true;
  v_tz := coalesce(v_tz, 'America/Bogota');

  v_stored := v_row.stored_count;
  v_next := v_row.next_due_at;
  while v_next <= v_now and v_turns < 240 loop
    v_give := v_row.quantity + coalesce((
      select e.quantity from public.pack_rule_extras e
      where e.rule_id = v_row.rule_id and e.due_day = (v_next at time zone v_tz)::date), 0);
    if v_row.max_stored is null then
      v_stored := v_stored + v_give;
    else
      -- Lo que exceda del máximo se pierde; bajar el máximo no quita lo ya guardado.
      v_stored := greatest(v_stored, least(v_stored + v_give, v_row.max_stored));
    end if;
    v_next := public.pack_schedule_next(v_row.cadence, v_row.day_of_month, v_row.every_days, v_next);
    v_turns := v_turns + 1;
  end loop;

  if v_turns > 0 then
    update public.pack_rule_players set stored_count = v_stored, next_due_at = v_next where id = p_row_id;
  end if;
end;
$$;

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
        or (pr.audience = 'patrons' and p.patron_tier = pr.patron_tier))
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

-- Igual que antes, pero sin las filas que hoy no dan nada (0 sobres, sin extra y sin nada guardado).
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
      select s.id, s.rule_id, s.quantity, s.stored_count, s.cadence, s.day_of_month, s.every_days, s.next_due_at,
             pt.name as pack_type_name, pt.image_url, pt.skin, pr.starts_on,
             s.is_active and coalesce(pr.is_active, true) as running
      from public.pack_rule_players s
      join public.pack_types pt on pt.id = s.pack_type_id
      left join public.pack_rules pr on pr.id = s.rule_id
      where s.user_id = v_user_id and s.removed_at is null
    ) x
    where x.stored_count > 0
       or (x.running and (x.starts_on is null or x.starts_on <= v_today)
           and (x.quantity > 0 or exists (
             select 1 from public.pack_rule_extras e
             where e.rule_id = x.rule_id and e.due_day = (x.next_due_at at time zone v_tz)::date)))
  ), '[]'::jsonb);
end;
$$;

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
  v_tier text := nullif(p_data ->> 'patron_tier', '');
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
  v_new_quantity boolean := false;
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
  if v_audience = 'patrons' then
    if v_tier is null or v_tier not in ('gratis', 'iniciado', 'acolito', 'heraldo') then
      raise exception 'Elige el nivel de Patreon.';
    end if;
  else
    v_tier := null;
  end if;
  if v_quantity = 0 and v_tier is null then
    raise exception 'La cantidad de sobres va de 1 a 1000.';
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
    if v_found and v_old.patron_tier is distinct from v_tier
       and exists (select 1 from public.pack_rule_players where rule_id = p_rule_id) then
      raise exception 'No se puede cambiar el nivel de una regla que ya tiene jugadores. Crea otra regla.';
    end if;
    -- En las reglas de nivel la cantidad nueva también les llega a quienes ya la tienen.
    v_new_quantity := v_found and v_tier is not null and v_old.quantity is distinct from v_quantity;

    if v_found and (v_new_quantity or (v_old.is_active and not v_active)) then
      -- Antes de apagarla o de cambiar la cantidad se guarda lo que ya había vencido.
      for v_id in select id from public.pack_rule_players where rule_id = p_rule_id and removed_at is null order by id loop
        perform public.pack_schedule_accumulate(v_id);
      end loop;
    end if;

    if v_found then
      update public.pack_rules set
        name = v_name, pack_type_id = v_pack, audience = v_audience, patron_tier = v_tier, cadence = v_cadence,
        day_of_month = v_day, every_days = v_every, quantity = v_quantity, max_stored = v_max, first_immediately = v_first,
        apply_to_existing = v_existing, starts_on = v_starts, is_active = v_active, sort_order = v_sort,
        activated_at = case when v_active and not v_old.is_active then public.game_now() else activated_at end
      where id = p_rule_id;
      if v_new_quantity then
        update public.pack_rule_players set quantity = v_quantity where rule_id = p_rule_id and removed_at is null;
      end if;
      if v_active and not v_old.is_active then
        for v_id in select id from public.pack_rule_players where rule_id = p_rule_id and removed_at is null order by id loop
          perform public.pack_schedule_skip_past(v_id);
        end loop;
      end if;
    else
      insert into public.pack_rules
        (id, name, pack_type_id, audience, patron_tier, cadence, day_of_month, every_days, quantity, max_stored,
         first_immediately, apply_to_existing, starts_on, is_active, sort_order, activated_at)
      values
        (p_rule_id, v_name, v_pack, v_audience, v_tier, v_cadence, v_day, v_every, v_quantity, v_max,
         v_first, v_existing, v_starts, v_active, v_sort, public.game_now());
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
    if v_quantity = 0 and not exists (select 1 from public.pack_rules r where r.id = v_row.rule_id and r.patron_tier is not null) then
      raise exception 'La cantidad de sobres va de 1 a 1000.';
    end if;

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
  if v_quantity < 1 then
    raise exception 'La cantidad de sobres va de 1 a 1000.';
  end if;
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

-- ----------------------------------------------------------------------------
-- Internas de Patreon.
-- ----------------------------------------------------------------------------
create or replace function public.patron_tier_rank(p_tier text)
returns integer
language sql
immutable
set search_path = public
as $$
  select case p_tier when 'gratis' then 0 when 'iniciado' then 1 when 'acolito' then 2 when 'heraldo' then 3 end;
$$;

-- Nombre de usuario de Discord comparable: minúsculas y sin el sufijo antiguo #1234.
create or replace function public.patron_discord_norm(p_name text)
returns text
language sql
immutable
set search_path = public
as $$
  select nullif(lower(btrim(split_part(coalesce(p_name, ''), '#', 1))), '');
$$;

-- El nombre de usuario de Discord VERIFICADO de una cuenta (la que entró con Discord), de auth.identities, que el
-- jugador no puede editar. Supabase Auth guarda el usuario en full_name y en name («usuario#0»). No se usa
-- custom_claims.global_name (es el nombre para mostrar, libre) ni provider_id (es un número).
create or replace function public.patron_discord_username(p_user_id uuid)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(nullif(i.identity_data ->> 'full_name', ''), i.identity_data ->> 'name')
  from auth.identities i
  where i.user_id = p_user_id and i.provider = 'discord'
  order by i.updated_at desc nulls last
  limit 1;
$$;

-- Da las medallas del nivel y de los anteriores (award_medal no repite la que ya se tiene).
create or replace function public.patron_grant_medals(p_user_id uuid, p_tier text)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_medal uuid;
  v_count integer := 0;
begin
  for v_medal in
    select medal_id from public.patron_tier_medals
    where medal_id is not null and public.patron_tier_rank(game_tier) <= public.patron_tier_rank(p_tier)
    order by public.patron_tier_rank(game_tier)
  loop
    if public.award_medal(p_user_id, v_medal, null) then
      v_count := v_count + 1;
    end if;
  end loop;
  return v_count;
end;
$$;

-- Fraude: quita todos los niveles de la familia Patreon y lo deja registrado. La carta de recompensa se queda.
create or replace function public.patron_revoke_medals(p_user_id uuid, p_admin_id uuid, p_reason text)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  r record;
  v_count integer := 0;
begin
  for r in
    select m.id, m.name from public.user_medals um
    join public.medals m on m.id = um.medal_id
    where um.user_id = p_user_id and not m.is_automatic
      and m.family_id in (
        select x.family_id from public.patron_tier_medals t join public.medals x on x.id = t.medal_id)
  loop
    delete from public.user_medals where user_id = p_user_id and medal_id = r.id;
    update public.profiles set featured_medal_id = null where id = p_user_id and featured_medal_id = r.id;
    insert into public.patron_medal_log (user_id, medal_id, medal_name, reason, admin_id, created_at)
    values (p_user_id, r.id, r.name, p_reason, p_admin_id, public.game_now());
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

-- El ÚNICO lugar que cambia el nivel: pausa las programaciones de otros niveles (lo vencido se guarda), deja el
-- perfil, reactiva o crea las del nivel nuevo y da sus medallas. Quien llama ya tiene el candado de los sobres.
create or replace function public.patron_apply_tier(p_user_id uuid, p_tier text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
  v_paused integer := 0;
  v_resumed integer := 0;
  v_ids uuid[] := '{}';
begin
  for v_id in
    select s.id from public.pack_rule_players s
    join public.pack_rules r on r.id = s.rule_id and r.audience = 'patrons'
    where s.user_id = p_user_id and s.is_active and s.removed_at is null and not coalesce(r.patron_tier = p_tier, false)
    order by s.id
  loop
    perform public.pack_schedule_accumulate(v_id);
    update public.pack_rule_players set is_active = false, paused_by_patron = true where id = v_id;
    v_paused := v_paused + 1;
  end loop;

  update public.profiles set patron_tier = p_tier, is_patron = (p_tier is not null) where id = p_user_id;
  update public.patron_links set tier = p_tier where user_id = p_user_id;

  if p_tier is not null then
    for v_id in
      select s.id from public.pack_rule_players s
      join public.pack_rules r on r.id = s.rule_id and r.audience = 'patrons'
      where s.user_id = p_user_id and s.paused_by_patron and s.removed_at is null and r.patron_tier = p_tier
      order by s.id
    loop
      perform public.pack_schedule_skip_past(v_id);
      update public.pack_rule_players set is_active = true, paused_by_patron = false where id = v_id;
      v_resumed := v_resumed + 1;
    end loop;
    v_ids := public.pack_rule_create_rows(null, p_user_id, public.game_now(), 'patrons');
    perform public.patron_grant_medals(p_user_id, p_tier);
  end if;

  return jsonb_build_object('paused', v_paused, 'resumed', v_resumed, 'created', cardinality(v_ids));
end;
$$;

-- Deja la solicitud de una cuenta sobre un correo en el estado dado (la crea si no tenía ninguna).
create or replace function public.patron_mark_request(p_user_id uuid, p_email text, p_status text, p_reason text, p_note text, p_admin_id uuid)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
begin
  select id into v_id from public.patron_requests
  where user_id = p_user_id
    and (claimed_patreon_email = p_email or patreon_email = p_email)
  order by created_at desc, id
  limit 1;

  if v_id is null then
    insert into public.patron_requests (user_id, status, reason, claimed_patreon_email, note, created_at, reviewed_at, reviewed_by)
    values (p_user_id, p_status, p_reason, p_email, p_note, public.game_now(),
            case when p_status in ('approved', 'rejected') then public.game_now() end, p_admin_id)
    returning id into v_id;
  else
    update public.patron_requests set
      status = p_status, reason = p_reason, note = coalesce(p_note, note),
      reviewed_at = case when p_status in ('approved', 'rejected') then public.game_now() end,
      reviewed_by = p_admin_id
    where id = v_id;
  end if;
  return v_id;
end;
$$;

-- Quien pierde un correo disputado: sin nivel, sin vínculo, sin medallas y con la solicitud rechazada.
create or replace function public.patron_drop_claim(p_user_id uuid, p_email text, p_admin_id uuid, p_reason text, p_note text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if exists (select 1 from public.patron_links where user_id = p_user_id and patreon_email = p_email) then
    perform public.patron_apply_tier(p_user_id, null);
    delete from public.patron_links where user_id = p_user_id;
  end if;
  perform public.patron_revoke_medals(p_user_id, p_admin_id, p_reason);
  perform public.patron_mark_request(p_user_id, p_email, 'rejected', p_reason, p_note, p_admin_id);
end;
$$;

-- Fija (o deja libre) el nivel del vínculo de una cuenta, con quién y cuándo.
create or replace function public.patron_set_pin(p_user_id uuid, p_admin_id uuid, p_pin boolean)
returns void
language sql
security definer
set search_path = public
as $$
  update public.patron_links set
    pinned = coalesce(p_pin, false),
    pinned_by = case when p_pin then p_admin_id end,
    pinned_at = case when p_pin then public.game_now() end
  where user_id = p_user_id;
$$;

-- Evalúa una solicitud con lo que hay hoy y deja su estado. Quien llama ya tiene el candado de los sobres.
create or replace function public.patron_evaluate_request(p_request_id uuid)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_req public.patron_requests%rowtype;
  v_link public.patron_links%rowtype;
  v_own public.patron_links%rowtype;
  v_csv public.patron_csv_members%rowtype;
  v_email text;
  v_user uuid;
  v_discord text;
  v_owner_match boolean;
  v_mine_match boolean;
begin
  select * into v_req from public.patron_requests where id = p_request_id for update;
  if not found then
    return null;
  end if;
  v_email := v_req.claimed_patreon_email;
  v_user := v_req.user_id;
  select * into v_csv from public.patron_csv_members where email = v_email;
  select * into v_link from public.patron_links where patreon_email = v_email and user_id <> v_user for update;

  if v_link.user_id is not null then
    if v_link.locked and not v_link.suspended then
      update public.patron_requests set status = 'review', reason = 'correo_bloqueado' where id = p_request_id;
      return 'review';
    end if;

    v_discord := public.patron_discord_norm(v_csv.discord);
    v_owner_match := not v_link.suspended and v_discord is not null
      and coalesce(public.patron_discord_norm(public.patron_discord_username(v_link.user_id)) = v_discord, false);
    v_mine_match := not v_link.suspended and v_discord is not null
      and coalesce(public.patron_discord_norm(public.patron_discord_username(v_user)) = v_discord, false);

    if v_owner_match and not v_mine_match then
      update public.patron_requests set status = 'rejected', reason = 'discord_otra_cuenta', reviewed_at = public.game_now()
      where id = p_request_id;
      perform public.patron_revoke_medals(v_user, null, 'discord_otra_cuenta');
      return 'rejected';
    elsif v_mine_match and not v_owner_match then
      perform public.patron_drop_claim(v_link.user_id, v_email, null, 'discord_otra_cuenta', null);
      -- Sigue abajo como si el correo estuviera libre.
    else
      -- Nada decide: se suspenden las dos.
      update public.patron_links set suspended = true where user_id = v_link.user_id;
      perform public.patron_apply_tier(v_link.user_id, null);
      perform public.patron_mark_request(v_link.user_id, v_email, 'conflict', 'conflicto', null, null);
      update public.patron_requests set status = 'conflict', reason = 'conflicto' where id = p_request_id;
      return 'conflict';
    end if;
  end if;

  if v_csv.email is null or v_csv.tier is null then
    update public.patron_requests set status = 'pending', reason = coalesce(v_csv.reason, 'no_csv') where id = p_request_id;
    return 'pending';
  end if;

  select * into v_own from public.patron_links where user_id = v_user;
  if v_own.locked and v_own.patreon_email is not null and v_own.patreon_email <> v_email then
    update public.patron_requests set status = 'review', reason = 'correo_bloqueado' where id = p_request_id;
    return 'review';
  end if;

  insert into public.patron_links (user_id, patreon_email, patreon_name, discord, source, linked_at)
  values (v_user, v_email, v_csv.name, v_csv.discord, 'auto', public.game_now())
  on conflict (user_id) do update set
    patreon_email = excluded.patreon_email, patreon_name = excluded.patreon_name, discord = excluded.discord, suspended = false;
  update public.patron_requests set
    status = 'approved', reason = null, patreon_email = v_email, patreon_name = v_csv.name, reviewed_at = public.game_now()
  where id = p_request_id;
  perform public.patron_apply_tier(v_user, v_csv.tier);
  return 'approved';
end;
$$;

-- ----------------------------------------------------------------------------
-- Jugador.
-- ----------------------------------------------------------------------------
-- Todo lo que la pantalla necesita.
create or replace function public.my_patron_status()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_profile public.profiles%rowtype;
  v_settings public.game_settings%rowtype;
  v_req public.patron_requests%rowtype;
  v_link public.patron_links%rowtype;
  v_account_email text;
  v_tz text;
  v_now timestamptz := public.game_now();
  v_today date;
  v_state text := 'none';
  v_next date;
  v_stored integer := 0;
  v_popup text;
  v_retry date;
  v_message text;
begin
  if v_uid is null then
    raise exception 'Tienes que iniciar sesión.';
  end if;
  select * into v_profile from public.profiles where id = v_uid;
  select * into v_settings from public.game_settings where id = true;
  select * into v_link from public.patron_links where user_id = v_uid;
  select lower(email) into v_account_email from auth.users where id = v_uid;
  v_tz := coalesce(v_settings.schedule_timezone, 'America/Bogota');
  v_today := (v_now at time zone v_tz)::date;

  -- La que manda: primero la que está en disputa o en revisión, después la pendiente y si no la última.
  select * into v_req from public.patron_requests
  where user_id = v_uid
  order by case status when 'conflict' then 0 when 'review' then 1 when 'pending' then 2 else 3 end,
           coalesce(reviewed_at, created_at) desc, id
  limit 1;

  if v_profile.patron_tier is not null then
    v_state := 'patron';
  elsif v_req.status in ('pending', 'conflict', 'review') then
    v_state := v_req.status;
  elsif v_req.status = 'rejected' then
    v_state := 'rejected';
    if v_req.reviewed_at > v_now - interval '3 days' then
      v_retry := ((v_req.reviewed_at + interval '3 days') at time zone v_tz)::date;
    end if;
  end if;

  if v_req.status = 'conflict' and v_req.popup_seen_status is distinct from 'conflict' then
    v_popup := 'conflict';
  elsif v_req.status = 'rejected' and v_req.reason = 'discord_otra_cuenta'
        and v_req.popup_seen_status is distinct from 'rejected' then
    v_popup := 'discord_rejected';
  end if;

  if v_state = 'patron' then
    select coalesce(sum(s.stored_count), 0) into v_stored
    from public.pack_rule_players s
    join public.pack_rules r on r.id = s.rule_id and r.audience = 'patrons'
    where s.user_id = v_uid and s.removed_at is null;

    select min((x.due at time zone v_tz)::date) into v_next
    from (
      select r.id as rule_id, s.quantity,
             case when s.next_due_at > v_now then s.next_due_at
                  else public.pack_schedule_next(s.cadence, s.day_of_month, s.every_days, v_now) end as due
      from public.pack_rule_players s
      join public.pack_rules r on r.id = s.rule_id and r.audience = 'patrons'
      where s.user_id = v_uid and s.removed_at is null and s.is_active and r.is_active
        and r.patron_tier = v_profile.patron_tier
        and (r.starts_on is null or r.starts_on <= v_today)
    ) x
    where x.quantity > 0 or exists (
      select 1 from public.pack_rule_extras e where e.rule_id = x.rule_id and e.due_day = (x.due at time zone v_tz)::date);
  end if;

  v_message := replace(replace(replace(v_settings.patreon_message_template,
    '{nombre}', coalesce(nullif(v_req.claimed_patreon_name, ''), v_link.patreon_name, v_profile.display_name, '')),
    '{codigo}', coalesce(v_profile.player_code, '')),
    '{correo}', coalesce(v_req.claimed_patreon_email, v_link.patreon_email, v_account_email, ''));

  return jsonb_build_object(
    'state', v_state,
    'tier', v_profile.patron_tier,
    'url', v_settings.patreon_message_url,
    'message', v_message,
    'name', coalesce(v_req.claimed_patreon_name, v_link.patreon_name),
    'email', coalesce(v_req.claimed_patreon_email, v_link.patreon_email, v_account_email),
    'account_email', v_account_email,
    'retry_day', v_retry,
    'corrections_left', case
      when v_req.status <> 'pending' then 0
      when v_req.edits_day = v_today then greatest(0, 3 - v_req.edits_count)
      else 3 end,
    'next_pack_day', v_next,
    'stored', v_stored,
    'popup', v_popup);
end;
$$;

-- Pide la verificación (o corrige la pendiente, hasta 3 veces al día).
create or replace function public.request_patron_check(p_name text, p_email text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_name text := btrim(regexp_replace(coalesce(p_name, ''), '\s+', ' ', 'g'));
  v_email text := lower(btrim(coalesce(p_email, '')));
  v_tz text;
  v_today date;
  v_open public.patron_requests%rowtype;
  v_last public.patron_requests%rowtype;
  v_id uuid;
begin
  if v_uid is null then
    raise exception 'Tienes que iniciar sesión.';
  end if;
  if char_length(v_name) not between 1 and 80 then
    raise exception 'Escribe tu nombre en Patreon (máximo 80 letras).';
  end if;
  if char_length(v_email) > 254 or v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
    raise exception 'Escribe un correo válido.';
  end if;

  perform pg_advisory_xact_lock(hashtext('pack_schedules_admin'));
  if exists (select 1 from public.profiles where id = v_uid and patron_tier is not null) then
    raise exception 'Ya eres Patreon.';
  end if;

  select * into v_open from public.patron_requests
  where user_id = v_uid and status in ('pending', 'conflict', 'review')
  order by case status when 'conflict' then 0 when 'review' then 1 else 2 end, created_at desc
  limit 1
  for update;

  if v_open.id is not null then
    if v_open.status <> 'pending' then
      raise exception 'Tu solicitud está en revisión con el equipo.';
    end if;
    v_id := v_open.id;
    if v_open.claimed_patreon_name is distinct from v_name or v_open.claimed_patreon_email is distinct from v_email then
      select coalesce(schedule_timezone, 'America/Bogota') into v_tz from public.game_settings where id = true;
      v_today := (public.game_now() at time zone v_tz)::date;
      if v_open.edits_day = v_today and v_open.edits_count >= 3 then
        raise exception 'Ya corregiste tu solicitud 3 veces hoy. Intenta mañana.';
      end if;
      update public.patron_requests set
        claimed_patreon_name = v_name, claimed_patreon_email = v_email,
        edits_count = case when edits_day = v_today then edits_count + 1 else 1 end, edits_day = v_today
      where id = v_id;
    end if;
  else
    select * into v_last from public.patron_requests
    where user_id = v_uid order by coalesce(reviewed_at, created_at) desc, id limit 1;
    if v_last.status = 'rejected' and v_last.reviewed_at > public.game_now() - interval '3 days' then
      raise exception 'Todavía no puedes volver a intentarlo. Hay que esperar 3 días desde el rechazo.';
    end if;
    insert into public.patron_requests (user_id, status, claimed_patreon_name, claimed_patreon_email, created_at)
    values (v_uid, 'pending', v_name, v_email, public.game_now())
    returning id into v_id;
  end if;

  perform public.patron_evaluate_request(v_id);
  return public.my_patron_status();
end;
$$;

create or replace function public.mark_patron_notice_seen()
returns void
language sql
security definer
set search_path = public
as $$
  update public.patron_requests set popup_seen_status = status
  where user_id = auth.uid() and popup_seen_status is distinct from status;
$$;

-- ----------------------------------------------------------------------------
-- Admin (solo service_role; todas revisan el id del admin).
-- ----------------------------------------------------------------------------
-- Importa los miembros ya leídos y clasificados en el servidor. Con p_dry_run hace todo y lo deshace (vista previa).
create or replace function public.patron_csv_apply(p_admin_id uuid, p_members jsonb, p_dry_run boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_before jsonb;
  v_after jsonb;
  v_pending uuid[];
  v_id uuid;
  v_status text;
  v_resolved integer := 0;
  v_conflicts integer := 0;
  v_result jsonb;
  r record;
begin
  perform public.pack_admin_check(p_admin_id);
  perform pg_advisory_xact_lock(hashtext('pack_schedules_admin'));
  if p_members is null or jsonb_typeof(p_members) <> 'array' then
    raise exception 'El archivo no se pudo leer.';
  end if;
  if jsonb_array_length(p_members) > 5000 then
    raise exception 'Máximo 5000 miembros por archivo.';
  end if;
  -- Un archivo sin nadie con nivel le quitaría el nivel a todos.
  if not exists (select 1 from jsonb_array_elements(p_members) m where m ->> 'tier' is not null) then
    raise exception 'El archivo no tiene ningún miembro con nivel. No se cambió nada.';
  end if;

  begin
    select coalesce(jsonb_object_agg(id, patron_tier), '{}'::jsonb) into v_before
    from public.profiles where patron_tier is not null;

    delete from public.patron_csv_members where true;
    insert into public.patron_csv_members (email, name, discord, patreon_tier, amount, tier, reason)
    select distinct on (lower(btrim(m.email)))
           lower(btrim(m.email)), nullif(btrim(m.name), ''), nullif(btrim(m.discord), ''), nullif(btrim(m.patreon_tier), ''),
           m.amount, m.tier, case when m.tier is null then coalesce(m.reason, 'tier_desconocido') end
    from jsonb_to_recordset(p_members)
      as m(email text, name text, discord text, patreon_tier text, amount numeric, tier text, reason text)
    where btrim(coalesce(m.email, '')) <> ''
    order by lower(btrim(m.email)), public.patron_tier_rank(m.tier) desc nulls last;

    -- Quienes ya estaban marcados sin verificar: se emparejan por el correo de su cuenta.
    for r in
      select p.id as user_id, c.email, c.name, c.discord, c.tier
      from public.profiles p
      join auth.users u on u.id = p.id
      join public.patron_csv_members c on c.email = lower(u.email)
      where p.is_patron and p.patron_tier is null and c.tier is not null
        and not exists (select 1 from public.patron_links l where l.user_id = p.id or l.patreon_email = c.email)
      order by p.id
    loop
      insert into public.patron_links (user_id, patreon_email, patreon_name, discord, source, linked_at)
      values (r.user_id, r.email, r.name, r.discord, 'auto', public.game_now());
      perform public.patron_apply_tier(r.user_id, r.tier);
    end loop;

    -- Cada vínculo toma el nivel que diga su correo (sin correo o sin estar en el archivo: ninguno). A los fijados a
    -- mano no se les toca el nivel.
    for r in
      select l.user_id, l.patreon_email, l.pinned, p.patron_tier, c.email as csv_email, c.name, c.discord, c.tier
      from public.patron_links l
      join public.profiles p on p.id = l.user_id
      left join public.patron_csv_members c on c.email = l.patreon_email
      where not l.suspended
      order by l.user_id
    loop
      if r.csv_email is not null then
        update public.patron_links set patreon_name = r.name, discord = r.discord where user_id = r.user_id;
      end if;
      if not r.pinned and r.tier is distinct from r.patron_tier then
        perform public.patron_apply_tier(r.user_id, r.tier);
      end if;
    end loop;

    select coalesce(array_agg(id order by created_at, id), '{}') into v_pending
    from public.patron_requests where status = 'pending';
    foreach v_id in array v_pending loop
      v_status := public.patron_evaluate_request(v_id);
      if v_status is distinct from 'pending' then
        v_resolved := v_resolved + 1;
      end if;
      if v_status = 'conflict' then
        v_conflicts := v_conflicts + 1;
      end if;
    end loop;

    select coalesce(jsonb_object_agg(id, patron_tier), '{}'::jsonb) into v_after
    from public.profiles where patron_tier is not null;

    with cambios as (
      select p.id,
             jsonb_build_object('name', coalesce(p.display_name, p.player_code), 'code', p.player_code,
                                'from', v_before ->> p.id::text, 'to', v_after ->> p.id::text) as j,
             public.patron_tier_rank(v_before ->> p.id::text) as antes,
             public.patron_tier_rank(v_after ->> p.id::text) as despues,
             coalesce(p.display_name, p.player_code) as nombre
      from public.profiles p
      where v_before ? p.id::text or v_after ? p.id::text
    )
    select jsonb_build_object(
      'kept', count(*) filter (where antes = despues),
      'up', coalesce(jsonb_agg(j order by nombre) filter (where despues > antes), '[]'::jsonb),
      'down', coalesce(jsonb_agg(j order by nombre) filter (where despues < antes), '[]'::jsonb),
      'entering', coalesce(jsonb_agg(j order by nombre) filter (where antes is null), '[]'::jsonb),
      'leaving', coalesce(jsonb_agg(j order by nombre) filter (where despues is null), '[]'::jsonb))
    into v_result from cambios;

    v_result := v_result || jsonb_build_object(
      'requests_resolved', v_resolved,
      'conflicts', v_conflicts,
      'members', (select count(*) from public.patron_csv_members),
      'without_tier', (select count(*) from public.patron_csv_members where tier is null),
      'unverified', (select count(*) from public.profiles p
                     where p.is_patron and p.patron_tier is null
                       and not exists (select 1 from public.patron_links l where l.user_id = p.id)));

    insert into public.patron_import_runs (admin_id, created_at, summary)
    values (p_admin_id, public.game_now(), jsonb_build_object(
      'members', v_result -> 'members', 'kept', v_result -> 'kept',
      'up', jsonb_array_length(v_result -> 'up'), 'down', jsonb_array_length(v_result -> 'down'),
      'entering', jsonb_array_length(v_result -> 'entering'), 'leaving', jsonb_array_length(v_result -> 'leaving'),
      'requests_resolved', v_resolved, 'conflicts', v_conflicts));

    if p_dry_run then
      raise exception using errcode = 'PDRY1';
    end if;
  exception
    when sqlstate 'PDRY1' then
      null;
  end;

  return v_result || jsonb_build_object('dry_run', p_dry_run);
end;
$$;

create or replace function public.patron_csv_preview(p_admin_id uuid, p_members jsonb)
returns jsonb
language sql
security definer
set search_path = public
as $$
  select public.patron_csv_apply(p_admin_id, p_members, true);
$$;

-- Aprobar a mano (eligiendo nivel) o rechazar con nota.
create or replace function public.review_patron_request(
  p_admin_id uuid, p_request_id uuid, p_approve boolean, p_tier text default null,
  p_patreon_email text default null, p_patreon_name text default null, p_note text default null, p_pin boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_req public.patron_requests%rowtype;
  v_email text := nullif(lower(btrim(coalesce(p_patreon_email, ''))), '');
  v_name text := nullif(btrim(coalesce(p_patreon_name, '')), '');
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  v_link public.patron_links%rowtype;
  v_tier text;
begin
  perform public.pack_admin_check(p_admin_id);
  perform pg_advisory_xact_lock(hashtext('pack_schedules_admin'));
  select * into v_req from public.patron_requests where id = p_request_id for update;
  if not found then
    raise exception 'Esa solicitud no existe.';
  end if;
  if v_req.status not in ('pending', 'conflict', 'review') then
    raise exception 'Esa solicitud ya está resuelta.';
  end if;
  if p_approve is null then
    raise exception 'Falta decir si se aprueba o se rechaza.';
  end if;
  if char_length(v_note) > 300 then
    raise exception 'La nota admite hasta 300 caracteres.';
  end if;

  if p_approve then
    if p_tier is null or p_tier not in ('gratis', 'iniciado', 'acolito', 'heraldo') then
      raise exception 'Elige el nivel de Patreon.';
    end if;
    if v_email is not null and exists (select 1 from public.patron_links where patreon_email = v_email and user_id <> v_req.user_id) then
      raise exception 'Ese correo está vinculado a otra cuenta. Usa «Asignar correo a esta cuenta».';
    end if;
    insert into public.patron_links (user_id, patreon_email, patreon_name, locked, source, linked_at)
    values (v_req.user_id, v_email, v_name, true, 'manual', public.game_now())
    on conflict (user_id) do update set
      patreon_email = excluded.patreon_email, patreon_name = coalesce(excluded.patreon_name, patron_links.patreon_name),
      locked = true, suspended = false, source = 'manual';
    perform public.patron_set_pin(v_req.user_id, p_admin_id, p_pin);
    update public.patron_requests set
      status = 'approved', reason = null, patreon_email = v_email, patreon_name = v_name, note = v_note,
      reviewed_at = public.game_now(), reviewed_by = p_admin_id
    where id = p_request_id;
    perform public.patron_apply_tier(v_req.user_id, p_tier);
    return jsonb_build_object('status', 'approved');
  end if;

  update public.patron_requests set
    status = 'rejected', note = v_note, reviewed_at = public.game_now(), reviewed_by = p_admin_id
  where id = p_request_id;

  if v_req.status = 'conflict' then
    select * into v_link from public.patron_links where patreon_email = v_req.claimed_patreon_email for update;
    if v_link.user_id = v_req.user_id then
      -- Se rechazó a quien tenía el correo: queda libre.
      perform public.patron_apply_tier(v_req.user_id, null);
      delete from public.patron_links where user_id = v_req.user_id;
    elsif v_link.suspended and not exists (
      select 1 from public.patron_requests
      where status = 'conflict' and claimed_patreon_email = v_req.claimed_patreon_email and user_id <> v_link.user_id) then
      -- Ya nadie más reclama: quien lo tenía lo recupera.
      update public.patron_links set suspended = false where user_id = v_link.user_id;
      select tier into v_tier from public.patron_csv_members where email = v_link.patreon_email;
      perform public.patron_apply_tier(v_link.user_id, v_tier);
      perform public.patron_mark_request(v_link.user_id, v_link.patreon_email, 'approved', null, null, p_admin_id);
    end if;
  end if;
  return jsonb_build_object('status', 'rejected');
end;
$$;

-- SOLO para disputas y fraude: el correo queda en una cuenta (bloqueado) y las demás que lo reclamaban pierden el
-- nivel y todas las medallas de Patreon, con registro.
create or replace function public.admin_assign_patron_email(
  p_admin_id uuid, p_email text, p_user_id uuid, p_tier text default null, p_note text default null, p_pin boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_email text := nullif(lower(btrim(coalesce(p_email, ''))), '');
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  v_tier text := p_tier;
  v_csv public.patron_csv_members%rowtype;
  v_loser uuid;
  v_losers integer := 0;
  v_id uuid;
begin
  perform public.pack_admin_check(p_admin_id);
  perform pg_advisory_xact_lock(hashtext('pack_schedules_admin'));
  if v_email is null then
    raise exception 'Falta el correo de Patreon.';
  end if;
  if not exists (select 1 from public.profiles where id = p_user_id) then
    raise exception 'Esa cuenta no existe.';
  end if;
  select * into v_csv from public.patron_csv_members where email = v_email;
  v_tier := coalesce(v_tier, v_csv.tier);
  if v_tier is null or v_tier not in ('gratis', 'iniciado', 'acolito', 'heraldo') then
    raise exception 'Elige el nivel de Patreon.';
  end if;
  if char_length(v_note) > 300 then
    raise exception 'La nota admite hasta 300 caracteres.';
  end if;

  for v_loser in
    select user_id from public.patron_links where patreon_email = v_email and user_id <> p_user_id
    union
    select user_id from public.patron_requests
    where claimed_patreon_email = v_email and status in ('pending', 'conflict', 'review') and user_id <> p_user_id
  loop
    perform public.patron_drop_claim(v_loser, v_email, p_admin_id, 'correo_asignado_a_otra_cuenta', v_note);
    v_losers := v_losers + 1;
  end loop;

  insert into public.patron_links (user_id, patreon_email, patreon_name, discord, locked, source, linked_at)
  values (p_user_id, v_email, v_csv.name, v_csv.discord, true, 'manual', public.game_now())
  on conflict (user_id) do update set
    patreon_email = excluded.patreon_email, patreon_name = coalesce(excluded.patreon_name, patron_links.patreon_name),
    discord = coalesce(excluded.discord, patron_links.discord), locked = true, suspended = false, source = 'manual';
  perform public.patron_set_pin(p_user_id, p_admin_id, p_pin);
  v_id := public.patron_mark_request(p_user_id, v_email, 'approved', null, v_note, p_admin_id);
  update public.patron_requests set patreon_email = v_email, patreon_name = v_csv.name where id = v_id;
  -- Cualquier otra solicitud abierta de la cuenta ganadora queda resuelta también.
  update public.patron_requests set status = 'approved', reason = null, reviewed_at = public.game_now(), reviewed_by = p_admin_id
  where user_id = p_user_id and status in ('pending', 'conflict', 'review');
  perform public.patron_apply_tier(p_user_id, v_tier);

  return jsonb_build_object('tier', v_tier, 'losers', v_losers);
end;
$$;

-- Poner o quitar el nivel a mano. Quitarlo borra el vínculo (para que el siguiente CSV no lo devuelva).
create or replace function public.admin_set_patron_tier(
  p_admin_id uuid, p_user_id uuid, p_tier text default null, p_email text default null, p_pin boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_email text := nullif(lower(btrim(coalesce(p_email, ''))), '');
begin
  perform public.pack_admin_check(p_admin_id);
  perform pg_advisory_xact_lock(hashtext('pack_schedules_admin'));
  if not exists (select 1 from public.profiles where id = p_user_id) then
    raise exception 'Esa cuenta no existe.';
  end if;

  if p_tier is null then
    perform public.patron_apply_tier(p_user_id, null);
    delete from public.patron_links where user_id = p_user_id;
    return jsonb_build_object('tier', null);
  end if;

  if p_tier not in ('gratis', 'iniciado', 'acolito', 'heraldo') then
    raise exception 'Elige el nivel de Patreon.';
  end if;
  if v_email is not null and exists (select 1 from public.patron_links where patreon_email = v_email and user_id <> p_user_id) then
    raise exception 'Ese correo está vinculado a otra cuenta. Resuélvelo en «Por resolver».';
  end if;
  insert into public.patron_links (user_id, patreon_email, locked, source, linked_at)
  values (p_user_id, v_email, true, 'manual', public.game_now())
  on conflict (user_id) do update set
    patreon_email = coalesce(excluded.patreon_email, patron_links.patreon_email), locked = true, suspended = false, source = 'manual';
  perform public.patron_set_pin(p_user_id, p_admin_id, p_pin);
  update public.patron_requests set status = 'approved', reason = null, reviewed_at = public.game_now(), reviewed_by = p_admin_id
  where user_id = p_user_id and status in ('pending', 'conflict', 'review');
  perform public.patron_apply_tier(p_user_id, p_tier);
  return jsonb_build_object('tier', p_tier);
end;
$$;

-- Suelta un nivel fijado: no cambia nada hoy; desde el siguiente CSV vuelve a mandar la lista.
create or replace function public.admin_release_patron_pin(p_admin_id uuid, p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.pack_admin_check(p_admin_id);
  perform pg_advisory_xact_lock(hashtext('pack_schedules_admin'));
  if not exists (select 1 from public.patron_links where user_id = p_user_id and pinned) then
    raise exception 'Esa cuenta no tiene un nivel fijado.';
  end if;
  perform public.patron_set_pin(p_user_id, p_admin_id, false);
end;
$$;

-- El aviso de arriba de todo el admin.
create or replace function public.admin_patron_bar(p_admin_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_last timestamptz;
  v_tz text;
begin
  perform public.pack_admin_check(p_admin_id);
  select max(created_at) into v_last from public.patron_import_runs;
  select coalesce(schedule_timezone, 'America/Bogota') into v_tz from public.game_settings where id = true;
  return jsonb_build_object(
    'pending',
      (select count(*) from public.patron_requests where status in ('pending', 'conflict', 'review'))
      + (select count(*) from public.profiles p where p.is_patron and p.patron_tier is null
           and not exists (select 1 from public.patron_links l where l.user_id = p.id))
      + (select count(*) from public.patron_csv_members c where c.tier is null
           and not exists (select 1 from public.patron_requests q
                           where q.claimed_patreon_email = c.email and q.status in ('pending', 'conflict', 'review'))),
    'conflicts', (select count(*) from public.patron_requests where status = 'conflict'),
    'csv_days', case when v_last is null then null
      else (public.game_now() at time zone v_tz)::date - (v_last at time zone v_tz)::date end);
end;
$$;

-- Todo lo de la pantalla «Por resolver».
create or replace function public.admin_patron_overview(p_admin_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  perform public.pack_admin_check(p_admin_id);
  return jsonb_build_object(
    'requests', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', q.id,
        'user_id', q.user_id,
        'player', coalesce(p.display_name, p.player_code),
        'code', p.player_code,
        'account_email', lower(u.email),
        'status', q.status,
        'reason', q.reason,
        'claimed_name', q.claimed_patreon_name,
        'claimed_email', q.claimed_patreon_email,
        'created_at', q.created_at,
        'csv', (select jsonb_build_object('name', c.name, 'discord', c.discord, 'patreon_tier', c.patreon_tier,
                                          'amount', c.amount, 'tier', c.tier)
                from public.patron_csv_members c where c.email = q.claimed_patreon_email),
        'others', coalesce((
          select jsonb_agg(jsonb_build_object('name', coalesce(o.display_name, o.player_code), 'code', o.player_code)
                           order by o.player_code)
          from public.profiles o
          where o.id <> q.user_id and o.id in (
            select l.user_id from public.patron_links l where l.patreon_email = q.claimed_patreon_email
            union
            select x.user_id from public.patron_requests x
            where x.claimed_patreon_email = q.claimed_patreon_email and x.status in ('pending', 'conflict', 'review'))), '[]'::jsonb)
      ) order by case q.status when 'conflict' then 0 when 'review' then 1 else 2 end, q.created_at, q.id)
      from public.patron_requests q
      join public.profiles p on p.id = q.user_id
      join auth.users u on u.id = q.user_id
      where q.status in ('pending', 'conflict', 'review')), '[]'::jsonb),
    'unverified', coalesce((
      select jsonb_agg(jsonb_build_object(
        'user_id', p.id, 'player', coalesce(p.display_name, p.player_code), 'code', p.player_code, 'account_email', lower(u.email))
        order by p.player_code)
      from public.profiles p join auth.users u on u.id = p.id
      where p.is_patron and p.patron_tier is null
        and not exists (select 1 from public.patron_links l where l.user_id = p.id)), '[]'::jsonb),
    'without_tier', coalesce((
      select jsonb_agg(jsonb_build_object(
        'email', c.email, 'name', c.name, 'discord', c.discord, 'patreon_tier', c.patreon_tier, 'amount', c.amount, 'reason', c.reason)
        order by c.email)
      from public.patron_csv_members c
      where c.tier is null and not exists (select 1 from public.patron_requests q
        where q.claimed_patreon_email = c.email and q.status in ('pending', 'conflict', 'review'))), '[]'::jsonb),
    'pinned', coalesce((
      select jsonb_agg(jsonb_build_object(
        'user_id', p.id, 'player', coalesce(p.display_name, p.player_code), 'code', p.player_code, 'tier', p.patron_tier,
        'email', l.patreon_email, 'pinned_by', coalesce(a.display_name, a.player_code), 'pinned_at', l.pinned_at)
        order by l.pinned_at desc, p.player_code)
      from public.patron_links l
      join public.profiles p on p.id = l.user_id
      left join public.profiles a on a.id = l.pinned_by
      where l.pinned), '[]'::jsonb),
    'last_import', (
      select jsonb_build_object('created_at', created_at, 'summary', summary)
      from public.patron_import_runs order by created_at desc, id limit 1),
    'tiers', (
      select coalesce(jsonb_object_agg(t.patron_tier, t.n), '{}'::jsonb)
      from (select patron_tier, count(*) as n from public.profiles where patron_tier is not null group by patron_tier) t));
end;
$$;

-- Buscar jugadores para ponerles o quitarles el nivel.
create or replace function public.admin_search_patrons(p_admin_id uuid, p_search text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_q text := lower(btrim(coalesce(p_search, '')));
begin
  perform public.pack_admin_check(p_admin_id);
  if char_length(v_q) < 2 then
    return '[]'::jsonb;
  end if;
  return coalesce((
    select jsonb_agg(x.j order by x.nombre, x.codigo)
    from (
      select coalesce(p.display_name, p.player_code) as nombre, p.player_code as codigo,
             jsonb_build_object(
               'user_id', p.id, 'player', coalesce(p.display_name, p.player_code), 'code', p.player_code,
               'account_email', lower(u.email), 'tier', p.patron_tier, 'is_patron', p.is_patron,
               'link_email', l.patreon_email, 'source', l.source, 'suspended', coalesce(l.suspended, false),
               'pinned', coalesce(l.pinned, false)) as j
      from public.profiles p
      join auth.users u on u.id = p.id
      left join public.patron_links l on l.user_id = p.id
      where position(v_q in lower(coalesce(p.display_name, ''))) > 0
         or position(v_q in lower(coalesce(p.player_code, ''))) > 0
         or position(v_q in lower(coalesce(u.email, ''))) > 0
         or position(v_q in coalesce(l.patreon_email, '')) > 0
      order by 1, 2
      limit 20) x), '[]'::jsonb);
end;
$$;

-- «Extra» de la próxima fecha de reparto de una regla de nivel (0 = sin extra).
create or replace function public.admin_set_pack_extra(p_admin_id uuid, p_rule_id uuid, p_quantity integer)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_rule public.pack_rules%rowtype;
  v_tz text;
  v_day date;
begin
  perform public.pack_admin_check(p_admin_id);
  perform pg_advisory_xact_lock(hashtext('pack_schedules_admin'));
  select * into v_rule from public.pack_rules where id = p_rule_id;
  if not found or v_rule.patron_tier is null or v_rule.cadence <> 'monthly' then
    raise exception 'El extra es solo para las reglas mensuales de un nivel de Patreon.';
  end if;
  if p_quantity is null or p_quantity not between 0 and 1000 then
    raise exception 'El extra va de 0 a 1000.';
  end if;
  select coalesce(schedule_timezone, 'America/Bogota') into v_tz from public.game_settings where id = true;
  v_day := (public.pack_schedule_first(v_rule.cadence, v_rule.day_of_month, null, false, v_rule.starts_on, public.game_now())
            at time zone v_tz)::date;
  if p_quantity = 0 then
    delete from public.pack_rule_extras where rule_id = p_rule_id and due_day = v_day;
  else
    insert into public.pack_rule_extras (rule_id, due_day, quantity) values (p_rule_id, v_day, p_quantity)
    on conflict (rule_id, due_day) do update set quantity = excluded.quantity;
  end if;
  return jsonb_build_object('due_day', v_day, 'quantity', p_quantity);
end;
$$;

-- El extra de la próxima fecha de cada regla de nivel mensual.
create or replace function public.admin_pack_extras(p_admin_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_tz text;
begin
  perform public.pack_admin_check(p_admin_id);
  select coalesce(schedule_timezone, 'America/Bogota') into v_tz from public.game_settings where id = true;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'rule_id', x.id, 'due_day', x.due_day,
      'quantity', coalesce((select e.quantity from public.pack_rule_extras e where e.rule_id = x.id and e.due_day = x.due_day), 0)))
    from (
      select r.id, (public.pack_schedule_first(r.cadence, r.day_of_month, null, false, r.starts_on, public.game_now())
                    at time zone v_tz)::date as due_day
      from public.pack_rules r
      where r.patron_tier is not null and r.cadence = 'monthly') x), '[]'::jsonb);
end;
$$;

-- ----------------------------------------------------------------------------
-- set_patron (misma firma): quitar borra el nivel; marcar devuelve las reglas de su nivel.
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
  v_created integer := 0;
  v_one jsonb;
  r record;
begin
  perform public.pack_admin_check(p_admin_id);
  perform pg_advisory_xact_lock(hashtext('pack_schedules_admin'));
  if p_es_patron is null then
    raise exception 'Falta decir si quedan como patrons o no.';
  end if;

  if p_es_patron then
    update public.profiles set is_patron = true where id = any (p_user_ids) and not is_patron;
    get diagnostics v_changed = row_count;
    for r in select id, patron_tier from public.profiles where id = any (p_user_ids) and patron_tier is not null order by id loop
      v_one := public.patron_apply_tier(r.id, r.patron_tier);
      v_resumed := v_resumed + (v_one ->> 'resumed')::integer;
      v_created := v_created + (v_one ->> 'created')::integer;
    end loop;
  else
    select count(*) into v_changed from public.profiles where id = any (p_user_ids) and is_patron;
    for r in select id from public.profiles where id = any (p_user_ids) order by id loop
      v_one := public.patron_apply_tier(r.id, null);
      perform public.patron_set_pin(r.id, p_admin_id, false);
      v_paused := v_paused + (v_one ->> 'paused')::integer;
    end loop;
  end if;

  return jsonb_build_object('changed', v_changed, 'created', v_created, 'resumed', v_resumed, 'paused', v_paused);
end;
$$;

-- Las reglas «Solo Patreons» de antes, sin nivel, ya no le aplican a nadie: se guarda lo vencido y se pausan.
do $viejas$
declare v_id uuid;
begin
  for v_id in
    select s.id from public.pack_rule_players s
    join public.pack_rules r on r.id = s.rule_id and r.audience = 'patrons' and r.patron_tier is null
    where s.is_active and s.removed_at is null
    order by s.id
  loop
    perform public.pack_schedule_accumulate(v_id);
    update public.pack_rule_players set is_active = false, paused_by_patron = true where id = v_id;
  end loop;
end
$viejas$;

-- ----------------------------------------------------------------------------
-- Permisos de las funciones nuevas (las reemplazadas conservan los suyos).
-- ----------------------------------------------------------------------------
do $permisos$
declare
  v_fn record;
  v_jugador text[] := array['my_patron_status', 'request_patron_check', 'mark_patron_notice_seen'];
  v_resto text[] := array['patron_tier_rank', 'patron_discord_norm', 'patron_discord_username', 'patron_grant_medals',
    'patron_revoke_medals', 'patron_apply_tier', 'patron_set_pin', 'patron_mark_request', 'patron_drop_claim', 'patron_evaluate_request',
    'patron_csv_apply', 'patron_csv_preview', 'review_patron_request', 'admin_assign_patron_email', 'admin_set_patron_tier',
    'admin_patron_bar', 'admin_patron_overview', 'admin_release_patron_pin', 'admin_search_patrons', 'admin_set_pack_extra', 'admin_pack_extras'];
begin
  for v_fn in
    select p.oid::regprocedure as firma, p.proname from pg_proc p
    where p.pronamespace = 'public'::regnamespace and p.proname = any (v_jugador || v_resto)
  loop
    execute format('revoke execute on function %s from public, anon, authenticated', v_fn.firma);
    execute format('grant execute on function %s to service_role', v_fn.firma);
    if v_fn.proname = any (v_jugador) then
      execute format('grant execute on function %s to authenticated', v_fn.firma);
    end if;
  end loop;
end
$permisos$;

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
  v_jugador text[] := array['my_patron_status', 'request_patron_check', 'mark_patron_notice_seen', 'get_my_pack_schedules'];
begin
  foreach v_tabla in array array['public.patron_requests', 'public.patron_links', 'public.patron_tier_map',
    'public.patron_tier_medals', 'public.patron_csv_members', 'public.patron_import_runs', 'public.pack_rule_extras',
    'public.patron_medal_log'] loop
    if not (select relrowsecurity from pg_class where oid = v_tabla::regclass)
       or has_any_column_privilege('anon', v_tabla, 'select')
       or has_any_column_privilege('authenticated', v_tabla, 'select')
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
      and (p.proname like 'patron\_%' or p.proname like 'admin\_patron%' or p.proname = any (v_jugador)
        or p.proname in ('review_patron_request', 'admin_assign_patron_email', 'admin_set_patron_tier', 'admin_search_patrons',
          'admin_release_patron_pin',
          'admin_set_pack_extra', 'admin_pack_extras', 'set_patron', 'admin_save_pack_rule', 'admin_update_pack_schedules',
          'admin_create_pack_schedule', 'pack_schedule_next', 'pack_schedule_check', 'pack_schedule_accumulate',
          'pack_rule_create_rows'))
  loop
    if has_function_privilege('anon', v_fn.oid, 'execute')
       or has_function_privilege('authenticated', v_fn.oid, 'execute') <> (v_fn.proname = any (v_jugador))
       or not has_function_privilege('service_role', v_fn.oid, 'execute') then
      raise exception 'Permisos incorrectos en la función %. Se deshace todo.', v_fn.proname;
    end if;
  end loop;

  if has_column_privilege('authenticated', 'public.profiles', 'patron_tier', 'update') then
    raise exception 'Un jugador podría ponerse un nivel de Patreon. Se deshace todo.';
  end if;
end
$verificar$;

commit;

notify pgrst, 'reload schema';
