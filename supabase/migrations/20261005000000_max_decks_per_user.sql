-- ============================================================================
-- LÍMITE DE MAZOS POR JUGADOR, editable en /admin/ajustes.
--
-- Nuevo:
--   game_settings.max_decks_per_user  entero, 1 por defecto, siempre >= 1.
--     game_settings ya tiene sus GRANT y su política de lectura pública: la
--     columna nueva queda cubierta por los mismos (no hay GRANT nuevos). Solo
--     el admin la cambia (service_role, desde /admin/ajustes).
-- Cambia (nada más de su lógica):
--   save_deck  al CREAR un mazo (p_deck_id null, también "Duplicar") compara
--              contra max_decks_per_user en vez del 3 fijo, con el mensaje
--              "Llegaste al máximo de mazos.". Antes de contar, bloquea por
--              jugador (advisory lock de la transacción): dos creaciones
--              simultáneas del mismo jugador se hacen una detrás de la otra y
--              la segunda ve el mazo de la primera, así que nadie queda por
--              encima del límite. Editar un mazo existente no se limita:
--              quien ya tenga más mazos que el límite los conserva todos, los
--              puede editar y borrar; no se borra nada, solo no puede crear
--              otro mientras esté en el límite o por encima.
--   Permisos de save_deck: los mismos de hoy (authenticated y service_role;
--   nunca PUBLIC ni anon).
--
-- Rollback: supabase/rollback/limite_mazos_rollback.sql
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase
-- (primero en el proyecto de pruebas).
-- ============================================================================

begin;

alter table public.game_settings
  add column max_decks_per_user integer not null default 1
    constraint game_settings_max_decks_per_user_min check (max_decks_per_user >= 1);

comment on column public.game_settings.max_decks_per_user is
  'Máximo de mazos que un jugador puede crear. Quien ya tenga más los conserva, pero no puede crear otro mientras esté en el límite o por encima.';

comment on table public.decks is
  'Mazos guardados de cada jugador (el máximo para crear está en game_settings.max_decks_per_user).';


-- save_deck: igual que en 20260912000000_tuteo_fixes, salvo el bloqueo por
-- jugador y el límite leído de game_settings al crear.
create or replace function public.save_deck(p_deck_id uuid, p_name text, p_cards jsonb)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_deck_id uuid;
  v_deck_count integer;
  v_max_decks integer;
  v_total_qty integer := 0;
  v_item jsonb;
  v_card_id uuid;
  v_quantity integer;
  v_owned integer;
  v_power integer;
  v_card_name text;
  v_max_for_card integer;
  v_is_complete boolean;
  v_max_in_decks integer;
begin
  if v_user_id is null then
    raise exception 'Tienes que iniciar sesión.';
  end if;

  if public.is_banned(v_user_id) then
    raise exception 'Tu cuenta está inhabilitada temporalmente y no puede guardar mazos.';
  end if;

  if p_name is null or length(trim(p_name)) = 0 then
    raise exception 'Ingresa un nombre para el mazo.';
  end if;

  if p_cards is null or jsonb_typeof(p_cards) <> 'array' then
    raise exception 'Formato de mazo inválido.';
  end if;

  if p_deck_id is not null then
    if not exists (select 1 from public.decks where id = p_deck_id and user_id = v_user_id) then
      raise exception 'Ese mazo no existe.';
    end if;
    v_deck_id := p_deck_id;
  else
    -- Una creación a la vez por jugador: la segunda espera a que termine la
    -- primera y la cuenta ya incluye ese mazo. Se suelta al terminar la
    -- transacción.
    perform pg_advisory_xact_lock(hashtextextended('save_deck:' || v_user_id::text, 0));
    select coalesce((select max_decks_per_user from public.game_settings where id), 1) into v_max_decks;
    select count(*) into v_deck_count from public.decks where user_id = v_user_id;
    if v_deck_count >= v_max_decks then
      raise exception 'Llegaste al máximo de mazos.';
    end if;
  end if;

  if jsonb_array_length(p_cards) > 0
     and (select count(*) from jsonb_array_elements(p_cards) e)
       <> (select count(distinct (e ->> 'card_id')) from jsonb_array_elements(p_cards) e) then
    raise exception 'No repitas la misma carta: suma la cantidad en una sola entrada.';
  end if;

  for v_item in select * from jsonb_array_elements(p_cards)
  loop
    v_card_id := (v_item ->> 'card_id')::uuid;
    v_quantity := (v_item ->> 'quantity')::integer;

    if v_card_id is null or v_quantity is null or v_quantity <= 0 then
      raise exception 'Carta inválida en el mazo.';
    end if;

    select name, power into v_card_name, v_power
    from public.cards where id = v_card_id and is_active;

    if v_card_name is null then
      raise exception 'Una de las cartas del mazo ya no existe.';
    end if;

    select coalesce(quantity, 0) into v_owned
    from public.user_cards
    where user_id = v_user_id and card_id = v_card_id;

    if coalesce(v_owned, 0) < v_quantity then
      raise exception 'No tienes suficientes copias de "%" (tienes %, el mazo pide %).',
        v_card_name, coalesce(v_owned, 0), v_quantity;
    end if;

    v_max_for_card := case
      when v_power = 0 then v_quantity
      when v_power = 10 then 1
      else 3
    end;

    if v_quantity > v_max_for_card then
      raise exception 'No puedes tener más de % copias de "%" en el mazo.', v_max_for_card, v_card_name;
    end if;

    v_total_qty := v_total_qty + v_quantity;
  end loop;

  v_is_complete := (v_total_qty = 40);

  if v_deck_id is null then
    insert into public.decks (user_id, name, is_complete)
    values (v_user_id, trim(p_name), v_is_complete)
    returning id into v_deck_id;
  else
    update public.decks
    set name = trim(p_name), is_complete = v_is_complete, updated_at = now()
    where id = v_deck_id;
  end if;

  delete from public.deck_cards where deck_id = v_deck_id;

  if jsonb_array_length(p_cards) > 0 then
    insert into public.deck_cards (deck_id, card_id, quantity)
    select v_deck_id, (elem ->> 'card_id')::uuid, (elem ->> 'quantity')::integer
    from jsonb_array_elements(p_cards) elem;
  end if;

  -- Protección automática: para cada carta del mazo, se recalcula cuánto
  -- necesita quedar privado mirando el MÁXIMO entre TODOS los mazos del
  -- jugador que usan esa carta (no solo este mazo) -- así una carta
  -- compartida entre dos mazos queda protegida para el que más necesite,
  -- sin que guardar el segundo destrabe de más lo que pedía el primero.
  -- Solo aprieta -- si ya estaba más bajo, no se toca.
  for v_item in select * from jsonb_array_elements(p_cards)
  loop
    v_card_id := (v_item ->> 'card_id')::uuid;

    select coalesce(max(dc.quantity), 0) into v_max_in_decks
    from public.deck_cards dc
    join public.decks d on d.id = dc.deck_id
    where d.user_id = v_user_id and dc.card_id = v_card_id;

    update public.user_cards
    set public_quantity = quantity - v_max_in_decks
    where user_id = v_user_id and card_id = v_card_id
      and public_quantity > quantity - v_max_in_decks;
  end loop;

  return v_deck_id;
end;
$$;

-- Los mismos permisos de hoy (20260924000000_lock_function_permissions).
revoke all on function public.save_deck(uuid, text, jsonb) from public, anon, authenticated;
grant execute on function public.save_deck(uuid, text, jsonb) to authenticated, service_role;

-- ----------------------------------------------------------------------------
-- Verificación: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  f text := 'public.save_deck(uuid, text, jsonb)';
  v_abierta text;
begin
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'game_settings'
      and column_name = 'max_decks_per_user' and is_nullable = 'NO'
      and column_default = '1'
  ) then
    raise exception 'game_settings.max_decks_per_user no quedó como entero obligatorio con 1 por defecto. Se deshace todo.';
  end if;
  if (select max_decks_per_user from public.game_settings where id) is distinct from 1 then
    raise exception 'La fila de game_settings no quedó con max_decks_per_user = 1. Se deshace todo.';
  end if;

  select p.oid::regprocedure::text into v_abierta
  from pg_proc p
  cross join lateral aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
  where p.oid = f::regprocedure and a.grantee = 0 and a.privilege_type = 'EXECUTE';
  if v_abierta is not null
     or has_function_privilege('anon', f, 'execute')
     or not has_function_privilege('authenticated', f, 'execute')
     or not has_function_privilege('service_role', f, 'execute') then
    raise exception 'save_deck no quedó con sus permisos de siempre (authenticated y service_role, nunca PUBLIC ni anon). Se deshace todo.';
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

notify pgrst, 'reload schema';
