-- ============================================================================
-- BORRADO DE CUENTAS -- una sola función central que borra todos los datos de
-- un jugador, para que el jugador (desde /cuenta/eliminar) y el admin (desde
-- /admin/usuarios) borren cuentas igual. Después de esta función, la acción de
-- servidor borra al usuario de Auth con auth.admin.deleteUser: si eso falla, la
-- base ya quedó limpia y la acción se puede reintentar (la función no falla con
-- una cuenta a medio borrar).
--
-- Cambios a lo existente (aprobados): trades.sender_id, trades.receiver_id y
-- trade_items.user_id pasan a ON DELETE SET NULL y aceptan null. No se renombra
-- ni se elimina ninguna columna. Así, cuando se borra una cuenta, el otro
-- jugador conserva sus intercambios (los pendientes como "cancelado" y los
-- aceptados en su historial) con "Cuenta eliminada" en lugar del nombre. Si las
-- dos cuentas de un intercambio quedan borradas, el intercambio se elimina.
--
-- contacts.contact_user_id y blocked_users.blocked_id siguen en CASCADE a
-- propósito (aprobado): son listas del propio jugador que ya no sirven cuando
-- la otra cuenta no existe.
--
-- Nuevo:
--   account_deletions                 solo para contar borrados (id, fecha,
--                                     origen). NO guarda correo ni id de usuario.
--                                     RLS activado, GRANT solo a service_role.
--   delete_user_account(p_user_id, p_source)   SECURITY DEFINER, solo
--                                     service_role. Rechaza borrar a un admin.
--
-- FUTURO (no se hace ahora): purga automática de cuentas inactivas. Cuando se
-- haga, debe llamar a delete_user_account(id, 'system') y luego borrar en Auth,
-- igual que las acciones de servidor; account_deletions ya acepta 'system'.
--
-- Hora: game_now(). Rollback: supabase/rollback/borrado_cuentas_rollback.sql
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase
-- (primero en el proyecto de pruebas).
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- 1. Intercambios: la otra cuenta puede quedar vacía (SET NULL, sin NOT NULL).
-- ----------------------------------------------------------------------------
alter table public.trades
  alter column sender_id drop not null,
  alter column receiver_id drop not null;

alter table public.trades drop constraint trades_sender_id_fkey;
alter table public.trades
  add constraint trades_sender_id_fkey
  foreign key (sender_id) references auth.users (id) on delete set null;

alter table public.trades drop constraint trades_receiver_id_fkey;
alter table public.trades
  add constraint trades_receiver_id_fkey
  foreign key (receiver_id) references auth.users (id) on delete set null;

alter table public.trade_items alter column user_id drop not null;

alter table public.trade_items drop constraint trade_items_user_id_fkey;
alter table public.trade_items
  add constraint trade_items_user_id_fkey
  foreign key (user_id) references auth.users (id) on delete set null;

comment on column public.trades.sender_id is
  'Quien propone. Null = esa cuenta fue eliminada (el intercambio queda en el historial del otro jugador).';
comment on column public.trades.receiver_id is
  'Quien recibe. Null = esa cuenta fue eliminada (el intercambio queda en el historial del otro jugador).';
comment on column public.trade_items.user_id is
  'Dueño de la carta en el intercambio. Null = esa cuenta fue eliminada.';

-- ----------------------------------------------------------------------------
-- 2. account_deletions: solo para contar. Sin correo ni id de usuario.
-- ----------------------------------------------------------------------------
create table public.account_deletions (
  id uuid primary key default gen_random_uuid(),
  deleted_at timestamptz not null default public.game_now(),
  source text not null check (source in ('player', 'admin', 'system'))
);

comment on table public.account_deletions is
  'Una fila por cuenta eliminada, solo para contar. No guarda correo ni identificador del usuario.';

alter table public.account_deletions enable row level security;

revoke all on table public.account_deletions from public, anon, authenticated;
grant all on table public.account_deletions to service_role;

-- ----------------------------------------------------------------------------
-- 3. delete_user_account: borra todos los datos del usuario en una sola
--    transacción (o todo o nada). No borra datos de otros jugadores ni de la
--    configuración del juego.
-- ----------------------------------------------------------------------------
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
    'rows', v_detail
  );
end;
$$;

revoke execute on function public.delete_user_account(uuid, text) from public, anon, authenticated;
grant execute on function public.delete_user_account(uuid, text) to service_role;

comment on function public.delete_user_account(uuid, text) is
  'Borra todos los datos de una cuenta (no la de Auth: eso lo hace la acción de servidor después). Solo service_role. Rechaza admins.';

-- ----------------------------------------------------------------------------
-- Verificación: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  v_regla "char";
  v_abierta text;
begin
  -- Las tres columnas: SET NULL y aceptan null.
  select confdeltype into v_regla from pg_constraint where conname = 'trades_sender_id_fkey' and conrelid = 'public.trades'::regclass;
  if v_regla is distinct from 'n' then raise exception 'trades.sender_id no quedó en SET NULL. Se deshace todo.'; end if;
  select confdeltype into v_regla from pg_constraint where conname = 'trades_receiver_id_fkey' and conrelid = 'public.trades'::regclass;
  if v_regla is distinct from 'n' then raise exception 'trades.receiver_id no quedó en SET NULL. Se deshace todo.'; end if;
  select confdeltype into v_regla from pg_constraint where conname = 'trade_items_user_id_fkey' and conrelid = 'public.trade_items'::regclass;
  if v_regla is distinct from 'n' then raise exception 'trade_items.user_id no quedó en SET NULL. Se deshace todo.'; end if;

  if exists (
    select 1 from information_schema.columns
    where table_schema = 'public'
      and ((table_name = 'trades' and column_name in ('sender_id', 'receiver_id'))
        or (table_name = 'trade_items' and column_name = 'user_id'))
      and is_nullable = 'NO'
  ) then
    raise exception 'Alguna de las tres columnas sigue con NOT NULL. Se deshace todo.';
  end if;

  -- La función: solo service_role, nada abierto a PUBLIC.
  select p.oid::regprocedure::text into v_abierta
  from pg_proc p
  cross join lateral aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
  where p.oid = 'public.delete_user_account(uuid, text)'::regprocedure
    and a.grantee = 0 and a.privilege_type = 'EXECUTE';
  if v_abierta is not null
     or has_function_privilege('anon', 'public.delete_user_account(uuid, text)', 'execute')
     or has_function_privilege('authenticated', 'public.delete_user_account(uuid, text)', 'execute')
     or not has_function_privilege('service_role', 'public.delete_user_account(uuid, text)', 'execute') then
    raise exception 'delete_user_account no quedó cerrada solo para service_role. Se deshace todo.';
  end if;

  -- La tabla: RLS activado, solo service_role.
  if not (select relrowsecurity from pg_class where oid = 'public.account_deletions'::regclass)
     or has_table_privilege('anon', 'public.account_deletions', 'select,insert,update,delete')
     or has_table_privilege('authenticated', 'public.account_deletions', 'select,insert,update,delete')
     or not has_table_privilege('service_role', 'public.account_deletions', 'select,insert,update,delete') then
    raise exception 'account_deletions no quedó con RLS y solo service_role. Se deshace todo.';
  end if;

  -- No puede quedar ninguna tabla con llave a usuarios sin regla clara: si no,
  -- delete_user_account fallaría siempre.
  if exists (
    select 1 from pg_constraint c
    where c.contype = 'f' and c.confrelid = 'auth.users'::regclass
      and c.connamespace = 'public'::regnamespace
      and c.confdeltype not in ('c', 'n')
  ) then
    raise exception 'Hay una tabla con llave a usuarios sin CASCADE ni SET NULL. Se deshace todo.';
  end if;
end
$verificar$;

commit;

notify pgrst, 'reload schema';
