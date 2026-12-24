-- ============================================================================
-- ROLLBACK de 20261122000000_patreon: quita Patreon (2.16.B) y devuelve el motor de sobres a como estaba.
--
-- Borra las tablas de Patreon (solicitudes, vínculos, copia del CSV, extras, registro de medallas quitadas) y
-- las columnas nuevas. No quita medallas ni sobres ya guardados. Las reglas de nivel quedan APAGADAS (sin nivel
-- le aplicarían a cualquier Patreon); las de «último día» pasan al día 28 y las de 0 sobres a 1, apagadas.
-- Se puede correr dos veces. Con «Run».
-- ============================================================================

begin;

do $datos$
begin
  if exists (select 1 from information_schema.columns
             where table_schema = 'public' and table_name = 'pack_rules' and column_name = 'patron_tier') then
    update public.pack_rule_players s set is_active = false, paused_by_patron = true
    from public.pack_rules r
    where r.id = s.rule_id and r.patron_tier is not null and s.is_active and s.removed_at is null;
    update public.pack_rules set is_active = false where patron_tier is not null;
    update public.pack_rules set quantity = 1, is_active = false where quantity = 0;
    update public.pack_rules set day_of_month = 28 where day_of_month = 0;
    update public.pack_rule_players set quantity = 1, is_active = false where quantity = 0;
    update public.pack_rule_players set day_of_month = 28 where day_of_month = 0;
  end if;
end
$datos$;

drop function if exists public.my_patron_status();
drop function if exists public.request_patron_check(text, text);
drop function if exists public.mark_patron_notice_seen();
drop function if exists public.patron_csv_preview(uuid, jsonb);
drop function if exists public.patron_csv_apply(uuid, jsonb, boolean);
drop function if exists public.review_patron_request(uuid, uuid, boolean, text, text, text, text, boolean);
drop function if exists public.admin_assign_patron_email(uuid, text, uuid, text, text, boolean);
drop function if exists public.admin_set_patron_tier(uuid, uuid, text, text, boolean);
drop function if exists public.admin_release_patron_pin(uuid, uuid);
drop function if exists public.admin_patron_bar(uuid);
drop function if exists public.admin_patron_overview(uuid);
drop function if exists public.admin_search_patrons(uuid, text);
drop function if exists public.admin_set_pack_extra(uuid, uuid, integer);
drop function if exists public.admin_pack_extras(uuid);
drop function if exists public.patron_evaluate_request(uuid);
drop function if exists public.patron_drop_claim(uuid, text, uuid, text, text);
drop function if exists public.patron_mark_request(uuid, text, text, text, text, uuid);
drop function if exists public.patron_apply_tier(uuid, text);
drop function if exists public.patron_set_pin(uuid, uuid, boolean);
drop function if exists public.patron_revoke_medals(uuid, uuid, text);
drop function if exists public.patron_grant_medals(uuid, text);
drop function if exists public.patron_discord_username(uuid);
drop function if exists public.patron_discord_norm(text);
drop function if exists public.patron_tier_rank(text);

-- Las funciones de sobres, como en 20261113000000_auto_packs (create or replace conserva sus permisos).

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

drop table if exists public.patron_requests, public.patron_links, public.patron_tier_map, public.patron_tier_medals,
  public.patron_csv_members, public.patron_import_runs, public.pack_rule_extras, public.patron_medal_log;

alter table public.pack_rules drop constraint if exists pack_rules_quantity_zero;
alter table public.pack_rules drop constraint if exists pack_rules_patron_tier_audience;
alter table public.pack_rules drop column if exists patron_tier;

alter table public.pack_rules drop constraint if exists pack_rules_day_of_month_check;
alter table public.pack_rules add constraint pack_rules_day_of_month_check check (day_of_month between 1 and 28);
alter table public.pack_rules drop constraint if exists pack_rules_quantity_check;
alter table public.pack_rules add constraint pack_rules_quantity_check check (quantity between 1 and 1000);
alter table public.pack_rule_players drop constraint if exists pack_rule_players_day_of_month_check;
alter table public.pack_rule_players add constraint pack_rule_players_day_of_month_check check (day_of_month between 1 and 28);
alter table public.pack_rule_players drop constraint if exists pack_rule_players_quantity_check;
alter table public.pack_rule_players add constraint pack_rule_players_quantity_check check (quantity between 1 and 1000);

alter table public.game_settings drop constraint if exists game_settings_patron_cuts_order;
alter table public.game_settings
  drop column if exists patreon_message_url,
  drop column if exists patreon_message_template,
  drop column if exists patron_cut_acolito,
  drop column if exists patron_cut_heraldo;
alter table public.profiles drop column if exists patron_tier;

commit;

notify pgrst, 'reload schema';
