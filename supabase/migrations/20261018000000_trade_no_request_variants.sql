-- ============================================================================
-- VARIANTES SECRETAS (2.7.C): una carta variante (cards.variant_of no nulo) NUNCA se puede
-- PEDIR en un intercambio: solo se puede ofrecer. Una variante que el jugador no tiene solo se
-- le revela cuando otro jugador se la ofrece.
--
-- Solo reemplaza create_trade (la versión vigente es la de 20260912000000_tuteo_fixes): el
-- cuerpo completo igual, más UNA validación nueva en el bucle del pedido: si la carta pedida
-- tiene variant_of no nulo, error «Esa carta no se puede pedir.» y no se crea nada. La
-- validación va antes de mirar si la carta existe o si la otra persona la tiene, para que el
-- error sea el mismo tenga o no tenga esa carta. No cambia ninguna otra regla, no toca
-- accept_trade ni ninguna tabla o columna.
--
-- Los permisos se repiten igual que en la matriz aprobada (20260924000000): nada para PUBLIC ni
-- anon, EXECUTE para authenticated y service_role.
--
-- Rollback: supabase/rollback/variantes_secretas_rollback.sql (la definición anterior).
-- ============================================================================

begin;

create or replace function public.create_trade(
  p_receiver_id uuid,
  p_message text,
  p_offer jsonb,
  p_request jsonb
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_trade_id uuid;
  v_item jsonb;
  v_card_id uuid;
  v_quantity integer;
  v_committed integer;
  v_card_name text;
  v_public_qty integer;
begin
  if v_user_id is null then
    raise exception 'Tienes que iniciar sesión para proponer un intercambio.';
  end if;

  if public.is_banned(v_user_id) then
    raise exception 'Tu cuenta está inhabilitada temporalmente y no puede proponer intercambios.';
  end if;

  if p_receiver_id is null then
    raise exception 'Elige con quién quieres intercambiar.';
  end if;

  if p_receiver_id = v_user_id then
    raise exception 'No puedes proponerte un intercambio a ti mismo.';
  end if;

  if not exists (select 1 from public.profiles where id = p_receiver_id) then
    raise exception 'Ese jugador no existe.';
  end if;

  if exists (
    select 1 from public.blocked_users
    where (blocker_id = v_user_id and blocked_id = p_receiver_id)
       or (blocker_id = p_receiver_id and blocked_id = v_user_id)
  ) then
    raise exception 'No puedes proponer un intercambio con este jugador.';
  end if;

  if p_message is not null and length(p_message) > 280 then
    raise exception 'El mensaje es demasiado largo (máximo 280 caracteres).';
  end if;

  if p_offer is null or jsonb_typeof(p_offer) <> 'array' or jsonb_array_length(p_offer) = 0 then
    raise exception 'Elige al menos una carta para ofrecer.';
  end if;

  if p_request is not null and jsonb_typeof(p_request) <> 'array' then
    raise exception 'Pedido inválido.';
  end if;

  if (select count(*) from jsonb_array_elements(p_offer) e)
     <> (select count(distinct (e ->> 'card_id')) from jsonb_array_elements(p_offer) e) then
    raise exception 'No repitas la misma carta en la oferta: suma la cantidad en una sola entrada.';
  end if;

  if p_request is not null and jsonb_array_length(p_request) > 0
     and (select count(*) from jsonb_array_elements(p_request) e)
       <> (select count(distinct (e ->> 'card_id')) from jsonb_array_elements(p_request) e) then
    raise exception 'No repitas la misma carta en el pedido: suma la cantidad en una sola entrada.';
  end if;

  -- Cada carta ofrecida: tiene que existir, y no puede superar lo que el
  -- propio jugador marcó como disponible para intercambio (public_quantity)
  -- menos lo ya comprometido en sus otras ofertas pendientes.
  for v_item in select * from jsonb_array_elements(p_offer)
  loop
    v_card_id := (v_item ->> 'card_id')::uuid;
    v_quantity := (v_item ->> 'quantity')::integer;

    if v_card_id is null or v_quantity is null or v_quantity <= 0 then
      raise exception 'Oferta inválida.';
    end if;

    select name into v_card_name from public.cards where id = v_card_id and is_active;
    if v_card_name is null then
      raise exception 'Una de las cartas ofrecidas ya no existe.';
    end if;

    select coalesce(public_quantity, 0) into v_public_qty
    from public.user_cards
    where user_id = v_user_id and card_id = v_card_id;

    select coalesce(sum(ti.quantity), 0) into v_committed
    from public.trade_items ti
    join public.trades t on t.id = ti.trade_id
    where ti.user_id = v_user_id
      and ti.card_id = v_card_id
      and t.status = 'pendiente';

    if coalesce(v_public_qty, 0) - v_committed < v_quantity then
      raise exception 'No puedes ofrecer esa cantidad de "%": solo tienes % copias disponibles para intercambio ahora mismo (contando lo ya comprometido en otras ofertas). Revisa la privacidad de esa carta en tu colección.',
        v_card_name, greatest(0, coalesce(v_public_qty, 0) - v_committed);
    end if;
  end loop;

  -- Cada carta pedida: tiene que existir, y no puede superar el
  -- public_quantity actual del receptor (lo que él marcó como disponible
  -- para intercambio, no toda su cantidad).
  if p_request is not null then
    for v_item in select * from jsonb_array_elements(p_request)
    loop
      v_card_id := (v_item ->> 'card_id')::uuid;
      v_quantity := (v_item ->> 'quantity')::integer;

      if v_card_id is null or v_quantity is null or v_quantity <= 0 then
        raise exception 'Pedido inválido.';
      end if;

      -- Una carta variante (variant_of no nulo) nunca se puede pedir: solo se puede ofrecer. Va
      -- ANTES de mirar si existe o si la otra persona la tiene, para que el error sea el mismo
      -- tenga o no tenga esa carta (así no se averigua qué variantes tiene nadie).
      if exists (select 1 from public.cards where id = v_card_id and variant_of is not null) then
        raise exception 'Esa carta no se puede pedir.';
      end if;

      select name into v_card_name from public.cards where id = v_card_id and is_active;
      if v_card_name is null then
        raise exception 'Una de las cartas pedidas ya no existe.';
      end if;

      select coalesce(public_quantity, 0) into v_public_qty
      from public.user_cards
      where user_id = p_receiver_id and card_id = v_card_id;

      if coalesce(v_public_qty, 0) < v_quantity then
        raise exception '"%" no tiene suficientes copias disponibles para intercambio.', v_card_name;
      end if;
    end loop;
  end if;

  insert into public.trades (sender_id, receiver_id, message, status, expires_at)
  values (v_user_id, p_receiver_id, nullif(trim(p_message), ''), 'pendiente', now() + interval '7 days')
  returning id into v_trade_id;

  insert into public.trade_items (trade_id, user_id, card_id, quantity)
  select v_trade_id, v_user_id, (elem ->> 'card_id')::uuid, (elem ->> 'quantity')::integer
  from jsonb_array_elements(p_offer) elem;

  if p_request is not null and jsonb_array_length(p_request) > 0 then
    insert into public.trade_items (trade_id, user_id, card_id, quantity)
    select v_trade_id, p_receiver_id, (elem ->> 'card_id')::uuid, (elem ->> 'quantity')::integer
    from jsonb_array_elements(p_request) elem;
  end if;

  return v_trade_id;
end;
$$;

revoke all on function public.create_trade(uuid, text, jsonb, jsonb) from public, anon, authenticated;
grant execute on function public.create_trade(uuid, text, jsonb, jsonb) to authenticated, service_role;

-- ----------------------------------------------------------------------------
-- Verificación: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  f constant text := 'public.create_trade(uuid, text, jsonb, jsonb)';
  v_abierta text;
  v_def text;
begin
  -- Permisos: nada para PUBLIC ni anon; authenticated y service_role sí.
  select p.oid::regprocedure::text into v_abierta
  from pg_proc p
  cross join lateral aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
  where p.oid = f::regprocedure and a.grantee = 0 and a.privilege_type = 'EXECUTE';
  if v_abierta is not null
     or has_function_privilege('anon', f, 'execute')
     or not has_function_privilege('authenticated', f, 'execute')
     or not has_function_privilege('service_role', f, 'execute') then
    raise exception 'Los permisos de create_trade no quedaron como la matriz aprobada (sin PUBLIC ni anon; authenticated y service_role sí). Se deshace todo.';
  end if;
  if not (select prosecdef from pg_proc where oid = f::regprocedure) then
    raise exception 'create_trade tiene que seguir siendo SECURITY DEFINER. Se deshace todo.';
  end if;
  select pg_get_functiondef(f::regprocedure) into v_def;
  if position('Esa carta no se puede pedir.' in v_def) = 0 or position('variant_of is not null' in v_def) = 0 then
    raise exception 'create_trade no quedó con la validación de variantes. Se deshace todo.';
  end if;
  -- Siguen las reglas de siempre (bloqueos, mensaje, copias).
  if position('No puedes proponer un intercambio con este jugador.' in v_def) = 0
     or position('no tiene suficientes copias disponibles para intercambio' in v_def) = 0 then
    raise exception 'create_trade perdió alguna de sus reglas de siempre. Se deshace todo.';
  end if;
end
$verificar$;

-- Regla de CLAUDE.md: ninguna columna que apunte a usuarios sin ON DELETE
-- CASCADE ni SET NULL.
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
