-- ============================================================================
-- BORRADO DE CUENTAS: también los mensajes de intercambio que escribió la persona.
--
-- delete_user_account es la de 20260930000000 con un paso más: antes de dejar sus intercambios sin remitente, vacía el
-- mensaje de los que él propuso. Los mensajes que otros le escribieron se quedan. No cambia la firma ni los permisos.
--
-- Además, una sola vez, deja sin mensaje los intercambios que ya no tienen remitente. Eso no se puede deshacer. Al
-- final dice cuántos fueron.
--
-- Rollback: supabase/rollback/borrado_mensajes_rollback.sql (devuelve la función; los mensajes borrados no vuelven).
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase (primero en el proyecto de pruebas).
-- ============================================================================

begin;

create or replace function public.delete_user_account(p_user_id uuid, p_source text default 'system')
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_profile_found boolean;
  v_is_admin boolean;
  v_auth_found boolean;
  v_cancelled integer := 0;
  v_anon_trades integer := 0;
  v_anon_items integer := 0;
  v_deleted_trades integer := 0;
  v_messages integer := 0;
  v_n integer;
  v_detail jsonb := '{}'::jsonb;
  r record;
begin
  if p_user_id is null then
    raise exception 'Falta la cuenta a eliminar.';
  end if;
  if p_source is null or p_source not in ('player', 'admin', 'system') then
    raise exception 'El origen del borrado tiene que ser player, admin o system.';
  end if;

  -- Bloquea el perfil para que nada lo cambie mientras se borra.
  select true, coalesce(is_admin, false)
    into v_profile_found, v_is_admin
  from public.profiles
  where id = p_user_id
  for update;
  v_profile_found := coalesce(v_profile_found, false);

  select exists (select 1 from auth.users where id = p_user_id) into v_auth_found;

  if not v_profile_found and not v_auth_found then
    raise exception 'Esa cuenta no existe.';
  end if;

  if coalesce(v_is_admin, false) then
    raise exception 'No se puede eliminar una cuenta de administrador. Primero quítale el rol de administrador.';
  end if;

  -- a) Intercambios pendientes: pasan a 'cancelado' (el otro jugador los ve
  --    cancelados). No hay cartas que liberar: un intercambio no reserva
  --    cartas, solo las mueve al aceptarse.
  update public.trades
  set status = 'cancelado', resolved_at = public.game_now()
  where status = 'pendiente'
    and (sender_id = p_user_id or receiver_id = p_user_id);
  get diagnostics v_cancelled = row_count;

  --    Los mensajes que ESCRIBIÓ se borran (van antes de vaciar sender_id). Los que le escribieron otros son de ellos
  --    y se quedan.
  update public.trades set message = null where sender_id = p_user_id and message is not null;
  get diagnostics v_messages = row_count;

  --    Todos sus intercambios quedan anónimos de su lado...
  update public.trades set sender_id = null where sender_id = p_user_id;
  get diagnostics v_n = row_count;
  v_anon_trades := v_n;
  update public.trades set receiver_id = null where receiver_id = p_user_id;
  get diagnostics v_n = row_count;
  v_anon_trades := v_anon_trades + v_n;
  update public.trade_items set user_id = null where user_id = p_user_id;
  get diagnostics v_anon_items = row_count;

  --    ...y si ya no queda ninguna de las dos cuentas, el intercambio se borra
  --    (sus trade_items se van en cascada).
  delete from public.trades where sender_id is null and receiver_id is null;
  get diagnostics v_deleted_trades = row_count;

  -- b) Todo lo demás, recorriendo el catálogo: cualquier tabla de public con
  --    una llave foránea a auth.users, incluidas las que se agreguen después.
  --    Se respeta lo que cada tabla declara: CASCADE -> se borran las filas;
  --    SET NULL -> se vacía la columna. Si alguna tabla no declara qué hacer
  --    (NO ACTION / RESTRICT / SET DEFAULT), se detiene todo: hay que decidirlo
  --    en su migración antes de poder borrar cuentas. El perfil va al final.
  --    El orden de dependencias lo resuelven las cascadas internas
  --    (decks -> deck_cards, gifts, etc.).
  for r in
    select c.conrelid::regclass as tabla,
           a.attname as columna,
           c.confdeltype as regla
    from pg_constraint c
    join pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1]
    where c.contype = 'f'
      and c.confrelid = 'auth.users'::regclass
      and c.connamespace = 'public'::regnamespace
      and cardinality(c.conkey) = 1
      and c.conrelid <> 'public.profiles'::regclass
    order by c.conrelid::regclass::text, a.attname
  loop
    if r.regla = 'c' then
      execute format('delete from %s where %I = $1', r.tabla, r.columna) using p_user_id;
    elsif r.regla = 'n' then
      execute format('update %s set %I = null where %I = $1', r.tabla, r.columna, r.columna) using p_user_id;
    else
      raise exception 'La tabla % (columna %) apunta a usuarios sin ON DELETE CASCADE ni SET NULL. No se borró nada.',
        r.tabla, r.columna;
    end if;
    get diagnostics v_n = row_count;
    if v_n > 0 then
      v_detail := v_detail || jsonb_build_object(r.tabla::text || '.' || r.columna, v_n);
    end if;
  end loop;

  -- El perfil, al final.
  delete from public.profiles where id = p_user_id;

  -- Solo se cuenta una vez: si es un reintento (el perfil ya no estaba porque
  -- antes falló el borrado en Auth), no se vuelve a sumar.
  if v_profile_found then
    insert into public.account_deletions (source) values (p_source);
  end if;

  return jsonb_build_object(
    'profile_found', v_profile_found,
    'trades_cancelled', v_cancelled,
    'trades_anonymized', v_anon_trades,
    'trade_items_anonymized', v_anon_items,
    'trades_deleted', v_deleted_trades,
    'trade_messages_deleted', v_messages,
    'rows', v_detail
  );
end;
$$;

revoke execute on function public.delete_user_account(uuid, text) from public, anon, authenticated;
grant execute on function public.delete_user_account(uuid, text) to service_role;

drop table if exists pg_temp._huerfanos;
create temp table _huerfanos (n integer) on commit preserve rows;
with limpiados as (
  update public.trades set message = null where sender_id is null and message is not null returning 1
)
insert into _huerfanos select count(*) from limpiados;

do $verificar$
begin
  if has_function_privilege('anon', 'public.delete_user_account(uuid, text)', 'execute')
     or has_function_privilege('authenticated', 'public.delete_user_account(uuid, text)', 'execute')
     or not has_function_privilege('service_role', 'public.delete_user_account(uuid, text)', 'execute')
     or exists (select 1 from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
                where p.oid = 'public.delete_user_account(uuid, text)'::regprocedure and x.grantee = 0 and x.privilege_type = 'EXECUTE')
     or not exists (select 1 from pg_proc p where p.oid = 'public.delete_user_account(uuid, text)'::regprocedure and p.prosecdef
                    and p.proconfig = array['search_path=public']) then
    raise exception 'delete_user_account no quedó cerrada solo para service_role, con search_path fijo. Se deshace todo.';
  end if;
  if exists (select 1 from public.trades where sender_id is null and message is not null) then
    raise exception 'Quedaron mensajes en intercambios sin remitente. Se deshace todo.';
  end if;
end
$verificar$;

commit;

notify pgrst, 'reload schema';

select n as intercambios_sin_remitente_vaciados from _huerfanos;
