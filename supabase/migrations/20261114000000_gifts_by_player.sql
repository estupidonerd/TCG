-- ============================================================================
-- REGALOS «POR JUGADOR» (1.11.C).
--
-- create_gift_batch suma p_user_ids (jugadores elegidos, vacío por defecto) y se
-- puede combinar con los correos: cada cuenta recibe un solo regalo. «Todos los
-- jugadores» no se combina. Tope de 2000 destinatarios en total. Lo demás es
-- igual que en 20261004000000. No cambia tablas ni grant_cards_to_user ni la
-- apertura de regalos.
--
-- La función se borra y se vuelve a crear (si no, quedarían dos versiones). La
-- aplicación publicada la llama por nombre sin p_user_ids, así que sigue
-- funcionando entre la migración y el despliegue.
--
-- Rollback: supabase/rollback/regalos_por_jugador_rollback.sql
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase
-- (primero en el proyecto de pruebas), con «Run».
-- ============================================================================

begin;

drop function public.create_gift_batch(uuid, text, text, uuid, jsonb, text, text[], boolean, jsonb);

create or replace function public.create_gift_batch(
  p_admin_id uuid,
  p_title text,
  p_message text,
  p_pack_type_id uuid,
  p_cards jsonb,
  p_audience text,
  p_emails text[],
  p_dry_run boolean default false,
  p_packs jsonb default '[]'::jsonb,
  p_user_ids uuid[] default '{}'::uuid[]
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
  v_user_ids uuid[] := '{}';
  v_missing integer := 0;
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
  if p_pack_type_id is not null
     and exists (select 1 from public.pack_types where id = p_pack_type_id and archived_at is not null) then
    raise exception 'El tipo de sobre elegido para el aspecto está archivado. Desarchívalo o elige otro.';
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
    if exists (select 1 from public.pack_types where id = v_pack_id and archived_at is not null) then
      raise exception 'El tipo de sobre «%» está archivado. Desarchívalo o elige otro.',
        (select name from public.pack_types where id = v_pack_id);
    end if;

    v_pack_ids := array_append(v_pack_ids, v_pack_id);
    v_norm_packs := v_norm_packs || jsonb_build_array(jsonb_build_object('pack_type_id', v_pack_id, 'quantity', v_qty));
  end loop;

  -- Destinatarios: una lista (correos, jugadores elegidos o ambos, sin repetir) o todos.
  select coalesce(array_agg(distinct x), '{}')
    into v_user_ids
  from unnest(coalesce(p_user_ids, '{}'::uuid[])) as x
  where x is not null;

  select coalesce(array_agg(distinct e), '{}')
    into v_emails
  from (select lower(btrim(x)) as e from unnest(coalesce(p_emails, '{}'::text[])) as x) s
  where e <> '';

  if p_audience = 'emails' then
    if cardinality(v_emails) = 0 and cardinality(v_user_ids) = 0 then
      raise exception 'Elige al menos un jugador o escribe un correo.';
    end if;
    if cardinality(v_emails) > 2000 then
      raise exception 'Máximo 2000 correos por regalo.';
    end if;

    -- Quien esté elegido como jugador y además venga por correo queda una sola vez.
    select coalesce(array_agg(p.id), '{}')
      into v_recipients
    from public.profiles p
    where p.id = any (v_user_ids)
       or exists (select 1 from auth.users u where u.id = p.id and lower(u.email) = any (v_emails));

    select coalesce(array_agg(e order by e), '{}')
      into v_not_found
    from unnest(v_emails) as e
    where not exists (
      select 1
      from auth.users u
      join public.profiles p on p.id = u.id
      where lower(u.email) = e
    );

    -- Jugadores elegidos cuya cuenta ya no existe.
    select count(*) into v_missing
    from unnest(v_user_ids) as x
    where not exists (select 1 from public.profiles p where p.id = x);

    if cardinality(v_recipients) > 2000 then
      raise exception 'Máximo 2000 destinatarios por regalo, entre jugadores y correos (este tiene %).', cardinality(v_recipients);
    end if;
  else
    if cardinality(v_emails) > 0 or cardinality(v_user_ids) > 0 then
      raise exception '«Todos los jugadores» no se combina con jugadores ni correos.';
    end if;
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
      'missing_players', v_missing,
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
    'not_found', to_jsonb(v_not_found),
    'missing_players', v_missing
  );
end;
$$;

revoke execute on function public.create_gift_batch(uuid, text, text, uuid, jsonb, text, text[], boolean, jsonb, uuid[])
  from public, anon, authenticated;
grant execute on function public.create_gift_batch(uuid, text, text, uuid, jsonb, text, text[], boolean, jsonb, uuid[])
  to service_role;

do $verificar$
begin
  if to_regprocedure('public.create_gift_batch(uuid, text, text, uuid, jsonb, text, text[], boolean, jsonb)') is not null then
    raise exception 'Quedaron dos versiones de create_gift_batch. Se deshace todo.';
  end if;
  if has_function_privilege('anon', 'public.create_gift_batch(uuid, text, text, uuid, jsonb, text, text[], boolean, jsonb, uuid[])', 'execute')
     or has_function_privilege('authenticated', 'public.create_gift_batch(uuid, text, text, uuid, jsonb, text, text[], boolean, jsonb, uuid[])', 'execute')
     or not has_function_privilege('service_role', 'public.create_gift_batch(uuid, text, text, uuid, jsonb, text, text[], boolean, jsonb, uuid[])', 'execute') then
    raise exception 'create_gift_batch no quedó cerrada solo para service_role. Se deshace todo.';
  end if;
  if exists (
    select 1 from pg_proc p
    cross join lateral aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
    where p.oid = 'public.create_gift_batch(uuid, text, text, uuid, jsonb, text, text[], boolean, jsonb, uuid[])'::regprocedure and a.grantee = 0 and a.privilege_type = 'EXECUTE'
  ) then
    raise exception 'create_gift_batch quedó abierta a PUBLIC. Se deshace todo.';
  end if;
  if not exists (
    select 1 from pg_proc p
    where p.oid = 'public.create_gift_batch(uuid, text, text, uuid, jsonb, text, text[], boolean, jsonb, uuid[])'::regprocedure and p.prosecdef and 'search_path=public' = any (p.proconfig)
  ) then
    raise exception 'create_gift_batch perdió security definer o su search_path. Se deshace todo.';
  end if;
end
$verificar$;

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
