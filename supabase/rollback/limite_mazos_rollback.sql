-- ============================================================================
-- ROLLBACK de 20261005000000_max_decks_per_user.sql: deja save_deck como
-- estaba (límite fijo de 3 mazos, sin bloqueo por jugador, mismos permisos) y
-- quita game_settings.max_decks_per_user. No toca ningún mazo.
--
-- OJO: la app desplegada con esta pieza lee max_decks_per_user. Si corres
-- este rollback, despliega antes (o a la vez) la versión anterior de la app.
-- Es seguro correrlo más de una vez. No se ejecuta automáticamente.
-- ============================================================================

begin;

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
    select count(*) into v_deck_count from public.decks where user_id = v_user_id;
    if v_deck_count >= 3 then
      raise exception 'Ya tienes 3 mazos. Borra alguno antes de crear uno nuevo.';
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

revoke all on function public.save_deck(uuid, text, jsonb) from public, anon, authenticated;
grant execute on function public.save_deck(uuid, text, jsonb) to authenticated, service_role;

alter table public.game_settings drop column if exists max_decks_per_user;

comment on table public.decks is 'Mazos guardados de cada jugador (hasta 3).';

commit;

notify pgrst, 'reload schema';
