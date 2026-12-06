-- ============================================================================
-- ROLLBACK de 20260929000000_gift_packs.sql: quita lo que esa migración creó
-- (tabla gift_batch_packs, su trigger y su función) y deja create_gift_batch,
-- open_gift y get_my_gifts exactamente como estaban en 20260928000000_gifts.sql.
--
-- OJO: borra los sobres que hayan quedado asignados a regalos (gift_batch_packs).
-- Un regalo que solo llevaba sobres quedaría sin nada que entregar: antes de
-- correr esto, anula los regalos pendientes que lleven sobres (desde
-- /admin/regalos). Las cartas ya entregadas al abrir un regalo se quedan.
--
-- Es seguro correrlo más de una vez. No se ejecuta automáticamente.
-- ============================================================================

begin;

drop trigger if exists gift_batches_require_items on public.gift_batches;
drop function if exists public.gift_batch_requires_items();

drop function if exists public.create_gift_batch(uuid, text, text, uuid, jsonb, text, text[], boolean, jsonb);
drop function if exists public.create_gift_batch(uuid, text, text, uuid, jsonb, text, text[], boolean);

drop table if exists public.gift_batch_packs;

-- Versiones de 20260928000000_gifts.sql
create or replace function public.create_gift_batch(
  p_admin_id uuid,
  p_title text,
  p_message text,
  p_pack_type_id uuid,
  p_cards jsonb,
  p_audience text,
  p_emails text[],
  p_dry_run boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_is_admin boolean;
  v_title text := btrim(coalesce(p_title, ''));
  v_message text := nullif(btrim(coalesce(p_message, '')), '');
  v_item jsonb;
  v_card_id uuid;
  v_qty integer;
  v_ids uuid[] := '{}';
  v_norm jsonb := '[]'::jsonb;
  v_emails text[] := '{}';
  v_not_found text[] := '{}';
  v_recipients uuid[] := '{}';
  v_count integer;
  v_batch_id uuid;
  v_summary jsonb;
  v_total_copies integer;
begin
  select is_admin into v_is_admin from public.profiles where id = p_admin_id;
  if not coalesce(v_is_admin, false) then
    raise exception 'No autorizado: se requiere acceso de administrador.';
  end if;

  if v_title = '' then
    raise exception 'El título es obligatorio.';
  end if;
  if v_message is not null and char_length(v_message) > 300 then
    raise exception 'El mensaje no puede superar los 300 caracteres.';
  end if;
  if p_audience is null or p_audience not in ('all', 'emails') then
    raise exception 'Los destinatarios tienen que ser "all" o "emails".';
  end if;
  if p_pack_type_id is not null
     and not exists (select 1 from public.pack_types where id = p_pack_type_id) then
    raise exception 'El tipo de sobre elegido no existe.';
  end if;

  -- Cartas: entre 1 y 20 distintas, que existan, con cantidad de 1 a 20.
  if p_cards is null or jsonb_typeof(p_cards) <> 'array' or jsonb_array_length(p_cards) = 0 then
    raise exception 'Elige al menos una carta.';
  end if;
  if jsonb_array_length(p_cards) > 20 then
    raise exception 'Un regalo puede llevar como máximo 20 cartas distintas.';
  end if;

  for v_item in select value from jsonb_array_elements(p_cards) loop
    begin
      v_card_id := (v_item ->> 'card_id')::uuid;
      v_qty := (v_item ->> 'quantity')::integer;
    exception when others then
      raise exception 'El formato de las cartas no es válido.';
    end;

    if v_card_id is null or v_qty is null or v_qty < 1 or v_qty > 20 then
      raise exception 'Cada carta necesita una cantidad entre 1 y 20.';
    end if;
    if v_card_id = any (v_ids) then
      raise exception 'Hay una carta repetida en el regalo: súmale la cantidad en una sola fila.';
    end if;
    if not exists (select 1 from public.cards where id = v_card_id) then
      raise exception 'Una de las cartas no existe.';
    end if;

    v_ids := array_append(v_ids, v_card_id);
    v_norm := v_norm || jsonb_build_array(jsonb_build_object('card_id', v_card_id, 'quantity', v_qty));
  end loop;

  -- Destinatarios.
  if p_audience = 'emails' then
    select coalesce(array_agg(distinct e), '{}')
      into v_emails
    from (select lower(btrim(x)) as e from unnest(coalesce(p_emails, '{}'::text[])) as x) s
    where e <> '';

    if cardinality(v_emails) = 0 then
      raise exception 'Escribe al menos un correo.';
    end if;
    if cardinality(v_emails) > 2000 then
      raise exception 'Máximo 2000 correos por regalo.';
    end if;

    select coalesce(array_agg(u.id), '{}')
      into v_recipients
    from auth.users u
    join public.profiles p on p.id = u.id
    where lower(u.email) = any (v_emails);

    select coalesce(array_agg(e order by e), '{}')
      into v_not_found
    from unnest(v_emails) as e
    where not exists (
      select 1
      from auth.users u
      join public.profiles p on p.id = u.id
      where lower(u.email) = e
    );
  else
    -- Todas las cuentas existentes, menos las baneadas (misma regla de siempre).
    select coalesce(array_agg(p.id), '{}')
      into v_recipients
    from public.profiles p
    where not public.is_banned(p.id);
  end if;

  v_count := cardinality(v_recipients);

  select coalesce(jsonb_agg(jsonb_build_object(
           'card_id', c.id,
           'name', c.name,
           'rarity', c.rarity,
           'quantity', (e ->> 'quantity')::integer
         ) order by c.name), '[]'::jsonb),
         coalesce(sum((e ->> 'quantity')::integer), 0)
    into v_summary, v_total_copies
  from jsonb_array_elements(v_norm) e
  join public.cards c on c.id = (e ->> 'card_id')::uuid;

  if p_dry_run then
    return jsonb_build_object(
      'dry_run', true,
      'recipients_count', v_count,
      'not_found', to_jsonb(v_not_found),
      'cards', v_summary,
      'total_copies', v_total_copies
    );
  end if;

  if v_count = 0 then
    raise exception 'No hay destinatarios para este regalo.';
  end if;

  insert into public.gift_batches (title, message, pack_type_id, created_by, audience, recipients_count)
  values (v_title, v_message, p_pack_type_id, p_admin_id, p_audience, v_count)
  returning id into v_batch_id;

  insert into public.gift_batch_cards (batch_id, card_id, quantity)
  select v_batch_id, (e ->> 'card_id')::uuid, (e ->> 'quantity')::integer
  from jsonb_array_elements(v_norm) e;

  insert into public.gifts (batch_id, user_id)
  select v_batch_id, r
  from unnest(v_recipients) as r;

  return jsonb_build_object(
    'batch_id', v_batch_id,
    'recipients_count', v_count,
    'not_found', to_jsonb(v_not_found)
  );
end;
$$;

revoke execute on function public.create_gift_batch(uuid, text, text, uuid, jsonb, text, text[], boolean)
  from public, anon, authenticated;
grant execute on function public.create_gift_batch(uuid, text, text, uuid, jsonb, text, text[], boolean)
  to service_role;

create or replace function public.open_gift(p_gift_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_gift public.gifts%rowtype;
  v_batch public.gift_batches%rowtype;
  v_pack public.pack_types%rowtype;
  v_cards jsonb;
  v_awarded jsonb;
  v_base_pack_image text;
  v_trade_default text;
begin
  if v_user_id is null then
    raise exception 'Tienes que iniciar sesión para abrir un regalo.';
  end if;

  if public.is_banned(v_user_id) then
    raise exception 'Tu cuenta está inhabilitada temporalmente y no puede abrir regalos.';
  end if;

  select * into v_gift from public.gifts where id = p_gift_id for update;
  if not found then
    raise exception 'Este regalo no existe.';
  end if;
  if v_gift.user_id <> v_user_id then
    raise exception 'Este regalo no es tuyo.';
  end if;
  if v_gift.status = 'opened' then
    raise exception 'Este regalo ya se abrió.';
  end if;
  if v_gift.status = 'cancelled' then
    raise exception 'Este regalo fue anulado.';
  end if;

  select * into v_batch from public.gift_batches where id = v_gift.batch_id;

  -- Las cartas se revelan de menos a más rara: lo mejor queda para el final.
  select jsonb_agg(jsonb_build_object('card_id', gbc.card_id, 'quantity', gbc.quantity)
                   order by c.rarity, c.sort_order, c.name)
    into v_cards
  from public.gift_batch_cards gbc
  join public.cards c on c.id = gbc.card_id
  where gbc.batch_id = v_batch.id;

  if v_cards is null then
    raise exception 'Este regalo no tiene cartas. Contacta a un admin.';
  end if;

  v_awarded := public.grant_cards_to_user(v_user_id, v_cards);

  update public.gifts
  set status = 'opened', opened_at = public.game_now()
  where id = v_gift.id;

  select pack_image_url into v_base_pack_image from public.game_settings where id = true;
  select trade_default into v_trade_default from public.profiles where id = v_user_id;

  if v_batch.pack_type_id is not null then
    select * into v_pack from public.pack_types where id = v_batch.pack_type_id;
  end if;

  return jsonb_build_object(
    'gift_id', v_gift.id,
    'message', v_batch.message,
    'pack_type_name', coalesce(v_pack.name, 'Regalo'),
    'pack_image_url', case when v_pack.id is not null then coalesce(v_pack.image_url, v_base_pack_image) end,
    'skin', coalesce(v_pack.skin, 'normal'),
    'trade_default', v_trade_default,
    'cards', v_awarded
  );
end;
$$;

revoke execute on function public.open_gift(uuid) from public, anon;
grant execute on function public.open_gift(uuid) to authenticated, service_role;

create or replace function public.get_my_gifts()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_base_pack_image text;
begin
  if v_user_id is null then
    raise exception 'Tienes que iniciar sesión para ver tus regalos.';
  end if;

  select pack_image_url into v_base_pack_image from public.game_settings where id = true;

  return jsonb_build_object(
    'pending_count',
      (select count(*) from public.gifts where user_id = v_user_id and status = 'pending'),
    'pending',
      coalesce((
        select jsonb_agg(jsonb_build_object(
                 'id', g.id,
                 'message', b.message,
                 'created_at', g.created_at,
                 'pack_type_name', coalesce(pt.name, 'Regalo'),
                 'pack_image_url', case when pt.id is not null then coalesce(pt.image_url, v_base_pack_image) end,
                 'skin', coalesce(pt.skin, 'normal')
               ) order by g.created_at desc, g.id)
        from public.gifts g
        join public.gift_batches b on b.id = g.batch_id
        left join public.pack_types pt on pt.id = b.pack_type_id
        where g.user_id = v_user_id and g.status = 'pending'
      ), '[]'::jsonb),
    'opened',
      coalesce((
        select jsonb_agg(jsonb_build_object(
                 'id', o.id,
                 'message', o.message,
                 'opened_at', o.opened_at,
                 'cards', o.cards
               ) order by o.opened_at desc, o.id)
        from (
          select g.id, b.message, g.opened_at,
                 coalesce((
                   select jsonb_agg(jsonb_build_object(
                            'card_id', c.id,
                            'slug', c.slug,
                            'name', c.name,
                            'rarity', c.rarity,
                            'image_front_url', c.image_front_url,
                            'quantity', gbc.quantity
                          ) order by c.rarity desc, c.name)
                   from public.gift_batch_cards gbc
                   join public.cards c on c.id = gbc.card_id
                   where gbc.batch_id = g.batch_id
                 ), '[]'::jsonb) as cards
          from public.gifts g
          join public.gift_batches b on b.id = g.batch_id
          where g.user_id = v_user_id and g.status = 'opened'
          order by g.opened_at desc, g.id
          limit 20
        ) o
      ), '[]'::jsonb)
  );
end;
$$;

revoke execute on function public.get_my_gifts() from public, anon;
grant execute on function public.get_my_gifts() to authenticated, service_role;

commit;

notify pgrst, 'reload schema';
