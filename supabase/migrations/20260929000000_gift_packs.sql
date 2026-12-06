-- ============================================================================
-- REGALOS CON SOBRES QUE SE SORTEAN (ampliación de 20260928000000_gifts.sql).
-- Un regalo puede llevar cartas fijas, sobres que se sortean al ABRIR, o las dos
-- cosas. El sorteo ocurre al abrir (no al enviar) y lo hace open_pack_for_user,
-- la misma función que usa el canje de códigos: las probabilidades salen del
-- tipo de sobre elegido.
--
-- DEPENDE de open_pack_for_user (20260926000000). NO la modifica, ni a
-- redeem_code. No cambia ninguna tabla ni columna existente: todo se suma.
--
--   Tabla nueva:   gift_batch_packs (batch_id, pack_type_id, quantity 1..5).
--                  RLS activado y SIN políticas; GRANT solo a service_role.
--   Regla:         un regalo debe llevar al menos una carta o un sobre. Se
--                  garantiza en la base con un trigger de restricción diferido
--                  (se comprueba al cerrar la transacción que crea el lote) y
--                  también en create_gift_batch, con un mensaje claro.
--   create_gift_batch  gana p_packs jsonb (por defecto '[]'). Cambia su firma,
--                  así que se borra la versión de 8 parámetros y se crea la de 9;
--                  las llamadas anteriores (sin p_packs) siguen funcionando.
--   open_gift      entrega las cartas fijas con grant_cards_to_user y llama a
--                  open_pack_for_user una vez por cada sobre (tantas como diga
--                  quantity), todo en la misma transacción que marca el regalo
--                  como 'opened'. Devuelve 'reveals': una revelación por sobre
--                  sorteado y una para las cartas fijas (si hay). Además
--                  conserva en el nivel superior los campos de siempre (los de
--                  la primera revelación), para que el sitio ya desplegado no
--                  se rompa entre correr esta migración y desplegar el código.
--   get_my_gifts   los regalos abiertos suman 'packs' (qué sobres llevaba), para
--                  que un regalo solo de sobres no se vea vacío en el historial.
--
-- pack_types no tiene ninguna marca de "archivado" (ni de activo), así que no se
-- puede validar eso: solo que el tipo de sobre exista.
--
-- Rollback: supabase/rollback/regalos_sobres_rollback.sql
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase
-- (primero en el proyecto de pruebas).
-- ============================================================================

begin;

-- Falla pronto y claro si falta la dependencia.
do $dep$
begin
  if to_regprocedure('public.open_pack_for_user(uuid, uuid)') is null then
    raise exception 'Falta open_pack_for_user (actualización 1.2, migración 20260926000000). Se deshace todo.';
  end if;
  if to_regclass('public.gift_batches') is null then
    raise exception 'Faltan las tablas de regalos (migración 20260928000000). Se deshace todo.';
  end if;
end
$dep$;

-- ----------------------------------------------------------------------------
-- TABLA
-- ----------------------------------------------------------------------------
create table public.gift_batch_packs (
  batch_id uuid not null references public.gift_batches (id) on delete cascade,
  pack_type_id uuid not null references public.pack_types (id),
  quantity integer not null check (quantity between 1 and 5),
  primary key (batch_id, pack_type_id)
);

comment on table public.gift_batch_packs is
  'Sobres que se sortean al abrir un regalo: tipo de sobre y cuántos. Las probabilidades salen del tipo de sobre.';

alter table public.gift_batch_packs enable row level security;

revoke all on table public.gift_batch_packs from public, anon, authenticated;
grant all on table public.gift_batch_packs to service_role;

-- ----------------------------------------------------------------------------
-- Un regalo debe llevar al menos una carta o un sobre. Trigger de restricción
-- DIFERIDO: se evalúa al cerrar la transacción, cuando el lote ya tiene sus
-- cartas y sus sobres. Solo mira lotes nuevos (los que ya existen no cambian).
-- ----------------------------------------------------------------------------
create or replace function public.gift_batch_requires_items()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if not exists (select 1 from public.gift_batch_cards where batch_id = new.id)
     and not exists (select 1 from public.gift_batch_packs where batch_id = new.id) then
    raise exception 'Un regalo debe llevar al menos una carta o un sobre.';
  end if;
  return null;
end;
$$;

revoke execute on function public.gift_batch_requires_items() from public, anon, authenticated;
grant execute on function public.gift_batch_requires_items() to service_role;

create constraint trigger gift_batches_require_items
  after insert on public.gift_batches
  deferrable initially deferred
  for each row execute function public.gift_batch_requires_items();

-- ----------------------------------------------------------------------------
-- create_gift_batch con p_packs. Se borra la firma anterior (8 parámetros).
-- ----------------------------------------------------------------------------
drop function public.create_gift_batch(uuid, text, text, uuid, jsonb, text, text[], boolean);

create or replace function public.create_gift_batch(
  p_admin_id uuid,
  p_title text,
  p_message text,
  p_pack_type_id uuid,
  p_cards jsonb,
  p_audience text,
  p_emails text[],
  p_dry_run boolean default false,
  p_packs jsonb default '[]'::jsonb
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
  v_pack_id uuid;
  v_qty integer;
  v_ids uuid[] := '{}';
  v_pack_ids uuid[] := '{}';
  v_norm jsonb := '[]'::jsonb;
  v_norm_packs jsonb := '[]'::jsonb;
  v_emails text[] := '{}';
  v_not_found text[] := '{}';
  v_recipients uuid[] := '{}';
  v_count integer;
  v_batch_id uuid;
  v_summary jsonb;
  v_packs_summary jsonb;
  v_total_copies integer;
  v_total_packs integer;
  v_cards jsonb := coalesce(p_cards, '[]'::jsonb);
  v_packs jsonb := coalesce(p_packs, '[]'::jsonb);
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

  if jsonb_typeof(v_cards) <> 'array' or jsonb_typeof(v_packs) <> 'array' then
    raise exception 'El formato de las cartas o de los sobres no es válido.';
  end if;

  -- Al menos una carta o un sobre.
  if jsonb_array_length(v_cards) = 0 and jsonb_array_length(v_packs) = 0 then
    raise exception 'Elige al menos una carta o un sobre.';
  end if;

  -- Cartas fijas: hasta 20 distintas, que existan, con cantidad de 1 a 20.
  if jsonb_array_length(v_cards) > 20 then
    raise exception 'Un regalo puede llevar como máximo 20 cartas distintas.';
  end if;

  for v_item in select value from jsonb_array_elements(v_cards) loop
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

  -- Sobres que se sortean: tipos que existan, cantidad de 1 a 5.
  for v_item in select value from jsonb_array_elements(v_packs) loop
    begin
      v_pack_id := (v_item ->> 'pack_type_id')::uuid;
      v_qty := (v_item ->> 'quantity')::integer;
    exception when others then
      raise exception 'El formato de los sobres no es válido.';
    end;

    if v_pack_id is null or v_qty is null or v_qty < 1 or v_qty > 5 then
      raise exception 'Cada sobre necesita una cantidad entre 1 y 5.';
    end if;
    if v_pack_id = any (v_pack_ids) then
      raise exception 'Hay un tipo de sobre repetido en el regalo: súmale la cantidad en una sola fila.';
    end if;
    if not exists (select 1 from public.pack_types where id = v_pack_id) then
      raise exception 'Uno de los tipos de sobre no existe.';
    end if;

    v_pack_ids := array_append(v_pack_ids, v_pack_id);
    v_norm_packs := v_norm_packs || jsonb_build_array(jsonb_build_object('pack_type_id', v_pack_id, 'quantity', v_qty));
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

  select coalesce(jsonb_agg(jsonb_build_object(
           'pack_type_id', pt.id,
           'name', pt.name,
           'cards_count', pt.cards_count,
           'quantity', (e ->> 'quantity')::integer
         ) order by pt.name), '[]'::jsonb),
         coalesce(sum((e ->> 'quantity')::integer), 0)
    into v_packs_summary, v_total_packs
  from jsonb_array_elements(v_norm_packs) e
  join public.pack_types pt on pt.id = (e ->> 'pack_type_id')::uuid;

  if p_dry_run then
    return jsonb_build_object(
      'dry_run', true,
      'recipients_count', v_count,
      'not_found', to_jsonb(v_not_found),
      'cards', v_summary,
      'total_copies', v_total_copies,
      'packs', v_packs_summary,
      'total_packs', v_total_packs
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

  insert into public.gift_batch_packs (batch_id, pack_type_id, quantity)
  select v_batch_id, (e ->> 'pack_type_id')::uuid, (e ->> 'quantity')::integer
  from jsonb_array_elements(v_norm_packs) e;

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

revoke execute on function public.create_gift_batch(uuid, text, text, uuid, jsonb, text, text[], boolean, jsonb)
  from public, anon, authenticated;
grant execute on function public.create_gift_batch(uuid, text, text, uuid, jsonb, text, text[], boolean, jsonb)
  to service_role;

-- ----------------------------------------------------------------------------
-- open_gift: cartas fijas + sobres que se sortean, en una sola transacción.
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
  v_reveals jsonb := '[]'::jsonb;
  v_rp record;
  v_result jsonb;
  i integer;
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

  -- Sobres que se sortean: una revelación por cada uno (quantity veces), en
  -- orden de nombre. El sorteo lo hace open_pack_for_user, igual que el canje.
  for v_rp in
    select gbp.pack_type_id, gbp.quantity
    from public.gift_batch_packs gbp
    join public.pack_types pt on pt.id = gbp.pack_type_id
    where gbp.batch_id = v_batch.id
    order by pt.name, pt.id
  loop
    for i in 1..v_rp.quantity loop
      v_result := public.open_pack_for_user(v_user_id, v_rp.pack_type_id);
      v_reveals := v_reveals || jsonb_build_array(
        v_result || jsonb_build_object('kind', 'pack', 'pack_type_id', v_rp.pack_type_id)
      );
    end loop;
  end loop;

  -- Cartas fijas (si hay): se revelan de menos a más rara, y van al final.
  select jsonb_agg(jsonb_build_object('card_id', gbc.card_id, 'quantity', gbc.quantity)
                   order by c.rarity, c.sort_order, c.name)
    into v_cards
  from public.gift_batch_cards gbc
  join public.cards c on c.id = gbc.card_id
  where gbc.batch_id = v_batch.id;

  if v_cards is not null then
    v_awarded := public.grant_cards_to_user(v_user_id, v_cards);

    select pack_image_url into v_base_pack_image from public.game_settings where id = true;
    select trade_default into v_trade_default from public.profiles where id = v_user_id;
    if v_batch.pack_type_id is not null then
      select * into v_pack from public.pack_types where id = v_batch.pack_type_id;
    end if;

    v_reveals := v_reveals || jsonb_build_array(jsonb_build_object(
      'kind', 'fixed',
      'pack_type_name', coalesce(v_pack.name, 'Regalo'),
      'pack_image_url', case when v_pack.id is not null then coalesce(v_pack.image_url, v_base_pack_image) end,
      'skin', coalesce(v_pack.skin, 'normal'),
      'trade_default', v_trade_default,
      'cards', v_awarded
    ));
  end if;

  if jsonb_array_length(v_reveals) = 0 then
    raise exception 'Este regalo no tiene cartas ni sobres. Contacta a un admin.';
  end if;

  update public.gifts
  set status = 'opened', opened_at = public.game_now()
  where id = v_gift.id;

  -- Los campos de siempre (los de la primera revelación) siguen en el nivel
  -- superior por compatibilidad; lo nuevo es 'reveals'.
  return jsonb_build_object(
    'gift_id', v_gift.id,
    'message', v_batch.message,
    'pack_type_name', v_reveals -> 0 ->> 'pack_type_name',
    'pack_image_url', v_reveals -> 0 -> 'pack_image_url',
    'skin', v_reveals -> 0 ->> 'skin',
    'trade_default', v_reveals -> 0 ->> 'trade_default',
    'cards', v_reveals -> 0 -> 'cards',
    'reveals', v_reveals
  );
end;
$$;

-- Solo authenticated: open_gift usa auth.uid() y ningún proceso del servidor la
-- necesita. El REVOKE de service_role quita el permiso que le dio la versión
-- anterior (create or replace no toca los permisos que ya había).
revoke execute on function public.open_gift(uuid) from public, anon, service_role;
grant execute on function public.open_gift(uuid) to authenticated;

-- ----------------------------------------------------------------------------
-- get_my_gifts: los abiertos suman 'packs' (qué sobres llevaba el regalo).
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
                 'cards', o.cards,
                 'packs', o.packs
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
                 ), '[]'::jsonb) as cards,
                 coalesce((
                   select jsonb_agg(jsonb_build_object(
                            'pack_type_id', pk.id,
                            'name', pk.name,
                            'quantity', gbp.quantity
                          ) order by pk.name)
                   from public.gift_batch_packs gbp
                   join public.pack_types pk on pk.id = gbp.pack_type_id
                   where gbp.batch_id = g.batch_id
                 ), '[]'::jsonb) as packs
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
-- Verificación: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  v_solo_service text[] := array[
    'public.create_gift_batch(uuid, text, text, uuid, jsonb, text, text[], boolean, jsonb)',
    'public.gift_batch_requires_items()'
  ];
  v_jugador text[] := array['public.get_my_gifts()'];
  f text;
  v_abierta text;
begin
  -- Ninguna función de regalos puede tener un permiso abierto a PUBLIC
  -- (aclexplode devuelve grantee = 0 para PUBLIC).
  select p.oid::regprocedure::text into v_abierta
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
  cross join lateral aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
  where n.nspname = 'public'
    and p.proname in ('grant_cards_to_user', 'create_gift_batch', 'cancel_gift_batch',
                      'get_my_gifts', 'open_gift', 'gift_batch_requires_items')
    and a.grantee = 0 and a.privilege_type = 'EXECUTE'
  limit 1;
  if v_abierta is not null then
    raise exception '% tiene EXECUTE abierto a PUBLIC. Se deshace todo.', v_abierta;
  end if;

  -- open_gift: solo authenticated (ni anon, ni PUBLIC, ni service_role).
  if has_function_privilege('anon', 'public.open_gift(uuid)', 'execute')
     or has_function_privilege('service_role', 'public.open_gift(uuid)', 'execute')
     or not has_function_privilege('authenticated', 'public.open_gift(uuid)', 'execute') then
    raise exception 'open_gift no quedó ejecutable solo por authenticated. Se deshace todo.';
  end if;

  -- La firma vieja de create_gift_batch ya no puede existir.
  if to_regprocedure('public.create_gift_batch(uuid, text, text, uuid, jsonb, text, text[], boolean)') is not null then
    raise exception 'Quedó la versión vieja de create_gift_batch. Se deshace todo.';
  end if;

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

  if has_table_privilege('anon', 'public.gift_batch_packs', 'select,insert,update,delete')
     or has_table_privilege('authenticated', 'public.gift_batch_packs', 'select,insert,update,delete')
     or not has_table_privilege('service_role', 'public.gift_batch_packs', 'select,insert,update,delete') then
    raise exception 'Los permisos de gift_batch_packs no quedaron como deben. Se deshace todo.';
  end if;
  if not (select relrowsecurity from pg_class where oid = 'public.gift_batch_packs'::regclass) then
    raise exception 'gift_batch_packs no tiene RLS activado. Se deshace todo.';
  end if;
end
$verificar$;

commit;

notify pgrst, 'reload schema';
