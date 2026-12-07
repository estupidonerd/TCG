-- ============================================================================
-- EDITAR CÓDIGOS DESDE EL ADMIN (1.6.C) -- una sola función para editar uno o
-- muchos códigos ya creados. No cambia ninguna tabla ni columna, ni redeem_code,
-- ni las funciones de lotes de 1.6.B (admin_code_batch_stats y
-- admin_delete_code_batch).
--
--   admin_update_codes(p_code_ids, p_changes, p_allow_merge)
--     p_changes (jsonb) solo con las claves a cambiar; las demás quedan
--     intactas en cada código:
--       max_uses      entero >= 1, y nunca menor que los usos ya hechos
--       one_per_user  true / false
--       expires_at    instante (el admin lo calcula como el FIN del día elegido
--                     en hora de Colombia) o null = sin vencimiento
--       is_active     true / false
--       batch_label   etiqueta del lote (vacía = sin etiqueta). Si ya existe
--                     otro lote con ese nombre, NO se fusiona en silencio:
--                     devuelve needs_merge_confirmation y no cambia nada, a
--                     menos que p_allow_merge sea true.
--       code          texto del código: solo un código a la vez y solo si
--                     nunca se canjeó (uses_count = 0). Se normaliza a
--                     XXXX-XXXX-XXXX (lo único que redeem_code sabe buscar) y
--                     debe ser único.
--       pack_type_id  tipo de sobre: solo un código a la vez y solo si nunca
--                     se canjeó.
--     Todo en una sola operación, con las filas bloqueadas (FOR UPDATE): el
--     límite de "solo si nunca se canjeó" no puede saltarse con un canje
--     simultáneo. Devuelve {updated} o {needs_merge_confirmation, ...}.
--
-- Recibe ids, así que SOLO service_role puede ejecutarla (la llaman acciones
-- del admin después de requireAdmin()).
--
-- Rollback: supabase/rollback/editar_codigos_rollback.sql
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase
-- (primero en el proyecto de pruebas).
-- ============================================================================

begin;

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

comment on function public.admin_update_codes(uuid[], jsonb, boolean) is
  'Edita uno o muchos códigos (solo los campos de p_changes). Texto y tipo de sobre solo si nunca se canjeó. Solo service_role.';

-- ----------------------------------------------------------------------------
-- Verificación: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  f text := 'public.admin_update_codes(uuid[], jsonb, boolean)';
  v_abierta text;
begin
  select p.oid::regprocedure::text into v_abierta
  from pg_proc p
  cross join lateral aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
  where p.oid = f::regprocedure and a.grantee = 0 and a.privilege_type = 'EXECUTE';
  if v_abierta is not null
     or has_function_privilege('anon', f, 'execute')
     or has_function_privilege('authenticated', f, 'execute')
     or not has_function_privilege('service_role', f, 'execute') then
    raise exception 'admin_update_codes no quedó cerrada solo para service_role. Se deshace todo.';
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
