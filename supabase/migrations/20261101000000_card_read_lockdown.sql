-- ============================================================================
-- CIERRE DE LA LECTURA DIRECTA DE `user_cards` Y `cards` POR LA API.
--
-- Hoy cualquier jugador con sesión puede leer, con la llave pública del navegador, la colección COMPLETA de
-- cualquier otro (user_cards_select_public: using (true)), y cualquiera, incluso sin sesión, puede listar todas las
-- cartas, también las secretas, las variantes y las inactivas (cards_select_public: using (true)).
--
--   user_cards  solo se leen las filas propias (user_id = auth.uid()). Lo ajeno pasa por funciones SECURITY DEFINER.
--   cards       se lee si: eres admin; o la carta está activa y NO es secreta (is_card_secret); o la tienes
--               (quantity > 0); o aparece en uno de tus intercambios (la bandeja muestra lo que te ofrecen).
--               Una carta inactiva solo la ve el admin, quien la tiene o quien la tiene en un intercambio.
--   anon        ya no lee ninguna de las dos (ninguna pantalla pública las usaba).
--
-- Funciones nuevas (REVOKE ... FROM PUBLIC y GRANT solo a authenticated; ninguna a anon):
--   is_current_user_admin()               profiles.is_admin del que llama. Lo usa la política de cards.
--   get_player_tradeable_cards(uuid)      lo que otro jugador marcó como disponible para intercambio (public_quantity
--                                         > 0), sin secretas ni inactivas, con las reglas de create_trade para
--                                         elegir destinatario (sesión, no inhabilitado, existe, no eres tú, sin
--                                         bloqueo). Es lo único de otro jugador que se lee, y solo card_id y
--                                         public_quantity.
--   get_card_set_ids(uuid[])              id -> set_id de las cartas pedidas (hasta 300): lo usa el lote de marcos de
--                                         2.21 para cartas que llegan de funciones de Postgres.
--
-- Además se revocan INSERT, UPDATE, DELETE y TRUNCATE de anon y authenticated en las dos tablas (la RLS ya los
-- impedía, salvo TRUNCATE; toda escritura pasa por service_role o por funciones SECURITY DEFINER) y TODO a anon.
--
-- No se renombra ni se elimina ninguna columna. is_card_secret no se toca: 1.3 la extiende y la política la sigue.
-- Rollback: supabase/rollback/cierre_lectura_cartas_rollback.sql
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase (primero en Pruebas).
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- is_current_user_admin(): STABLE, con search_path fijo. Se evalúa una vez por consulta, no por fila (en la política
-- va dentro de un select).
-- ----------------------------------------------------------------------------
create or replace function public.is_current_user_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((select p.is_admin from public.profiles p where p.id = (select auth.uid())), false);
$$;

revoke execute on function public.is_current_user_admin() from public, anon;
grant execute on function public.is_current_user_admin() to authenticated;

-- ----------------------------------------------------------------------------
-- Lo de otro jugador que sí se puede ver: lo que marcó como disponible para intercambio.
-- ----------------------------------------------------------------------------
create or replace function public.get_player_tradeable_cards(p_user_id uuid)
returns table (card_id uuid, public_quantity integer)
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
begin
  -- Mismas reglas que create_trade para elegir con quién se intercambia.
  if v_user_id is null then
    raise exception 'Tienes que iniciar sesión para ver las cartas de otro jugador.';
  end if;
  if public.is_banned(v_user_id) then
    raise exception 'Tu cuenta está inhabilitada temporalmente y no puede proponer intercambios.';
  end if;
  if p_user_id is null then
    raise exception 'Elige con quién quieres intercambiar.';
  end if;
  if p_user_id = v_user_id then
    raise exception 'No puedes proponerte un intercambio a ti mismo.';
  end if;
  if not exists (select 1 from public.profiles pr where pr.id = p_user_id) then
    raise exception 'Ese jugador no existe.';
  end if;
  if exists (
    select 1 from public.blocked_users b
    where (b.blocker_id = v_user_id and b.blocked_id = p_user_id)
       or (b.blocker_id = p_user_id and b.blocked_id = v_user_id)
  ) then
    raise exception 'No puedes proponer un intercambio con este jugador.';
  end if;

  -- Solo card_id y public_quantity de lo que marcó como disponible. Las secretas (is_card_secret) no se pueden pedir
  -- en intercambios, y las inactivas aún no se publican: ninguna sale.
  return query
    select uc.card_id, uc.public_quantity
    from public.user_cards uc
    join public.cards c on c.id = uc.card_id
    where uc.user_id = p_user_id
      and uc.public_quantity > 0
      and c.is_active
      and not public.is_card_secret(c.id);
end;
$$;

revoke execute on function public.get_player_tradeable_cards(uuid) from public, anon;
grant execute on function public.get_player_tradeable_cards(uuid) to authenticated;

-- ----------------------------------------------------------------------------
-- id -> set_id de las cartas pedidas (hasta 300). Solo el id de la expansión, sin ningún otro dato de la carta.
-- ----------------------------------------------------------------------------
create or replace function public.get_card_set_ids(p_card_ids uuid[])
returns table (id uuid, set_id uuid)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'Tienes que iniciar sesión.';
  end if;
  if p_card_ids is null or cardinality(p_card_ids) = 0 then
    return;
  end if;
  if cardinality(p_card_ids) > 300 then
    raise exception 'Demasiadas cartas en una sola consulta (máximo 300).';
  end if;

  return query
    select c.id, c.set_id
    from public.cards c
    where c.id = any (p_card_ids);
end;
$$;

revoke execute on function public.get_card_set_ids(uuid[]) from public, anon;
grant execute on function public.get_card_set_ids(uuid[]) to authenticated;

-- ----------------------------------------------------------------------------
-- Políticas
-- ----------------------------------------------------------------------------
drop policy if exists user_cards_select_public on public.user_cards;

create policy user_cards_select_own
  on public.user_cards for select
  to authenticated
  using (user_id = (select auth.uid()));

drop policy if exists cards_select_public on public.cards;

create policy cards_select_visible
  on public.cards for select
  to authenticated
  using (
    (select public.is_current_user_admin())
    or (cards.is_active and not public.is_card_secret(cards.id))
    or exists (
      select 1 from public.user_cards uc
      where uc.user_id = (select auth.uid()) and uc.card_id = cards.id and uc.quantity > 0
    )
    or exists (
      select 1
      from public.trade_items ti
      join public.trades t on t.id = ti.trade_id
      where ti.card_id = cards.id
        and ((select auth.uid()) = t.sender_id or (select auth.uid()) = t.receiver_id)
    )
  );

-- ----------------------------------------------------------------------------
-- Permisos de tabla: anon no necesita nada de las dos; authenticated solo lee (toda escritura es de service_role o de
-- funciones SECURITY DEFINER).
-- ----------------------------------------------------------------------------
revoke all on table public.cards from anon;
revoke all on table public.user_cards from anon;
revoke insert, update, delete, truncate on table public.cards from authenticated;
revoke insert, update, delete, truncate on table public.user_cards from authenticated;

comment on function public.is_current_user_admin() is
  'true si quien llama es admin (profiles.is_admin). La usa la política de lectura de cards.';
comment on function public.get_player_tradeable_cards(uuid) is
  'Cartas que otro jugador marcó como disponibles para intercambio (card_id y public_quantity), sin secretas ni inactivas. Mismas reglas que create_trade para elegir destinatario.';
comment on function public.get_card_set_ids(uuid[]) is
  'id -> set_id de las cartas pedidas (hasta 300).';

-- ----------------------------------------------------------------------------
-- Autoverificación: si algo falla, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  v_n integer;
  v_f text;
begin
  -- Políticas: exactamente una por tabla, las nuevas.
  select count(*) into v_n from pg_policies
  where schemaname = 'public' and tablename = 'cards'
    and policyname = 'cards_select_visible' and cmd = 'SELECT' and roles = '{authenticated}';
  if v_n <> 1 or (select count(*) from pg_policies where schemaname = 'public' and tablename = 'cards') <> 1 then
    raise exception 'cards debe quedar con una sola política (cards_select_visible, para authenticated). Se deshace todo.';
  end if;

  select count(*) into v_n from pg_policies
  where schemaname = 'public' and tablename = 'user_cards'
    and policyname = 'user_cards_select_own' and cmd = 'SELECT' and roles = '{authenticated}';
  if v_n <> 1 or (select count(*) from pg_policies where schemaname = 'public' and tablename = 'user_cards') <> 1 then
    raise exception 'user_cards debe quedar con una sola política (user_cards_select_own, para authenticated). Se deshace todo.';
  end if;

  -- RLS sigue activo en las dos.
  if exists (
    select 1 from pg_class
    where oid in ('public.cards'::regclass, 'public.user_cards'::regclass) and not relrowsecurity
  ) then
    raise exception 'cards y user_cards deben tener RLS activado. Se deshace todo.';
  end if;

  -- Permisos de tabla: anon nada; authenticated solo SELECT (y REFERENCES/TRIGGER, que no se tocan); service_role todo.
  if exists (
    select 1 from information_schema.role_table_grants
    where table_schema = 'public' and table_name in ('cards', 'user_cards') and grantee = 'anon'
  ) then
    raise exception 'anon no debe tener ningún permiso sobre cards ni user_cards. Se deshace todo.';
  end if;
  if exists (
    select 1 from information_schema.role_table_grants
    where table_schema = 'public' and table_name in ('cards', 'user_cards') and grantee = 'authenticated'
      and privilege_type in ('INSERT', 'UPDATE', 'DELETE', 'TRUNCATE')
  ) then
    raise exception 'authenticated no debe poder escribir en cards ni user_cards. Se deshace todo.';
  end if;
  select count(*) into v_n from information_schema.role_table_grants
  where table_schema = 'public' and table_name in ('cards', 'user_cards') and grantee = 'service_role'
    and privilege_type in ('SELECT', 'INSERT', 'UPDATE', 'DELETE');
  if v_n <> 8 then
    raise exception 'service_role debe seguir con SELECT, INSERT, UPDATE y DELETE en cards y user_cards. Se deshace todo.';
  end if;

  -- Funciones nuevas: authenticated sí; anon y PUBLIC no.
  for v_f in select unnest(array[
    'public.is_current_user_admin()',
    'public.get_player_tradeable_cards(uuid)',
    'public.get_card_set_ids(uuid[])'
  ]) loop
    if not has_function_privilege('authenticated', v_f, 'execute') then
      raise exception '% debe poder ejecutarla authenticated. Se deshace todo.', v_f;
    end if;
    if has_function_privilege('anon', v_f, 'execute') then
      raise exception '% no debe poder ejecutarla anon. Se deshace todo.', v_f;
    end if;
    if not (select prosecdef from pg_proc where oid = v_f::regprocedure) then
      raise exception '% debe ser SECURITY DEFINER. Se deshace todo.', v_f;
    end if;
  end loop;

  -- is_card_secret ya es STABLE y SECURITY DEFINER (la política la llama por fila).
  if not exists (
    select 1 from pg_proc
    where oid = 'public.is_card_secret(uuid)'::regprocedure and provolatile = 's' and prosecdef
  ) then
    raise exception 'is_card_secret debe ser STABLE y SECURITY DEFINER. Se deshace todo.';
  end if;
end
$verificar$;

-- Toda columna que apunta a usuarios declara su ON DELETE (CASCADE o SET NULL).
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
