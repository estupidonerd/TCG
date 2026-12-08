-- ============================================================================
-- ROLLBACK de 20261004000000_pack_types_delete_archive.sql: quita las dos
-- funciones nuevas, deja create_gift_batch y admin_update_codes como estaban
-- (20260929000000 y 20261003000000) y quita pack_types.archived_at.
--
-- OJO: al quitar archived_at, los tipos de sobre archivados vuelven a verse en
-- la lista y en los selectores (no se borra ningún sobre, código ni canje). Los
-- tipos de sobre ya eliminados no vuelven.
--
-- Es seguro correrlo más de una vez. No se ejecuta automáticamente.
-- ============================================================================

begin;

drop function if exists public.admin_delete_pack_type(uuid);
drop function if exists public.admin_pack_type_usage(uuid);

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

create or replace function public.admin_update_codes(
  p_code_ids uuid[],
  p_changes jsonb,
  p_allow_merge boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ids uuid[];
  v_count integer;
  v_key text;
  v_allowed text[] := array['max_uses', 'one_per_user', 'expires_at', 'is_active', 'batch_label', 'code', 'pack_type_id'];
  v_max integer;
  v_too_used integer;
  v_min_needed integer;
  v_label text;
  v_existing integer;
  v_code text;
  v_clean text;
  v_pack uuid;
  v_used integer;
  v_updated integer;
begin
  -- ids únicos y existentes
  select coalesce(array_agg(distinct x), '{}') into v_ids from unnest(coalesce(p_code_ids, '{}'::uuid[])) as x;
  if cardinality(v_ids) = 0 then
    raise exception 'Selecciona al menos un código.';
  end if;
  if cardinality(v_ids) > 5000 then
    raise exception 'Máximo 5000 códigos a la vez.';
  end if;

  if p_changes is null or jsonb_typeof(p_changes) <> 'object' or p_changes = '{}'::jsonb then
    raise exception 'Marca al menos un campo para cambiar.';
  end if;
  for v_key in select jsonb_object_keys(p_changes) loop
    if not v_key = any (v_allowed) then
      raise exception 'Ese campo no se puede editar: %.', v_key;
    end if;
  end loop;

  -- Bloquea las filas: nada (ni un canje) las cambia mientras se editan.
  perform 1 from public.codes where id = any (v_ids) for update;
  select count(*) into v_count from public.codes where id = any (v_ids);
  if v_count <> cardinality(v_ids) then
    raise exception 'Alguno de los códigos ya no existe. Recarga la página.';
  end if;

  -- Usos máximos: entero >= 1 y nunca por debajo de los usos ya hechos.
  if p_changes ? 'max_uses' then
    begin
      v_max := (p_changes ->> 'max_uses')::integer;
    exception when others then
      raise exception 'Los usos máximos tienen que ser un número entero.';
    end;
    if v_max is null or v_max < 1 then
      raise exception 'Los usos máximos tienen que ser un entero mayor o igual a 1.';
    end if;
    select count(*), max(uses_count) into v_too_used, v_min_needed
    from public.codes where id = any (v_ids) and uses_count > v_max;
    if v_too_used > 0 then
      raise exception 'No se puede: % código(s) ya tienen más usos que %. El mínimo posible es %.',
        v_too_used, v_max, v_min_needed;
    end if;
  end if;

  if p_changes ? 'one_per_user' and jsonb_typeof(p_changes -> 'one_per_user') <> 'boolean' then
    raise exception 'Uno por jugador tiene que ser sí o no.';
  end if;
  if p_changes ? 'is_active' and jsonb_typeof(p_changes -> 'is_active') <> 'boolean' then
    raise exception 'Activo tiene que ser sí o no.';
  end if;
  if p_changes ? 'expires_at' and jsonb_typeof(p_changes -> 'expires_at') not in ('string', 'null') then
    raise exception 'La fecha de vencimiento no es válida.';
  end if;
  if p_changes ? 'expires_at' and jsonb_typeof(p_changes -> 'expires_at') = 'string' then
    begin
      perform (p_changes ->> 'expires_at')::timestamptz;
    exception when others then
      raise exception 'La fecha de vencimiento no es válida.';
    end;
  end if;

  -- Texto del código y tipo de sobre: un solo código y nunca canjeado.
  if p_changes ? 'code' or p_changes ? 'pack_type_id' then
    if cardinality(v_ids) <> 1 then
      raise exception 'El texto del código y el tipo de sobre se editan de a un código.';
    end if;
    select uses_count into v_used from public.codes where id = v_ids[1];
    if v_used > 0 then
      raise exception 'Este código ya se canjeó: el texto del código y el tipo de sobre no se pueden cambiar.';
    end if;
  end if;

  if p_changes ? 'code' then
    v_code := p_changes ->> 'code';
    v_clean := upper(regexp_replace(coalesce(v_code, ''), '[^A-Za-z0-9]', '', 'g'));
    if length(v_clean) <> 12 then
      raise exception 'El código tiene que tener 12 letras o números (formato XXXX-XXXX-XXXX).';
    end if;
    v_code := substr(v_clean, 1, 4) || '-' || substr(v_clean, 5, 4) || '-' || substr(v_clean, 9, 4);
    if exists (select 1 from public.codes where code = v_code and id <> v_ids[1]) then
      raise exception 'Ya existe otro código con el texto %. Elige uno distinto.', v_code;
    end if;
  end if;

  if p_changes ? 'pack_type_id' then
    begin
      v_pack := (p_changes ->> 'pack_type_id')::uuid;
    exception when others then
      raise exception 'Elige un tipo de sobre.';
    end;
    if v_pack is null or not exists (select 1 from public.pack_types where id = v_pack) then
      raise exception 'El tipo de sobre elegido no existe.';
    end if;
  end if;

  -- Lote: si el nombre ya es de otro lote, pedir confirmación antes de fusionar.
  if p_changes ? 'batch_label' then
    if jsonb_typeof(p_changes -> 'batch_label') not in ('string', 'null') then
      raise exception 'La etiqueta del lote no es válida.';
    end if;
    v_label := nullif(btrim(coalesce(p_changes ->> 'batch_label', '')), '');
    if v_label is not null and char_length(v_label) > 120 then
      raise exception 'La etiqueta del lote no puede superar los 120 caracteres.';
    end if;
    if v_label is not null then
      select count(*) into v_existing
      from public.codes
      where batch_label = v_label and not (id = any (v_ids));
      if v_existing > 0 and not coalesce(p_allow_merge, false) then
        return jsonb_build_object(
          'needs_merge_confirmation', true,
          'label', v_label,
          'existing_count', v_existing,
          'moving_count', cardinality(v_ids)
        );
      end if;
    end if;
  end if;

  update public.codes c
  set
    max_uses = case when p_changes ? 'max_uses' then v_max else c.max_uses end,
    one_per_user = case when p_changes ? 'one_per_user' then (p_changes ->> 'one_per_user')::boolean else c.one_per_user end,
    expires_at = case when p_changes ? 'expires_at' then (p_changes ->> 'expires_at')::timestamptz else c.expires_at end,
    is_active = case when p_changes ? 'is_active' then (p_changes ->> 'is_active')::boolean else c.is_active end,
    batch_label = case when p_changes ? 'batch_label' then v_label else c.batch_label end,
    code = case when p_changes ? 'code' then v_code else c.code end,
    pack_type_id = case when p_changes ? 'pack_type_id' then v_pack else c.pack_type_id end
  where c.id = any (v_ids);
  get diagnostics v_updated = row_count;

  return jsonb_build_object('updated', v_updated);
end;
$$;

revoke execute on function public.admin_update_codes(uuid[], jsonb, boolean) from public, anon, authenticated;
grant execute on function public.admin_update_codes(uuid[], jsonb, boolean) to service_role;

alter table public.pack_types drop column if exists archived_at;

commit;

notify pgrst, 'reload schema';
