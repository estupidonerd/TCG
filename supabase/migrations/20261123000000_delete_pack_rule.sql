-- ============================================================================
-- ELIMINAR REGLAS DE SOBRES AUTOMÁTICOS (1.4.C).
--
-- Una sola función nueva, admin_delete_pack_rule, solo para service_role:
--   * p_dry_run = true (por defecto): solo cuenta el impacto y no cambia nada.
--   * p_dry_run = false: borra la regla, sus programaciones por jugador, sus
--     «extra» y el registro de sobres abiertos con ella, en una transacción.
--
-- No se tocan cartas, sobres ya abiertos, medallas, contadores de medallas ni
-- las programaciones de otras reglas o hechas a mano. No cambia ninguna
-- función, tabla ni columna.
--
-- Rollback: supabase/rollback/eliminar_reglas_rollback.sql
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase
-- (primero en el proyecto de pruebas), con «Run».
-- ============================================================================

begin;

do $previas$
begin
  if to_regclass('public.pack_rule_extras') is null then
    raise exception 'Falta la actualización de Patreon (20261122000000). Se deshace todo.';
  end if;
end
$previas$;

create or replace function public.admin_delete_pack_rule(p_admin_id uuid, p_rule_id uuid, p_dry_run boolean default true)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
  v_players integer := 0;
  v_holders integer := 0;
  v_unclaimed integer := 0;
begin
  perform public.pack_admin_check(p_admin_id);
  perform pg_advisory_xact_lock(hashtext('pack_schedules_admin'));
  -- Con la regla bloqueada nadie le crea programaciones mientras tanto.
  perform 1 from public.pack_rules where id = p_rule_id for update;
  if not found then
    raise exception 'Esa regla no existe.';
  end if;

  begin
    -- Los sobres se suman cuando el jugador entra: antes de contar se crean las programaciones que faltan y se suma
    -- lo vencido, para que el número sea el verdadero. En la vista previa todo esto se deshace.
    perform public.pack_rule_create_rows(p_rule_id, null, null);
    for v_id in select id from public.pack_rule_players where rule_id = p_rule_id and removed_at is null order by id loop
      perform public.pack_schedule_accumulate(v_id);
    end loop;

    -- Se bloquean las filas: quien esté abriendo un sobre de esta regla termina antes o ya no lo encuentra.
    perform 1 from public.pack_rule_players where rule_id = p_rule_id order by id for update;

    select count(*), count(*) filter (where stored_count > 0), coalesce(sum(stored_count), 0)
      into v_players, v_holders, v_unclaimed
    from public.pack_rule_players
    where rule_id = p_rule_id and removed_at is null;

    if p_dry_run is not false then
      raise exception using errcode = 'PDRY1';
    end if;

    delete from public.pack_rule_claims c
    using public.pack_rule_players s
    where s.id = c.player_row_id and s.rule_id = p_rule_id;
    delete from public.pack_rule_players where rule_id = p_rule_id;
    -- Los «extra» se van con la regla (ON DELETE CASCADE).
    delete from public.pack_rules where id = p_rule_id;
  exception
    when sqlstate 'PDRY1' then
      null;
  end;

  return jsonb_build_object(
    'players', v_players,
    'holders', v_holders,
    'unclaimed', v_unclaimed,
    'deleted', p_dry_run is false);
end;
$$;

revoke execute on function public.admin_delete_pack_rule(uuid, uuid, boolean) from public, anon, authenticated;
grant execute on function public.admin_delete_pack_rule(uuid, uuid, boolean) to service_role;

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
declare v_fn regprocedure := 'public.admin_delete_pack_rule(uuid, uuid, boolean)'::regprocedure;
begin
  if has_function_privilege('anon', v_fn, 'execute')
     or has_function_privilege('authenticated', v_fn, 'execute')
     or not has_function_privilege('service_role', v_fn, 'execute') then
    raise exception 'Permisos incorrectos en admin_delete_pack_rule. Se deshace todo.';
  end if;
end
$verificar$;

commit;

notify pgrst, 'reload schema';
