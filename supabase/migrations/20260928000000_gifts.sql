-- ============================================================================
-- REGALOS DE CARTAS -- el admin elige cartas fijas (no se sortean) y se las
-- manda a uno o varios jugadores. A cada jugador le llega como un sobre sin
-- abrir que abre con la misma animación del sobre normal.
--
-- TODO ES NUEVO: tres tablas y cinco funciones. No cambia ni renombra nada
-- existente. En particular NO toca redeem_code ni open_pack_for_user: la
-- entrega de cartas fijas vive en grant_cards_to_user, que repite a propósito
-- la lógica de entrega de open_pack_for_user (increase_user_card cuida las
-- cantidades públicas y la protección de mazos; el JSON de cada carta tiene
-- las mismas claves). Si algún día cambia una, hay que cambiar la otra.
--
--   Tablas (RLS activado y SIN políticas; solo service_role las toca):
--     gift_batches      el lote: título interno, mensaje, aspecto del sobre.
--     gift_batch_cards  las cartas fijas del lote y cuántas copias.
--     gifts             un regalo por jugador: pending / opened / cancelled.
--
--   Funciones (todas SECURITY DEFINER con search_path fijo):
--     grant_cards_to_user(p_user_id, p_cards)      solo service_role.
--     create_gift_batch(p_admin_id, ...)           solo service_role.
--     cancel_gift_batch(p_admin_id, p_batch_id)    solo service_role.
--     get_my_gifts()                               solo authenticated.
--     open_gift(p_gift_id)                         solo authenticated.
--
-- Las funciones que reciben un id de usuario como parámetro (grant_cards_to_user,
-- create_gift_batch, cancel_gift_batch) jamás son ejecutables por el navegador;
-- además las dos del admin vuelven a verificar que p_admin_id sea admin.
-- get_my_gifts y open_gift usan auth.uid(): nunca reciben el id del jugador.
--
-- Hora: usa game_now() (reloj de pruebas), no now().
-- "Baneada": usa is_banned(), la misma regla de siempre (profiles.banned_until).
--
-- Rollback: supabase/rollback/regalos_rollback.sql
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase
-- (primero en el proyecto de pruebas).
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- TABLAS
-- ----------------------------------------------------------------------------
create table public.gift_batches (
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(btrim(title)) > 0),
  message text check (message is null or char_length(message) <= 300),
  -- Solo para el aspecto del sobre (imagen y piel); no sortea nada.
  pack_type_id uuid references public.pack_types (id) on delete set null,
  created_by uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default public.game_now(),
  audience text not null check (audience in ('all', 'emails')),
  recipients_count integer not null default 0 check (recipients_count >= 0)
);

comment on table public.gift_batches is
  'Lote de regalo: las cartas fijas (gift_batch_cards) que el admin envía a uno o varios jugadores (gifts).';
comment on column public.gift_batches.title is 'Nombre interno, solo lo ve el admin.';
comment on column public.gift_batches.message is 'Texto para el jugador (máximo 300 caracteres).';
comment on column public.gift_batches.pack_type_id is 'Solo para el aspecto del sobre; no sortea cartas.';

create table public.gift_batch_cards (
  batch_id uuid not null references public.gift_batches (id) on delete cascade,
  card_id uuid not null references public.cards (id),
  quantity integer not null check (quantity between 1 and 20),
  primary key (batch_id, card_id)
);

comment on table public.gift_batch_cards is 'Cartas fijas de un lote de regalo y cuántas copias de cada una.';

create table public.gifts (
  id uuid primary key default gen_random_uuid(),
  batch_id uuid not null references public.gift_batches (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  status text not null default 'pending' check (status in ('pending', 'opened', 'cancelled')),
  created_at timestamptz not null default public.game_now(),
  opened_at timestamptz,
  constraint gifts_batch_user_unique unique (batch_id, user_id),
  constraint gifts_opened_has_date check (status <> 'opened' or opened_at is not null)
);

comment on table public.gifts is 'Un regalo por jugador de un lote. pending = sobre sin abrir.';

create index idx_gifts_user_status on public.gifts (user_id, status);

-- ----------------------------------------------------------------------------
-- RLS: activado y SIN políticas. Los jugadores nunca leen ni escriben estas
-- tablas directamente; todo pasa por las funciones de abajo.
-- ----------------------------------------------------------------------------
alter table public.gift_batches enable row level security;
alter table public.gift_batch_cards enable row level security;
alter table public.gifts enable row level security;

-- ----------------------------------------------------------------------------
-- GRANTs explícitos: primero se revoca todo y después se concede el mínimo,
-- solo service_role. anon y authenticated no reciben ninguno.
-- ----------------------------------------------------------------------------
revoke all on table public.gift_batches from public, anon, authenticated;
revoke all on table public.gift_batch_cards from public, anon, authenticated;
revoke all on table public.gifts from public, anon, authenticated;
grant all on table public.gift_batches to service_role;
grant all on table public.gift_batch_cards to service_role;
grant all on table public.gifts to service_role;

-- ----------------------------------------------------------------------------
-- (a) grant_cards_to_user: entrega cartas fijas. Único lugar que lo hace.
--     p_cards: [{"card_id": uuid, "quantity": 1..20}, ...]
--     Devuelve la lista de cartas entregadas, una entrada por copia, en el
--     mismo formato que open_pack_for_user (is_new, quantity acumulada...).
-- ----------------------------------------------------------------------------
create or replace function public.grant_cards_to_user(p_user_id uuid, p_cards jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_item jsonb;
  v_card_id uuid;
  v_qty integer;
  v_awarded jsonb := '[]'::jsonb;
  v_card_json jsonb;
  v_is_new boolean;
  v_current_qty integer;
  v_new_qty integer;
  i integer;
begin
  if p_user_id is null or not exists (select 1 from public.profiles where id = p_user_id) then
    raise exception 'El jugador no existe.';
  end if;

  if p_cards is null or jsonb_typeof(p_cards) <> 'array' or jsonb_array_length(p_cards) = 0 then
    raise exception 'Faltan las cartas a entregar.';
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
    if not exists (select 1 from public.cards where id = v_card_id) then
      raise exception 'Una de las cartas no existe.';
    end if;

    for i in 1..v_qty loop
      select quantity into v_current_qty
      from public.user_cards
      where user_id = p_user_id and card_id = v_card_id;

      v_is_new := v_current_qty is null;

      select public.increase_user_card(p_user_id, v_card_id, 1) into v_new_qty;

      select jsonb_build_object(
        'card_id', c.id,
        'slug', c.slug,
        'name', c.name,
        'rarity', c.rarity,
        'image_front_url', c.image_front_url,
        'is_new', v_is_new,
        'quantity', v_new_qty,
        'genre_id', c.genre_id,
        'trait_id', c.trait_id,
        'power', c.power,
        'score', c.score,
        'use_card_name_as_display', c.use_card_name_as_display,
        'display_line_1', c.display_line_1,
        'display_line_2', c.display_line_2,
        'display_line_3', c.display_line_3,
        'apply_art_template', c.apply_art_template,
        'name_shadow_intensity', c.name_shadow_intensity,
        'name_font_size', c.name_font_size,
        'name_line_height', c.name_line_height,
        'variant_of', c.variant_of
      ) into v_card_json
      from public.cards c
      where c.id = v_card_id;

      v_awarded := v_awarded || jsonb_build_array(v_card_json);
    end loop;
  end loop;

  return v_awarded;
end;
$$;

revoke execute on function public.grant_cards_to_user(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.grant_cards_to_user(uuid, jsonb) to service_role;

comment on function public.grant_cards_to_user(uuid, jsonb) is
  'Interna: entrega cartas fijas a un jugador (misma lógica que open_pack_for_user). Ningún jugador puede ejecutarla.';

-- ----------------------------------------------------------------------------
-- (b) create_gift_batch: valida, calcula destinatarios y, si no es simulacro,
--     crea el lote, sus cartas y un regalo por destinatario (un solo INSERT ..
--     SELECT, sin bucle).
-- ----------------------------------------------------------------------------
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

-- ----------------------------------------------------------------------------
-- (c) cancel_gift_batch: anula los regalos del lote que sigan pendientes.
--     No toca los ya abiertos. Devuelve cuántos anuló.
-- ----------------------------------------------------------------------------
create or replace function public.cancel_gift_batch(p_admin_id uuid, p_batch_id uuid)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_is_admin boolean;
  v_count integer;
begin
  select is_admin into v_is_admin from public.profiles where id = p_admin_id;
  if not coalesce(v_is_admin, false) then
    raise exception 'No autorizado: se requiere acceso de administrador.';
  end if;

  if not exists (select 1 from public.gift_batches where id = p_batch_id) then
    raise exception 'Ese lote de regalo no existe.';
  end if;

  update public.gifts
  set status = 'cancelled'
  where batch_id = p_batch_id and status = 'pending';

  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

revoke execute on function public.cancel_gift_batch(uuid, uuid) from public, anon, authenticated;
grant execute on function public.cancel_gift_batch(uuid, uuid) to service_role;

-- ----------------------------------------------------------------------------
-- (d) get_my_gifts: los regalos del jugador que llama (auth.uid()).
--     Los pendientes NO revelan qué cartas llevan.
-- ----------------------------------------------------------------------------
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

-- ----------------------------------------------------------------------------
-- (e) open_gift: abre un regalo del jugador que llama (auth.uid()), entrega las
--     cartas del lote y devuelve el resultado con la forma del sobre normal
--     (menos redemption_id) más el mensaje.
-- ----------------------------------------------------------------------------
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

-- ----------------------------------------------------------------------------
-- Verificación: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  v_solo_service text[] := array[
    'public.grant_cards_to_user(uuid, jsonb)',
    'public.create_gift_batch(uuid, text, text, uuid, jsonb, text, text[], boolean)',
    'public.cancel_gift_batch(uuid, uuid)'
  ];
  v_jugador text[] := array['public.get_my_gifts()', 'public.open_gift(uuid)'];
  f text;
  t text;
begin
  foreach f in array v_solo_service loop
    if has_function_privilege('anon', f, 'execute')
       or has_function_privilege('authenticated', f, 'execute')
       or not has_function_privilege('service_role', f, 'execute') then
      raise exception '% no quedó cerrada solo para service_role. Se deshace todo.', f;
    end if;
  end loop;

  foreach f in array v_jugador loop
    if has_function_privilege('anon', f, 'execute')
       or not has_function_privilege('authenticated', f, 'execute')
       or not has_function_privilege('service_role', f, 'execute') then
      raise exception '% no quedó ejecutable solo por authenticated y service_role. Se deshace todo.', f;
    end if;
  end loop;

  foreach t in array array['public.gift_batches', 'public.gift_batch_cards', 'public.gifts'] loop
    if has_table_privilege('anon', t, 'select,insert,update,delete')
       or has_table_privilege('authenticated', t, 'select,insert,update,delete')
       or not has_table_privilege('service_role', t, 'select,insert,update,delete') then
      raise exception 'Los permisos de % no quedaron como deben. Se deshace todo.', t;
    end if;
    if not (select relrowsecurity from pg_class where oid = t::regclass) then
      raise exception '% no tiene RLS activado. Se deshace todo.', t;
    end if;
  end loop;
end
$verificar$;

commit;

notify pgrst, 'reload schema';
