-- ============================================================================
-- PRUEBA: eliminar o archivar tipos de sobre (migración
-- 20261004000000_pack_types_delete_archive). Para el SQL Editor de PRUEBAS.
-- NO DEJA DATOS: todo corre dentro de un bloque que siempre se deshace
-- (rollback interno provocado a propósito), incluidas las cartas que entregan
-- el canje y el regalo. Al final muestra una tabla con cada comprobación.
--
-- Crea tres sobres de prueba copiando la configuración de uno que ya tenga
-- cartas activas:
--   LIBRE   sin ningún uso: se elimina de verdad.
--   CODIGO  con un código: no se elimina; archivado, su código se sigue
--           canjeando.
--   REGALO  con un regalo pendiente: no se elimina; archivado, el regalo se
--           sigue abriendo.
-- El canje y la apertura se hacen como un jugador de verdad (rol
-- authenticated con su id en la sesión simulada), igual que desde el navegador.
-- ============================================================================

create or replace function pg_temp.prueba_eliminar_sobres()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $$
declare
  v_sufijo text := upper(substr(md5(random()::text), 1, 4));
  v_nombre text := 'PRUEBA-ELIMINAR-' || v_sufijo;
  v_user uuid;
  v_email text;
  v_admin uuid;
  v_src uuid;
  p_libre uuid;
  p_codigo uuid;
  p_regalo uuid;
  v_code_otro uuid;
  v_gift uuid;
  v_r jsonb;
  v_msg text;
  r text[] := '{}';
begin
  -- Un jugador que pueda canjear, un admin y un sobre con cartas activas.
  select p.id, u.email into v_user, v_email
  from public.profiles p
  join auth.users u on u.id = p.id
  where not public.is_banned(p.id) and u.email is not null
  order by p.is_admin, p.created_at
  limit 1;
  select id into v_admin from public.profiles where is_admin order by created_at limit 1;
  select pt.id into v_src
  from public.pack_types pt
  where exists (select 1 from public.cards c where c.is_active and c.set_id = any (pt.allowed_set_ids))
  order by pt.name
  limit 1;
  if v_user is null or v_admin is null or v_src is null then
    raise exception 'Hace falta al menos un jugador no baneado, un admin y un tipo de sobre con cartas activas.';
  end if;

  begin
    insert into public.pack_types (name, cards_count, rarity_weights, allowed_set_ids)
    select v_nombre || '-LIBRE', cards_count, rarity_weights, allowed_set_ids from public.pack_types where id = v_src
    returning id into p_libre;
    insert into public.pack_types (name, cards_count, rarity_weights, allowed_set_ids)
    select v_nombre || '-CODIGO', cards_count, rarity_weights, allowed_set_ids from public.pack_types where id = v_src
    returning id into p_codigo;
    insert into public.pack_types (name, cards_count, rarity_weights, allowed_set_ids)
    select v_nombre || '-REGALO', cards_count, rarity_weights, allowed_set_ids from public.pack_types where id = v_src
    returning id into p_regalo;

    insert into public.codes (code, pack_type_id, max_uses, uses_count, batch_label)
    values ('PELI-' || v_sufijo || '-0001', p_codigo, 1, 0, v_nombre);
    -- Un código sin canjear de un sobre normal, para intentar pasarlo a uno archivado.
    insert into public.codes (code, pack_type_id, max_uses, uses_count, batch_label)
    values ('PELI-' || v_sufijo || '-0002', v_src, 1, 0, v_nombre)
    returning id into v_code_otro;
    -- Regalo pendiente para el jugador con el sobre REGALO (antes de archivarlo).
    perform public.create_gift_batch(v_admin, v_nombre, null, null, '[]'::jsonb, 'emails', array[v_email], false,
                                     jsonb_build_array(jsonb_build_object('pack_type_id', p_regalo, 'quantity', 1)));
    select g.id into v_gift
    from public.gifts g join public.gift_batches b on b.id = g.batch_id
    where b.title = v_nombre and g.user_id = v_user;

    -- 1-3. Sobre sin uso: se elimina de verdad.
    v_r := public.admin_pack_type_usage(p_libre);
    r := r || ('LIBRE: uso (códigos/canjes/regalos)|0/0/0|' ||
               (v_r ->> 'codes') || '/' || (v_r ->> 'redemptions') || '/' || (v_r ->> 'gift_batches'));
    v_r := public.admin_delete_pack_type(p_libre);
    r := r || ('LIBRE: se elimina|true|' || (v_r ->> 'deleted'));
    r := r || ('LIBRE: ya no existe|0|' || (select count(*) from public.pack_types where id = p_libre));

    -- 4-5. Sobre con un código: no se elimina y no se borra nada.
    v_r := public.admin_delete_pack_type(p_codigo);
    r := r || ('CODIGO: no se elimina (eliminado, códigos)|false, 1|' || (v_r ->> 'deleted') || ', ' || (v_r ->> 'codes'));
    r := r || ('CODIGO: el sobre y su código siguen ahí|1 y 1|' ||
               (select count(*) from public.pack_types where id = p_codigo) || ' y ' ||
               (select count(*) from public.codes where pack_type_id = p_codigo));

    -- 6. Sobre con un regalo pendiente: no se elimina.
    v_r := public.admin_delete_pack_type(p_regalo);
    r := r || ('REGALO: no se elimina (eliminado, regalos)|false, 1|' || (v_r ->> 'deleted') || ', ' || (v_r ->> 'gift_batches'));

    -- Archivar los dos.
    update public.pack_types set archived_at = now() where id in (p_codigo, p_regalo);

    -- 7. Archivado: su código se sigue canjeando.
    perform set_config('request.jwt.claims', json_build_object('sub', v_user, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_user::text, true);
    execute 'set local role authenticated';
    begin
      perform public.redeem_code('PELI-' || v_sufijo || '-0001');
      v_msg := 'se canjeó';
    exception when others then v_msg := sqlerrm; end;
    execute 'reset role';
    r := r || ('CODIGO archivado: su código se canjea|se canjeó|' || v_msg);

    -- 8. Archivado: el regalo pendiente se sigue abriendo.
    execute 'set local role authenticated';
    begin
      perform public.open_gift(v_gift);
      v_msg := 'se abrió';
    exception when others then v_msg := sqlerrm; end;
    execute 'reset role';
    r := r || ('REGALO archivado: el regalo pendiente se abre|se abrió|' || coalesce(v_msg, 'no se encontró el regalo'));

    -- 9-11. No se puede elegir un sobre archivado para algo nuevo.
    begin
      perform public.create_gift_batch(v_admin, v_nombre || '-X', null, p_codigo, '[]'::jsonb, 'emails', array[v_email], true,
                                       jsonb_build_array(jsonb_build_object('pack_type_id', v_src, 'quantity', 1)));
      v_msg := 'se aceptó';
    exception when others then v_msg := sqlerrm; end;
    r := r || ('Regalo nuevo con aspecto archivado|El tipo de sobre elegido para el aspecto está archivado. Desarchívalo o elige otro.|' || v_msg);

    begin
      perform public.create_gift_batch(v_admin, v_nombre || '-X', null, null, '[]'::jsonb, 'emails', array[v_email], true,
                                       jsonb_build_array(jsonb_build_object('pack_type_id', p_regalo, 'quantity', 1)));
      v_msg := 'se aceptó';
    exception when others then v_msg := sqlerrm; end;
    r := r || ('Regalo nuevo con sobre archivado|El tipo de sobre «' || v_nombre || '-REGALO» está archivado. Desarchívalo o elige otro.|' || v_msg);

    begin
      perform public.admin_update_codes(array[v_code_otro], jsonb_build_object('pack_type_id', p_codigo), false);
      v_msg := 'se aceptó';
    exception when others then v_msg := sqlerrm; end;
    r := r || ('Pasar un código a un sobre archivado|El tipo de sobre elegido está archivado. Desarchívalo o elige otro.|' || v_msg);

    -- Deshace TODO lo de arriba (rollback interno a propósito).
    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;  -- un error de verdad: se muestra tal cual
      end if;
  end;

  -- 12-13. Permisos: el navegador no puede ejecutar las funciones nuevas.
  r := r || ('Permisos: anon o authenticated pueden ejecutarlas|no|' ||
             case when has_function_privilege('anon', 'public.admin_pack_type_usage(uuid)', 'execute')
                    or has_function_privilege('authenticated', 'public.admin_pack_type_usage(uuid)', 'execute')
                    or has_function_privilege('anon', 'public.admin_delete_pack_type(uuid)', 'execute')
                    or has_function_privilege('authenticated', 'public.admin_delete_pack_type(uuid)', 'execute')
                  then 'sí' else 'no' end);
  r := r || ('Permisos: service_role puede ejecutarlas|sí|' ||
             case when has_function_privilege('service_role', 'public.admin_pack_type_usage(uuid)', 'execute')
                   and has_function_privilege('service_role', 'public.admin_delete_pack_type(uuid)', 'execute')
                  then 'sí' else 'no' end);

  -- 14-16. No quedó nada.
  r := r || ('Sin datos: sobres de prueba que quedaron|0|' || (select count(*) from public.pack_types where name like v_nombre || '%'));
  r := r || ('Sin datos: códigos de prueba que quedaron|0|' || (select count(*) from public.codes where batch_label = v_nombre));
  r := r || ('Sin datos: regalos de prueba que quedaron|0|' || (select count(*) from public.gift_batches where title like v_nombre || '%'));

  return query
  select i::integer,
         split_part(r[i], '|', 1),
         split_part(r[i], '|', 2),
         split_part(r[i], '|', 3),
         case when split_part(r[i], '|', 2) = split_part(r[i], '|', 3) then 'OK' else 'FALLA' end
  from generate_subscripts(r, 1) as i
  order by i;
end;
$$;

select * from pg_temp.prueba_eliminar_sobres();
