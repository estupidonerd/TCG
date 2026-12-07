-- ============================================================================
-- PRUEBA: redeem_code respeta las ediciones de códigos (1.6.C,
-- migración 20261003000000_admin_update_codes). Para el SQL Editor de PRUEBAS.
-- NO DEJA DATOS: todo corre dentro de un bloque que siempre se deshace
-- (rollback interno provocado a propósito), incluidas las cartas que entrega
-- el canje. Al final muestra una tabla con cada comprobación.
--
-- Los canjes se hacen como un jugador de verdad: con el rol authenticated y su
-- id en la sesión simulada, igual que desde el navegador. Las ediciones se
-- hacen con admin_update_codes, como las hace el panel.
--
--   1. Un código con el vencimiento cambiado al pasado deja de canjearse.
--   2. Un código con los usos agotados no se canjea; al subirle los usos
--      máximos vuelve a funcionar.
--   3. Un código desactivado no se canjea.
-- ============================================================================

create or replace function pg_temp.prueba_editar_codigos()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $$
declare
  v_sufijo text := upper(substr(md5(random()::text), 1, 4));
  v_label text := 'PRUEBA-EDICION-' || v_sufijo;
  v_user uuid;
  v_pack uuid;
  c_venc uuid;
  c_usos uuid;
  c_inact uuid;
  v_msg text;
  r text[] := '{}';
begin
  -- Un jugador que pueda canjear y un sobre que tenga cartas disponibles.
  select p.id into v_user
  from public.profiles p
  where not public.is_banned(p.id)
  order by p.is_admin, p.created_at
  limit 1;
  select pt.id into v_pack
  from public.pack_types pt
  where exists (select 1 from public.cards c where c.is_active and c.set_id = any (pt.allowed_set_ids))
  order by pt.name
  limit 1;
  if v_user is null or v_pack is null then
    raise exception 'Hace falta al menos un jugador no baneado y un tipo de sobre con cartas activas.';
  end if;

  begin
    insert into public.codes (code, pack_type_id, max_uses, uses_count, batch_label)
    values ('PVEN-' || v_sufijo || '-0001', v_pack, 5, 0, v_label) returning id into c_venc;
    insert into public.codes (code, pack_type_id, max_uses, uses_count, batch_label)
    values ('PUSO-' || v_sufijo || '-0002', v_pack, 1, 1, v_label) returning id into c_usos;
    insert into public.codes (code, pack_type_id, max_uses, uses_count, batch_label)
    values ('PINA-' || v_sufijo || '-0003', v_pack, 5, 0, v_label) returning id into c_inact;

    -- 1. Vencimiento cambiado al pasado (final del 1 de enero de 2020 en Colombia).
    perform public.admin_update_codes(array[c_venc], jsonb_build_object('expires_at', '2020-01-02T04:59:59.999Z'), false);
    perform set_config('request.jwt.claims', json_build_object('sub', v_user, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_user::text, true);
    execute 'set local role authenticated';
    begin
      perform public.redeem_code('PVEN-' || v_sufijo || '-0001');
      v_msg := 'se canjeó';
    exception when others then v_msg := sqlerrm; end;
    execute 'reset role';
    r := r || ('Vencimiento cambiado al pasado|Ese código venció.|' || v_msg);

    -- 2. Usos agotados: no se canjea; con usos máximos subidos vuelve a funcionar.
    execute 'set local role authenticated';
    begin
      perform public.redeem_code('PUSO-' || v_sufijo || '-0002');
      v_msg := 'se canjeó';
    exception when others then v_msg := sqlerrm; end;
    execute 'reset role';
    r := r || ('Usos agotados (1 de 1)|Ese código ya alcanzó el máximo de usos.|' || v_msg);

    perform public.admin_update_codes(array[c_usos], jsonb_build_object('max_uses', 2), false);
    execute 'set local role authenticated';
    begin
      perform public.redeem_code('PUSO-' || v_sufijo || '-0002');
      v_msg := 'se canjeó';
    exception when others then v_msg := sqlerrm; end;
    execute 'reset role';
    r := r || ('Usos máximos subidos a 2|se canjeó|' || v_msg);
    r := r || ('Usos hechos después del canje|2|' || (select uses_count from public.codes where id = c_usos));

    -- 3. Desactivado: no se canjea.
    perform public.admin_update_codes(array[c_inact], jsonb_build_object('is_active', false), false);
    execute 'set local role authenticated';
    begin
      perform public.redeem_code('PINA-' || v_sufijo || '-0003');
      v_msg := 'se canjeó';
    exception when others then v_msg := sqlerrm; end;
    execute 'reset role';
    r := r || ('Código desactivado|Ese código ya no está activo.|' || v_msg);

    -- Deshace TODO lo de arriba (rollback interno a propósito).
    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;  -- un error de verdad: se muestra tal cual
      end if;
  end;

  r := r || ('Sin datos: códigos de prueba que quedaron|0|' || (select count(*) from public.codes where batch_label = v_label));
  r := r || ('Sin datos: canjes de prueba que quedaron|0|' ||
             (select count(*) from public.redemptions rd join public.codes c on c.id = rd.code_id where c.batch_label = v_label));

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

select * from pg_temp.prueba_editar_codigos();
