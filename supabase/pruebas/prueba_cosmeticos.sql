-- ============================================================================
-- PRUEBA: cosméticos del jugador (migración 20261104000000_cosmetics).
-- Para el SQL Editor de PRUEBAS. NO DEJA DATOS: todo corre dentro de un bloque que siempre se deshace (rollback
-- interno provocado a propósito). Crea cuentas, una expansión y cartas de mentira, los cosméticos y los artículos
-- de tienda dentro de ese bloque, mueve el reloj de pruebas solo ahí dentro y simula a los jugadores con el rol
-- `authenticated` (o `anon`). Las funciones del admin se llaman como service_role (el rol del SQL Editor).
--
--   1. Estructura y permisos: tablas cerradas, funciones con sus permisos, bucket sin política, restricciones.
--   2. Crear y editar cosméticos (admin_upsert_cosmetic): validaciones, el artículo de la tienda y su imagen.
--   3. La tienda: aparece con precio, desaparece al desactivar, comprar, «ya_lo_tienes», stock, saldo, apagado.
--   4. get_my_cosmetics y equip_cosmetics: Base, reemplazo total, tipo equivocado, lo que no se tiene, desactivar.
--   5. grant_cosmetic y admin_give_cosmetic: una sola vez, sin equipar, sin precio no sale en la tienda.
--   6. La legendaria con extra (se ELIGE entre los cosméticos creados, 20261105): nada visible antes de comprar, se entrega con
--      la carta, sin duplicar ni listar lo que ya tenía, un cosmético apagado se omite; desde 2.26 el extra se puede cambiar también con compras (solo lo recibe quien compre después).
--   7. Borrar: de todos los jugadores, del artículo (o apagado si tiene compras) y de los extras; borrar la cuenta.
--   8. No queda ningún dato.
-- NO prueba compras simultáneas.
-- ============================================================================

create or replace function pg_temp.como(p_uid uuid, p_sql text)
returns jsonb
language plpgsql
as $$
declare
  v jsonb;
begin
  perform set_config('request.jwt.claim.sub', p_uid::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  begin
    execute 'set local role authenticated';
    execute 'select to_jsonb(' || p_sql || ')' into v;
    execute 'reset role';
    return v;
  exception when others then
    execute 'reset role';
    return jsonb_build_object('__error', sqlerrm);
  end;
end;
$$;

create or replace function pg_temp.como_anon(p_sql text)
returns jsonb
language plpgsql
as $$
declare
  v jsonb;
begin
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claims', '', true);
  begin
    execute 'set local role anon';
    execute 'select to_jsonb(' || p_sql || ')' into v;
    execute 'reset role';
    return v;
  exception when others then
    execute 'reset role';
    return jsonb_build_object('__error', sqlerrm);
  end;
end;
$$;

create or replace function pg_temp.err(p_uid uuid, p_sql text)
returns text
language sql
as $$
  select coalesce(pg_temp.como(p_uid, p_sql) ->> '__error', 'sin error');
$$;

-- Una sentencia (select, insert, update, delete) como un jugador: su error, o 'sin error'.
create or replace function pg_temp.err_stmt(p_uid uuid, p_sql text)
returns text
language plpgsql
as $$
begin
  perform set_config('request.jwt.claim.sub', p_uid::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    execute p_sql;
    execute 'reset role';
    return 'sin error';
  exception when others then
    execute 'reset role';
    return sqlerrm;
  end;
end;
$$;

create or replace function pg_temp.err_stmt_anon(p_sql text)
returns text
language plpgsql
as $$
begin
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claims', '', true);
  execute 'set local role anon';
  begin
    execute p_sql;
    execute 'reset role';
    return 'sin error';
  exception when others then
    execute 'reset role';
    return sqlerrm;
  end;
end;
$$;

-- Ejecuta una expresión como service_role (el SQL Editor): su error, o 'sin error'. (Cada llamada queda en su
-- propio subbloque: si falla, no deja nada a medias.)
create or replace function pg_temp.err_servicio(p_expr text)
returns text
language plpgsql
as $$
begin
  execute 'select ' || p_expr;
  return 'sin error';
exception when others then
  return sqlerrm;
end;
$$;

create or replace function pg_temp.reloj(p_ts timestamptz)
returns void
language plpgsql
as $$
begin
  update public.game_settings set allow_test_clock = true, test_clock_offset_minutes = 0;
  update public.game_settings set test_clock_offset_minutes = round(extract(epoch from (p_ts - now())) / 60)::integer;
end;
$$;

create or replace function pg_temp.fecha(p_dia date)
returns void
language sql
as $$
  select pg_temp.reloj((p_dia + time '12:00')::timestamp at time zone 'America/Bogota');
$$;

create or replace function pg_temp.si(p_b boolean)
returns text
language sql
as $$
  select case when p_b then 'sí' else 'no' end;
$$;

-- Una dirección de archivo con la forma del bucket cosmetics.
create or replace function pg_temp.url()
returns text
language sql
as $$
  select 'https://prueba.supabase.co/storage/v1/object/public/cosmetics/' || gen_random_uuid() || '.png';
$$;

-- admin_upsert_cosmetic sin descripción, vista previa, límite ni orden (lo habitual en las pruebas).
create or replace function pg_temp.crear(
  p_kind text, p_name text, p_cover text, p_mat text, p_back text, p_active boolean, p_price integer, p_stock integer
)
returns jsonb
language sql
as $$
  select public.admin_upsert_cosmetic(null, p_kind, p_name, null, p_cover, p_mat, p_back, null, p_active, p_price,
                                      p_stock, null, null, 0);
$$;

create or replace function pg_temp.crear_err(
  p_kind text, p_name text, p_cover text, p_mat text, p_back text, p_active boolean, p_price integer, p_stock integer
)
returns text
language plpgsql
as $$
begin
  perform pg_temp.crear(p_kind, p_name, p_cover, p_mat, p_back, p_active, p_price, p_stock);
  return 'sin error';
exception when others then
  return sqlerrm;
end;
$$;

create or replace function pg_temp.id_de(p_j jsonb)
returns uuid
language sql
as $$
  select (p_j -> 'cosmetic' ->> 'id')::uuid;
$$;

create or replace function pg_temp.item_de(p_cosmetic uuid)
returns uuid
language sql
as $$
  select id from public.shop_items where kind in ('skin', 'back') and ref_id = p_cosmetic;
$$;

create or replace function pg_temp.saldo(p_uid uuid)
returns integer
language sql
as $$
  select coalesce((select balance from public.user_wallets where user_id = p_uid), 0);
$$;

create or replace function pg_temp.tiene(p_uid uuid, p_cosmetic uuid)
returns boolean
language sql
as $$
  select exists (select 1 from public.user_cosmetics where user_id = p_uid and cosmetic_id = p_cosmetic);
$$;

create or replace function pg_temp.comprar(p_uid uuid, p_item uuid)
returns jsonb
language sql
as $$
  select pg_temp.como(p_uid, 'public.buy_shop_item(''' || p_item || '''::uuid)');
$$;

create or replace function pg_temp.mis(p_uid uuid)
returns jsonb
language sql
as $$
  select pg_temp.como(p_uid, 'public.get_my_cosmetics()');
$$;

create or replace function pg_temp.equipar(p_uid uuid, p_skin uuid, p_back uuid)
returns jsonb
language sql
as $$
  select pg_temp.como(p_uid, 'public.equip_cosmetics(' || coalesce('''' || p_skin || '''::uuid', 'null::uuid') || ', '
                             || coalesce('''' || p_back || '''::uuid', 'null::uuid') || ')');
$$;

-- ¿Aparece el artículo en get_shop de este jugador? Devuelve su fila (o null).
create or replace function pg_temp.en_tienda(p_uid uuid, p_item uuid)
returns jsonb
language sql
as $$
  select e from jsonb_array_elements(pg_temp.como(p_uid, 'public.get_shop()') -> 'items') e where e ->> 'id' = p_item::text;
$$;

create or replace function pg_temp.prueba_cosmeticos()
returns table (n integer, prueba text, esperado text, obtenido text, resultado text)
language plpgsql
as $$
declare
  v_s text := substr(md5(random()::text), 1, 6);
  v_a uuid := gen_random_uuid();   -- rico
  v_b uuid := gen_random_uuid();   -- poco saldo
  v_d uuid := gen_random_uuid();   -- solo para borrar su cuenta
  v_set uuid := gen_random_uuid();
  v_l1 uuid := gen_random_uuid();
  v_l2 uuid := gen_random_uuid();
  v_l3 uuid := gen_random_uuid();
  v_sk1 uuid; v_sk2 uuid; v_sk3 uuid; v_bk1 uuid; v_bk2 uuid; v_prem uuid; v_pre uuid;
  v_it_sk1 uuid; v_it_bk1 uuid; v_it_sk3 uuid; v_it_l1 uuid; v_it_l2 uuid; v_it_l3 uuid;
  v_ex_skin uuid; v_ex_back uuid; v_e3s uuid; v_e3b uuid;
  v_cos_antes integer;
  v_c1 text := pg_temp.url(); v_m1 text := pg_temp.url(); v_b1 text := pg_temp.url();
  v_c2 text := pg_temp.url(); v_m3 text := pg_temp.url(); v_b2 text := pg_temp.url();
  v_x1 text := pg_temp.url(); v_x2 text := pg_temp.url(); v_x3 text := pg_temp.url();
  v_y1 text := pg_temp.url(); v_y2 text := pg_temp.url(); v_y3 text := pg_temp.url();
  j jsonb; j2 jsonb; txt text; v_antes integer;
  r text[] := '{}';
  v_clock_antes text;
  v_start_antes text;
begin
  select allow_test_clock::text || '/' || test_clock_offset_minutes::text, legendary_cycle_start::text
    into v_clock_antes, v_start_antes from public.game_settings where id = true;
  select count(*) into v_cos_antes from public.cosmetics;

  begin
    -- ===== Datos conocidos (todo se deshace al final) =====
    insert into auth.users (id, email, raw_user_meta_data) values
      (v_a, 'cos-a-' || v_a || '@prueba.local', '{"full_name":"Cos A"}'),
      (v_b, 'cos-b-' || v_b || '@prueba.local', '{"full_name":"Cos B"}'),
      (v_d, 'cos-d-' || v_d || '@prueba.local', '{"full_name":"Cos D"}');
    insert into public.card_sets (id, name, slug, released_at, is_active)
    values (v_set, 'COS ' || v_s, 'cos-' || v_s, now() - interval '10 days', true);
    insert into public.cards (id, set_id, slug, name, rarity, power, sort_order, is_active) values
      (v_l1, v_set, 'cs-' || v_s || '-l1', 'COS ' || v_s || ' Legendaria Uno', 'legendaria', 1, 99600, true),
      (v_l2, v_set, 'cs-' || v_s || '-l2', 'COS ' || v_s || ' Legendaria Dos', 'legendaria', 1, 99601, true),
      (v_l3, v_set, 'cs-' || v_s || '-l3', 'COS ' || v_s || ' Legendaria Tres', 'legendaria', 1, 99602, true);
    update public.game_settings
    set allow_test_clock = true, test_clock_offset_minutes = 0, legendary_cycle_start = date '2027-01-07',
        cosmetics_enabled = true;
    delete from public.shop_purchases;
    delete from public.shop_items;
    perform pg_temp.fecha(date '2027-01-07');
    perform public.grant_coins(v_a, 100000, 'admin_gift', 'prueba', 'a', 'cos-a');
    perform public.grant_coins(v_b, 100, 'admin_gift', 'prueba', 'b', 'cos-b');

    -- ===== 1. Estructura y permisos =====
    r := r || ('Las 4 tablas nuevas existen y tienen RLS|4, 4|' ||
      (select count(*) from pg_class where oid in ('public.cosmetics'::regclass, 'public.user_cosmetics'::regclass, 'public.user_equipped_cosmetics'::regclass, 'public.shop_item_bonuses'::regclass)) || ', ' ||
      (select count(*) from pg_class where relrowsecurity and oid in ('public.cosmetics'::regclass, 'public.user_cosmetics'::regclass, 'public.user_equipped_cosmetics'::regclass, 'public.shop_item_bonuses'::regclass)));
    r := r || ('Ningún permiso de tabla para anon, authenticated ni PUBLIC en las 4|0|' ||
      (select count(*) from information_schema.role_table_grants where table_schema = 'public' and table_name in ('cosmetics', 'user_cosmetics', 'user_equipped_cosmetics', 'shop_item_bonuses') and grantee in ('anon', 'authenticated', 'PUBLIC')));
    r := r || ('service_role tiene SELECT, INSERT, UPDATE y DELETE en las 4|16|' ||
      (select count(*) from information_schema.role_table_grants where table_schema = 'public' and table_name in ('cosmetics', 'user_cosmetics', 'user_equipped_cosmetics', 'shop_item_bonuses') and grantee = 'service_role' and privilege_type in ('SELECT', 'INSERT', 'UPDATE', 'DELETE')));
    r := r || ('Las 4 tablas no tienen ninguna política de RLS (todo por funciones)|0|' ||
      (select count(*) from pg_policies where schemaname = 'public' and tablename in ('cosmetics', 'user_cosmetics', 'user_equipped_cosmetics', 'shop_item_bonuses')));
    r := r || ('A no lee cosmetics|permission denied for table cosmetics|' || pg_temp.err_stmt(v_a, 'select * from public.cosmetics'));
    r := r || ('A no lee user_cosmetics (ni las suyas)|permission denied for table user_cosmetics|' || pg_temp.err_stmt(v_a, 'select * from public.user_cosmetics'));
    r := r || ('A no lee user_equipped_cosmetics|permission denied for table user_equipped_cosmetics|' || pg_temp.err_stmt(v_a, 'select * from public.user_equipped_cosmetics'));
    r := r || ('A no lee shop_item_bonuses|permission denied for table shop_item_bonuses|' || pg_temp.err_stmt(v_a, 'select * from public.shop_item_bonuses'));
    r := r || ('A no puede escribir en user_cosmetics|permission denied for table user_cosmetics|' || pg_temp.err_stmt(v_a, 'insert into public.user_cosmetics (user_id, cosmetic_id, source) values (''' || v_a || ''', gen_random_uuid(), ''prize'')'));
    r := r || ('A no puede escribir en user_equipped_cosmetics|permission denied for table user_equipped_cosmetics|' || pg_temp.err_stmt(v_a, 'insert into public.user_equipped_cosmetics (user_id) values (''' || v_a || ''')'));
    r := r || ('A no puede escribir en cosmetics|permission denied for table cosmetics|' || pg_temp.err_stmt(v_a, 'update public.cosmetics set active = true'));
    r := r || ('anon no lee cosmetics|permission denied for table cosmetics|' || pg_temp.err_stmt_anon('select * from public.cosmetics'));
    r := r || ('anon no lee user_cosmetics|permission denied for table user_cosmetics|' || pg_temp.err_stmt_anon('select * from public.user_cosmetics'));
    r := r || ('anon no ejecuta get_my_cosmetics|permission denied for function get_my_cosmetics|' || coalesce(pg_temp.como_anon('public.get_my_cosmetics()') ->> '__error', 'sin error'));
    r := r || ('anon no ejecuta equip_cosmetics|permission denied for function equip_cosmetics|' || coalesce(pg_temp.como_anon('public.equip_cosmetics(null, null)') ->> '__error', 'sin error'));
    r := r || ('A no ejecuta grant_cosmetic|permission denied for function grant_cosmetic|' || pg_temp.err(v_a, 'public.grant_cosmetic(''' || v_a || ''', gen_random_uuid(), ''prize'')'));
    r := r || ('A no ejecuta admin_list_cosmetics|permission denied for function admin_list_cosmetics|' || pg_temp.err(v_a, 'public.admin_list_cosmetics()'));
    r := r || ('A no ejecuta admin_upsert_cosmetic|permission denied for function admin_upsert_cosmetic|' || pg_temp.err(v_a, 'public.admin_upsert_cosmetic(null, ''back'', ''x'', null, null, null, ''' || pg_temp.url() || ''', null, true, null, null, null, null, 0)'));
    r := r || ('A no ejecuta admin_delete_cosmetic|permission denied for function admin_delete_cosmetic|' || pg_temp.err(v_a, 'public.admin_delete_cosmetic(gen_random_uuid())'));
    r := r || ('A no ejecuta admin_give_cosmetic|permission denied for function admin_give_cosmetic|' || pg_temp.err(v_a, 'public.admin_give_cosmetic(''' || v_a || ''', gen_random_uuid())'));
    r := r || ('A no ejecuta admin_set_legendary_extra|permission denied for function admin_set_legendary_extra|' || pg_temp.err(v_a, 'public.admin_set_legendary_extra(gen_random_uuid(), null, null)'));
    r := r || ('Las 13 funciones del admin y auxiliares: ni authenticated, ni anon, ni PUBLIC; sí service_role|0, 0, 0, 13|' ||
      (select count(*) filter (where has_function_privilege('authenticated', p.oid, 'execute')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('cosmetic_url_ok', 'cosmetic_brief_json', 'cosmetic_player_json', 'legendary_extra_json', 'grant_cosmetic', 'admin_upsert_cosmetic', 'admin_set_cosmetic_active', 'admin_delete_cosmetic', 'admin_list_cosmetics', 'admin_give_cosmetic', 'admin_set_legendary_extra', 'admin_clear_legendary_extra', 'admin_list_legendary_cycles')) || ', ' ||
      (select count(*) filter (where has_function_privilege('anon', p.oid, 'execute')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('cosmetic_url_ok', 'cosmetic_brief_json', 'cosmetic_player_json', 'legendary_extra_json', 'grant_cosmetic', 'admin_upsert_cosmetic', 'admin_set_cosmetic_active', 'admin_delete_cosmetic', 'admin_list_cosmetics', 'admin_give_cosmetic', 'admin_set_legendary_extra', 'admin_clear_legendary_extra', 'admin_list_legendary_cycles')) || ', ' ||
      (select count(*) from pg_proc p cross join lateral aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a where p.pronamespace = 'public'::regnamespace and p.proname in ('cosmetic_url_ok', 'cosmetic_brief_json', 'cosmetic_player_json', 'legendary_extra_json', 'grant_cosmetic', 'admin_upsert_cosmetic', 'admin_set_cosmetic_active', 'admin_delete_cosmetic', 'admin_list_cosmetics', 'admin_give_cosmetic', 'admin_set_legendary_extra', 'admin_clear_legendary_extra', 'admin_list_legendary_cycles') and a.grantee = 0 and a.privilege_type = 'EXECUTE') || ', ' ||
      (select count(*) filter (where has_function_privilege('service_role', p.oid, 'execute')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('cosmetic_url_ok', 'cosmetic_brief_json', 'cosmetic_player_json', 'legendary_extra_json', 'grant_cosmetic', 'admin_upsert_cosmetic', 'admin_set_cosmetic_active', 'admin_delete_cosmetic', 'admin_list_cosmetics', 'admin_give_cosmetic', 'admin_set_legendary_extra', 'admin_clear_legendary_extra', 'admin_list_legendary_cycles')));
    r := r || ('get_my_cosmetics y equip_cosmetics: authenticated sí, anon no, PUBLIC no, SECURITY DEFINER|2, 0, 0, 2|' ||
      (select count(*) filter (where has_function_privilege('authenticated', p.oid, 'execute')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('get_my_cosmetics', 'equip_cosmetics')) || ', ' ||
      (select count(*) filter (where has_function_privilege('anon', p.oid, 'execute')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('get_my_cosmetics', 'equip_cosmetics')) || ', ' ||
      (select count(*) from pg_proc p cross join lateral aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a where p.pronamespace = 'public'::regnamespace and p.proname in ('get_my_cosmetics', 'equip_cosmetics') and a.grantee = 0 and a.privilege_type = 'EXECUTE') || ', ' ||
      (select count(*) filter (where p.prosecdef) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('get_my_cosmetics', 'equip_cosmetics')));
    r := r || ('El bucket cosmetics es público|sí|' || pg_temp.si(exists (select 1 from storage.buckets where id = 'cosmetics' and public)));
    r := r || ('Ninguna política de storage.objects deja listar cosmetics (ni una sin filtro de bucket)|0|' ||
      (select count(*) from pg_policies where schemaname = 'storage' and tablename = 'objects' and cmd in ('SELECT', 'ALL') and roles && array['public', 'anon', 'authenticated']::name[] and (qual is null or qual not like '%bucket_id%' or qual like '%cosmetics%')));
    r := r || ('game_settings.cosmetics_enabled existe y por defecto es true|true|' ||
      (select (column_default)::text from information_schema.columns where table_schema = 'public' and table_name = 'game_settings' and column_name = 'cosmetics_enabled'));
    r := r || ('Ninguna función de public abierta a anon salvo las 2 de la pantalla de entrada|2|' || (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and has_function_privilege('anon', p.oid, 'execute')));

    -- Restricciones de las tablas (como service_role: el SQL Editor). Cada una en su subbloque: no deja nada.
    r := r || ('Una skin con dorso se rechaza|cosmetics_skin_files|' || pg_temp.restr('insert into public.cosmetics (kind, name, cover_url, back_url) values (''skin'', ''x'', ''a'', ''b'')'));
    r := r || ('Una skin sin cover ni mat se rechaza|cosmetics_skin_files|' || pg_temp.restr('insert into public.cosmetics (kind, name) values (''skin'', ''x'')'));
    r := r || ('Un dorso sin archivo se rechaza|cosmetics_back_files|' || pg_temp.restr('insert into public.cosmetics (kind, name) values (''back'', ''x'')'));
    r := r || ('Un dorso con cover se rechaza|cosmetics_back_files|' || pg_temp.restr('insert into public.cosmetics (kind, name, back_url, cover_url) values (''back'', ''x'', ''a'', ''b'')'));
    r := r || ('Un tipo que no es skin ni back se rechaza|cosmetics_kind_check|' || pg_temp.restr('insert into public.cosmetics (kind, name, back_url) values (''otro'', ''x'', ''a'')'));
    r := r || ('Un nombre vacío se rechaza|cosmetics_name_check|' || pg_temp.restr('insert into public.cosmetics (kind, name, back_url) values (''back'', ''   '', ''a'')'));
    r := r || ('Un origen que no es shop, prize, gift ni legendary se rechaza|user_cosmetics_source_check|' || pg_temp.restr('insert into public.user_cosmetics (user_id, cosmetic_id, source) select ''' || v_a || ''', id, ''robo'' from (select gen_random_uuid() as id) x'));

    -- ===== 2. Crear y editar cosméticos =====
    j := pg_temp.crear('skin', 'Skin completa', v_c1, v_m1, null, true, null, null);
    v_sk1 := pg_temp.id_de(j);
    r := r || ('Se crea una skin con cover y mat, sin precio: no crea artículo|sí, no|' || pg_temp.si(v_sk1 is not null) || ', ' || pg_temp.si(pg_temp.item_de(v_sk1) is not null));
    r := r || ('Queda con su cover, su mat y sin dorso|sí, sí, no|' || pg_temp.si((j -> 'cosmetic' ->> 'cover_url') = v_c1) || ', ' || pg_temp.si((j -> 'cosmetic' ->> 'mat_url') = v_m1) || ', ' || pg_temp.si((j -> 'cosmetic' ->> 'back_url') is not null));
    j := pg_temp.crear('skin', 'Skin solo cover', v_c2, null, null, true, null, null);
    v_sk2 := pg_temp.id_de(j);
    j := pg_temp.crear('skin', 'Skin solo mat', null, v_m3, null, true, null, null);
    v_sk3 := pg_temp.id_de(j);
    j := pg_temp.crear('back', 'Dorso uno', null, null, v_b1, true, null, null);
    v_bk1 := pg_temp.id_de(j);
    j := pg_temp.crear('back', 'Dorso dos', null, null, v_b2, true, null, null);
    v_bk2 := pg_temp.id_de(j);
    r := r || ('Se crean skins solo con cover, solo con mat, y dos dorsos|5|' || (select count(*) from public.cosmetics where id in (v_sk1, v_sk2, v_sk3, v_bk1, v_bk2)));
    v_prem := pg_temp.id_de(pg_temp.crear('back', 'Nace apagado', null, null, pg_temp.url(), null, null, null));
    r := r || ('Un cosmético sin indicar activo nace apagado|no|' || pg_temp.si((select active from public.cosmetics where id = v_prem)));
    r := r || ('Una dirección que no es del bucket cosmetics se rechaza|Una de las direcciones de archivo no es válida: tiene que ser un archivo subido al almacén de cosméticos.|' || pg_temp.crear_err('back', 'x', null, null, 'https://otro.com/imagen.png', true, null, null));
    r := r || ('Una skin sin cover ni mat se rechaza|Una skin necesita al menos el cover o el mat.|' || pg_temp.crear_err('skin', 'x', null, null, null, true, null, null));
    r := r || ('Una skin con dorso se rechaza|Una skin no lleva dorso.|' || pg_temp.crear_err('skin', 'x', pg_temp.url(), null, pg_temp.url(), true, null, null));
    r := r || ('Un dorso sin archivo se rechaza|Un dorso necesita su archivo.|' || pg_temp.crear_err('back', 'x', null, null, null, true, null, null));
    r := r || ('Un dorso con cover se rechaza|Un dorso no lleva cover ni mat.|' || pg_temp.crear_err('back', 'x', pg_temp.url(), null, pg_temp.url(), true, null, null));
    r := r || ('Un tipo inválido se rechaza|El tipo tiene que ser skin o dorso.|' || pg_temp.crear_err('marco', 'x', null, null, pg_temp.url(), true, null, null));
    r := r || ('Un nombre vacío se rechaza|El nombre es obligatorio y puede tener hasta 80 letras.|' || pg_temp.crear_err('back', '  ', null, null, pg_temp.url(), true, null, null));
    r := r || ('Un precio de 0 se rechaza|El precio tiene que ser de 1 moneda o más.|' || pg_temp.crear_err('back', 'x', null, null, pg_temp.url(), true, 0, null));
    r := r || ('Un stock negativo se rechaza|El stock no puede ser negativo.|' || pg_temp.crear_err('back', 'x', null, null, pg_temp.url(), true, 100, -1));
    r := r || ('Un límite por temporada se rechaza|Disponible cuando existan las temporadas|' || pg_temp.err_servicio('public.admin_upsert_cosmetic(null, ''back'', ''x'', null, null, null, ''' || pg_temp.url() || ''', null, true, 100, null, 1, ''season'', 0)'));
    -- Con precio: nace su artículo en la tienda.
    j := public.admin_upsert_cosmetic(null, 'skin', 'Skin en venta', 'Una descripción', v_x1, v_x2, null, null, true, 300, 5, null, null, 7);
    v_pre := pg_temp.id_de(j);
    v_it_sk1 := pg_temp.item_de(v_pre);
    r := r || ('Con precio se crea el artículo de la tienda (tipo, precio, stock, orden, activo)|skin, 300, 5, 7, sí|' || (select kind || ', ' || price || ', ' || global_stock || ', ' || sort_order || ', ' || pg_temp.si(active) from public.shop_items where id = v_it_sk1));
    r := r || ('El artículo copia el nombre, la descripción y apunta al cosmético|Skin en venta, Una descripción, sí|' || (select title || ', ' || description || ', ' || pg_temp.si(ref_id = v_pre) from public.shop_items where id = v_it_sk1));
    r := r || ('Por defecto el límite es 1 por jugador para siempre|1, forever|' || (select per_user_limit || ', ' || per_user_period from public.shop_items where id = v_it_sk1));
    r := r || ('Sin vista previa, la imagen del artículo es el cover|sí|' || pg_temp.si((select image_url = v_x1 from public.shop_items where id = v_it_sk1)));
    j := public.admin_upsert_cosmetic(v_pre, 'skin', 'Skin en venta', 'Una descripción', v_x1, null, null, v_x3, true, 450, 9, 2, 'week', 7);
    r := r || ('Editar con vista previa: el artículo usa esa imagen, el nuevo precio y stock, y el límite dado|sí, 450, 9, 2, week|' || (select pg_temp.si(image_url = v_x3) || ', ' || price || ', ' || global_stock || ', ' || per_user_limit || ', ' || per_user_period from public.shop_items where id = v_it_sk1));
    r := r || ('Editar no cambia el artículo de sitio (sigue siendo uno solo)|1|' || (select count(*) from public.shop_items where ref_id = v_pre));
    r := r || ('El tipo de un cosmético no se puede cambiar|El tipo de un cosmético no se puede cambiar: crea uno nuevo.|' || pg_temp.err_servicio('public.admin_upsert_cosmetic(''' || v_pre || ''', ''back'', ''x'', null, null, null, ''' || pg_temp.url() || ''', null, true, 450, 9, null, null, 0)'));
    r := r || ('Editar un cosmético que no existe se rechaza|Ese cosmético no existe.|' || pg_temp.err_servicio('public.admin_upsert_cosmetic(gen_random_uuid(), ''back'', ''x'', null, null, null, ''' || pg_temp.url() || ''', null, true, null, null, null, null, 0)'));
    j := public.admin_upsert_cosmetic(v_pre, 'skin', 'Skin en venta', 'Una descripción', v_x1, null, null, v_x3, true, null, null, null, null, 0);
    r := r || ('Precio vacío en un cosmético sin compras: ya no se vende y el artículo se borra|0|' || (select count(*) from public.shop_items where ref_id = v_pre));
    -- Se vuelve a poner en venta para las pruebas de la tienda.
    j := public.admin_upsert_cosmetic(v_pre, 'skin', 'Skin en venta', 'Una descripción', v_x1, null, null, v_x3, true, 300, null, null, null, 7);
    v_it_sk1 := pg_temp.item_de(v_pre);

    -- ===== 3. La tienda =====
    -- v_sk1 (completa) y v_bk1 se ponen en venta; v_sk3 queda como premio.
    perform public.admin_upsert_cosmetic(v_sk1, 'skin', 'Skin completa', null, v_c1, v_m1, null, null, true, 500, null, null, null, 1);
    perform public.admin_upsert_cosmetic(v_bk1, 'back', 'Dorso uno', null, null, null, v_b1, null, true, 200, 1, null, null, 2);
    v_it_sk3 := pg_temp.item_de(v_sk1);
    v_it_bk1 := pg_temp.item_de(v_bk1);
    j := pg_temp.en_tienda(v_a, v_it_sk3);
    r := r || ('La skin con precio aparece en get_shop, con su precio y estado ok|skin, 500, ok|' || coalesce((j ->> 'kind') || ', ' || (j ->> 'price') || ', ' || (j ->> 'status'), 'no aparece'));
    r := r || ('El dorso con precio aparece en get_shop|back, 200, ok|' || coalesce((pg_temp.en_tienda(v_a, v_it_bk1) ->> 'kind') || ', ' || (pg_temp.en_tienda(v_a, v_it_bk1) ->> 'price') || ', ' || (pg_temp.en_tienda(v_a, v_it_bk1) ->> 'status'), 'no aparece'));
    r := r || ('Un cosmético sin precio (premio) no aparece en la tienda|0|' || (select count(*) from jsonb_array_elements(pg_temp.como(v_a, 'public.get_shop()') -> 'items') e where e ->> 'title' in ('Skin solo mat', 'Skin solo cover', 'Dorso dos')));
    r := r || ('get_shop no deja ver ningún archivo del cosmético que no sea la imagen del artículo|no|' || pg_temp.si(position(v_m1 in (pg_temp.como(v_a, 'public.get_shop()'))::text) > 0));
    perform public.admin_set_cosmetic_active(v_sk1, false);
    r := r || ('Desactivar el cosmético apaga su artículo y desaparece de la tienda|no, no|' || pg_temp.si((select active from public.shop_items where id = v_it_sk3)) || ', ' || pg_temp.si(pg_temp.en_tienda(v_a, v_it_sk3) is not null));
    r := r || ('Comprar algo desactivado se rechaza|Ese artículo no está disponible.|' || coalesce(pg_temp.comprar(v_a, v_it_sk3) ->> '__error', 'sin error'));
    perform public.admin_set_cosmetic_active(v_sk1, true);
    r := r || ('Reactivarlo lo devuelve a la tienda|sí, sí|' || pg_temp.si((select active from public.shop_items where id = v_it_sk3)) || ', ' || pg_temp.si(pg_temp.en_tienda(v_a, v_it_sk3) is not null));
    -- Apagado general.
    update public.game_settings set cosmetics_enabled = false;
    r := r || ('Con los cosméticos apagados no salen en la tienda|0|' || (select count(*) from jsonb_array_elements(pg_temp.como(v_a, 'public.get_shop()') -> 'items') e where e ->> 'kind' in ('skin', 'back')));
    r := r || ('…y comprarlos se rechaza sin cobrar|Los cosméticos están apagados por ahora., 100000|' || (pg_temp.comprar(v_a, v_it_sk3) ->> '__error') || ', ' || pg_temp.saldo(v_a));
    r := r || ('…y get_my_cosmetics lo dice y no entrega nada|no, 0|' || pg_temp.si((pg_temp.mis(v_a) ->> 'enabled')::boolean) || ', ' || jsonb_array_length(pg_temp.mis(v_a) -> 'owned'));
    r := r || ('…y equipar se rechaza|Los cosméticos están apagados por ahora.|' || pg_temp.err(v_a, 'public.equip_cosmetics(null, null)'));
    update public.game_settings set cosmetics_enabled = true;
    -- Comprar.
    j := pg_temp.comprar(v_a, v_it_sk3);
    r := r || ('A compra la skin: cobra 500 y entrega el cosmético|sí, 500, 99500, skin|' || pg_temp.si(pg_temp.tiene(v_a, v_sk1)) || ', ' || (j ->> 'price_paid') || ', ' || pg_temp.saldo(v_a) || ', ' || (j -> 'delivery' -> 'cosmetic' ->> 'kind'));
    r := r || ('La respuesta trae el cosmético con su nombre y vista previa|Skin completa, sí|' || (j -> 'delivery' -> 'cosmetic' ->> 'name') || ', ' || pg_temp.si((j -> 'delivery' -> 'cosmetic' ->> 'preview_url') is not null));
    r := r || ('Queda con origen shop|shop|' || (select source from public.user_cosmetics where user_id = v_a and cosmetic_id = v_sk1));
    r := r || ('La compra no lo equipa|null|' || coalesce((pg_temp.mis(v_a) -> 'equipped' ->> 'skin'), 'null'));
    r := r || ('La tienda ahora lo marca ya_lo_tienes|ya_lo_tienes|' || (pg_temp.en_tienda(v_a, v_it_sk3) ->> 'status'));
    r := r || ('Comprarlo otra vez se rechaza sin cobrar|ya_lo_tienes, 99500|' || (pg_temp.comprar(v_a, v_it_sk3) ->> '__error') || ', ' || pg_temp.saldo(v_a));
    r := r || ('Y no se duplica|1|' || (select count(*) from public.user_cosmetics where user_id = v_a and cosmetic_id = v_sk1));
    r := r || ('B (con 100 monedas) no puede comprar la skin de 500: saldo_insuficiente, sin cobro ni entrega|saldo_insuficiente, 100, no|' || (pg_temp.comprar(v_b, v_it_sk3) ->> '__error') || ', ' || pg_temp.saldo(v_b) || ', ' || pg_temp.si(pg_temp.tiene(v_b, v_sk1)));
    r := r || ('La venta se anota: vendidas 1 y una compra registrada|1, 1|' || (select global_sold from public.shop_items where id = v_it_sk3) || ', ' || (select count(*) from public.shop_purchases where item_id = v_it_sk3));
    -- Stock 1 del dorso.
    j := pg_temp.comprar(v_a, v_it_bk1);
    r := r || ('A compra el dorso (stock 1): lo recibe|sí, back|' || pg_temp.si(pg_temp.tiene(v_a, v_bk1)) || ', ' || (j -> 'delivery' -> 'cosmetic' ->> 'kind'));
    perform public.grant_coins(v_b, 5000, 'admin_gift', 'prueba', 'b2', 'cos-b2');
    r := r || ('B no puede comprar el dorso agotado|agotado, no|' || (pg_temp.comprar(v_b, v_it_bk1) ->> '__error') || ', ' || pg_temp.si(pg_temp.tiene(v_b, v_bk1)));
    -- Un cosmético apagado a mano debajo de un artículo activo: no se vende.
    update public.cosmetics set active = false where id = v_pre;
    r := r || ('Un artículo activo cuyo cosmético está apagado no se vende y no cobra|Ese artículo no está disponible., 5100|' || (pg_temp.comprar(v_b, v_it_sk1) ->> '__error') || ', ' || pg_temp.saldo(v_b));
    r := r || ('…y get_shop lo ignora|no|' || pg_temp.si(pg_temp.en_tienda(v_b, v_it_sk1) is not null));
    update public.cosmetics set active = true where id = v_pre;
    r := r || ('Con el cosmético encendido B sí compra la skin en venta (300)|sí, 4800|' || pg_temp.si((pg_temp.comprar(v_b, v_it_sk1) ->> 'purchase_id') is not null) || ', ' || pg_temp.saldo(v_b));
    -- Las otras ramas de compra siguen igual: un sobre ya no se prueba aquí (lo cubre prueba_tienda.sql).

    -- ===== 4. get_my_cosmetics y equip_cosmetics =====
    j := pg_temp.mis(v_d);
    r := r || ('Sin ningún cosmético: nada que mostrar|true, 0, no, no, null, null|' || (j ->> 'enabled') || ', ' || jsonb_array_length(j -> 'owned') || ', ' || pg_temp.si((j ->> 'has_skin')::boolean) || ', ' || pg_temp.si((j ->> 'has_back')::boolean) || ', ' || coalesce(j -> 'equipped' ->> 'skin', 'null') || ', ' || coalesce(j -> 'equipped' ->> 'back', 'null'));
    j := pg_temp.mis(v_a);
    r := r || ('A tiene una skin y un dorso: los dos selectores|2, sí, sí|' || jsonb_array_length(j -> 'owned') || ', ' || pg_temp.si((j ->> 'has_skin')::boolean) || ', ' || pg_temp.si((j ->> 'has_back')::boolean));
    r := r || ('Cada cosmético trae sus archivos|sí, sí|' || pg_temp.si(exists (select 1 from jsonb_array_elements(j -> 'owned') o where o ->> 'id' = v_sk1::text and o ->> 'cover_url' = v_c1 and o ->> 'mat_url' = v_m1)) || ', ' || pg_temp.si(exists (select 1 from jsonb_array_elements(j -> 'owned') o where o ->> 'id' = v_bk1::text and o ->> 'back_url' = v_b1)));
    r := r || ('B solo ve lo suyo (la skin en venta), no lo de A|1, sí, no|' || jsonb_array_length(pg_temp.mis(v_b) -> 'owned') || ', ' || pg_temp.si(exists (select 1 from jsonb_array_elements(pg_temp.mis(v_b) -> 'owned') o where o ->> 'id' = v_pre::text)) || ', ' || pg_temp.si(exists (select 1 from jsonb_array_elements(pg_temp.mis(v_b) -> 'owned') o where o ->> 'id' = v_sk1::text)));
    j := pg_temp.equipar(v_a, v_sk1, v_bk1);
    r := r || ('A equipa su skin y su dorso (Guardar)|Skin completa, Dorso uno|' || (j -> 'equipped' -> 'skin' ->> 'name') || ', ' || (j -> 'equipped' -> 'back' ->> 'name'));
    r := r || ('Lo equipado de A no se ve en B|null, null|' || coalesce(pg_temp.mis(v_b) -> 'equipped' ->> 'skin', 'null') || ', ' || coalesce(pg_temp.mis(v_b) -> 'equipped' ->> 'back', 'null'));
    r := r || ('Equipar solo la skin quita el dorso (reemplaza todo)|Skin completa, null|' || (pg_temp.equipar(v_a, v_sk1, null) -> 'equipped' -> 'skin' ->> 'name') || ', ' || coalesce(pg_temp.mis(v_a) -> 'equipped' ->> 'back', 'null'));
    r := r || ('Elegir Base (nulos) quita todo|null, null|' || coalesce(pg_temp.equipar(v_a, null, null) -> 'equipped' ->> 'skin', 'null') || ', ' || coalesce(pg_temp.mis(v_a) -> 'equipped' ->> 'back', 'null'));
    r := r || ('Equipar de nuevo funciona tras Base|Skin completa|' || (pg_temp.equipar(v_a, v_sk1, null) -> 'equipped' -> 'skin' ->> 'name'));
    -- Una skin sin mat: al elegirla el mat anterior desaparece (la skin equipada es otra).
    perform public.grant_cosmetic(v_a, v_sk2, 'prize');
    j := pg_temp.equipar(v_a, v_sk2, null);
    r := r || ('Elegir una skin sin mat quita el mat anterior|Skin solo cover, null|' || (j -> 'equipped' -> 'skin' ->> 'name') || ', ' || coalesce(j -> 'equipped' -> 'skin' ->> 'mat_url', 'null'));
    perform public.grant_cosmetic(v_a, v_sk3, 'prize');
    j := pg_temp.equipar(v_a, v_sk3, null);
    r := r || ('Elegir una skin solo con mat quita el cover anterior|Skin solo mat, null, sí|' || (j -> 'equipped' -> 'skin' ->> 'name') || ', ' || coalesce(j -> 'equipped' -> 'skin' ->> 'cover_url', 'null') || ', ' || pg_temp.si((j -> 'equipped' -> 'skin' ->> 'mat_url') is not null));
    r := r || ('Equipar algo que no tienes se rechaza|No tienes esa skin.|' || pg_temp.err(v_d, 'public.equip_cosmetics(''' || v_sk1 || ''', null)'));
    r := r || ('…un dorso que no tienes|No tienes ese dorso.|' || pg_temp.err(v_d, 'public.equip_cosmetics(null, ''' || v_bk1 || ''')'));
    r := r || ('…lo que tiene otro jugador (B no tiene el dorso de A)|No tienes ese dorso.|' || pg_temp.err(v_b, 'public.equip_cosmetics(null, ''' || v_bk1 || ''')'));
    r := r || ('Un dorso en la ranura de la skin se rechaza|Ese cosmético no es una skin.|' || pg_temp.err(v_a, 'public.equip_cosmetics(''' || v_bk1 || ''', null)'));
    r := r || ('Una skin en la ranura del dorso se rechaza|Ese cosmético no es un dorso.|' || pg_temp.err(v_a, 'public.equip_cosmetics(null, ''' || v_sk1 || ''')'));
    r := r || ('Un id que no existe se rechaza|No tienes esa skin.|' || pg_temp.err(v_a, 'public.equip_cosmetics(gen_random_uuid(), null)'));
    r := r || ('Un error al equipar no cambia lo equipado|Skin solo mat|' || (pg_temp.mis(v_a) -> 'equipped' -> 'skin' ->> 'name'));
    r := r || ('Sin sesión no se puede equipar|Necesitas iniciar sesión.|' || pg_temp.sin_sesion('public.equip_cosmetics(null, null)'));
    r := r || ('Sin sesión get_my_cosmetics tampoco|Necesitas iniciar sesión.|' || pg_temp.sin_sesion('public.get_my_cosmetics()'));
    -- Apagar lo equipado: vuelve a Base sin errores.
    perform pg_temp.equipar(v_a, v_sk1, v_bk1);
    perform public.admin_set_cosmetic_active(v_sk1, false);
    j := pg_temp.mis(v_a);
    r := r || ('Si lo equipado se desactiva, vuelve a Base sin error (y ya no se lista)|null, sí, 3|' || coalesce(j -> 'equipped' ->> 'skin', 'null') || ', ' || pg_temp.si((j -> 'equipped' -> 'back' ->> 'name') = 'Dorso uno') || ', ' || jsonb_array_length(j -> 'owned'));
    r := r || ('Lo que ya tenía se conserva en la base (sigue su fila)|sí|' || pg_temp.si(pg_temp.tiene(v_a, v_sk1)));
    r := r || ('Equipar algo desactivado se rechaza|No tienes esa skin.|' || pg_temp.err(v_a, 'public.equip_cosmetics(''' || v_sk1 || ''', null)'));
    perform public.admin_set_cosmetic_active(v_sk1, true);
    r := r || ('Al reactivarlo vuelve a mostrarse y a estar equipado|Skin completa|' || coalesce(pg_temp.mis(v_a) -> 'equipped' -> 'skin' ->> 'name', 'null'));
    -- La skin de A ya no se puede equipar si le quitan el cosmético de golpe: se simula borrando.
    perform pg_temp.equipar(v_a, v_sk3, v_bk1);
    j2 := public.admin_delete_cosmetic(v_sk3);
    r := r || ('Borrar un cosmético equipado devuelve esa ranura a Base sin error y lo demás sigue|null, Dorso uno, no|' || coalesce(pg_temp.mis(v_a) -> 'equipped' -> 'skin' ->> 'name', 'null') || ', ' || (pg_temp.mis(v_a) -> 'equipped' -> 'back' ->> 'name') || ', ' || pg_temp.si(pg_temp.tiene(v_a, v_sk3)));

    -- ===== 5. grant_cosmetic y admin_give_cosmetic =====
    txt := public.grant_cosmetic(v_d, v_sk2, 'gift')::text || ', ' || public.grant_cosmetic(v_d, v_sk2, 'gift')::text;
    r := r || ('grant_cosmetic entrega la primera vez (true) y no la segunda (false)|true, false, 1|' || txt || ', ' ||
      (select count(*) from public.user_cosmetics where user_id = v_d and cosmetic_id = v_sk2));
    r := r || ('No lo equipa, y queda con el origen indicado|null, gift|' || coalesce(pg_temp.mis(v_d) -> 'equipped' ->> 'skin', 'null') || ', ' || (select source from public.user_cosmetics where user_id = v_d and cosmetic_id = v_sk2));
    r := r || ('Un origen inválido se rechaza|El origen del cosmético no es válido.|' || pg_temp.err_servicio('public.grant_cosmetic(''' || v_d || ''', ''' || v_bk2 || ''', ''robo'')'));
    r := r || ('Un cosmético sin precio (premio) está en Ajustes del jugador y no en la tienda|sí, no|' ||
      pg_temp.si(exists (select 1 from jsonb_array_elements(pg_temp.mis(v_d) -> 'owned') o where o ->> 'id' = v_sk2::text)) || ', ' ||
      pg_temp.si(exists (select 1 from jsonb_array_elements(pg_temp.como(v_d, 'public.get_shop()') -> 'items') e where e ->> 'title' = 'Skin solo cover')));
    r := r || ('admin_give_cosmetic entrega (delivered true) y la segunda vez no (false)|true, false|' ||
      (public.admin_give_cosmetic(v_b, v_bk2) ->> 'delivered') || ', ' || (public.admin_give_cosmetic(v_b, v_bk2) ->> 'delivered'));
    r := r || ('…con origen prize y sin equiparlo|prize, null|' || (select source from public.user_cosmetics where user_id = v_b and cosmetic_id = v_bk2) || ', ' || coalesce(pg_temp.mis(v_b) -> 'equipped' ->> 'back', 'null'));
    r := r || ('Dar a un jugador que no existe se rechaza|Ese jugador no existe.|' || pg_temp.err_servicio('public.admin_give_cosmetic(gen_random_uuid(), ''' || v_bk2 || ''')'));
    r := r || ('Dar un cosmético que no existe se rechaza|Ese cosmético no existe.|' || pg_temp.err_servicio('public.admin_give_cosmetic(''' || v_b || ''', gen_random_uuid())'));
    j := public.admin_list_cosmetics();
    r := r || ('admin_list_cosmetics: cuántos jugadores tienen la skin completa y su artículo|1, 500, 1|' ||
      (select (e ->> 'owners') || ', ' || (e -> 'item' ->> 'price') || ', ' || (e -> 'item' ->> 'purchases') from jsonb_array_elements(j -> 'cosmetics') e where e ->> 'id' = v_sk1::text));
    r := r || ('admin_list_cosmetics: un premio no tiene artículo|null|' || (select coalesce(e -> 'item' ->> 'id', 'null') from jsonb_array_elements(j -> 'cosmetics') e where e ->> 'id' = v_sk2::text));

    -- ===== 6. La legendaria con extra: se ELIGE entre los cosméticos creados =====
    perform public.admin_set_legendary_cycle(1, v_l1, 500, null);
    perform public.admin_set_legendary_cycle(2, v_l2, 500, null);
    perform public.admin_set_legendary_cycle(3, v_l3, 500, null);
    v_it_l1 := (public.admin_list_legendary_cycles(1, 1) -> 'cycles' -> 0 ->> 'item_id')::uuid;
    v_it_l2 := (public.admin_list_legendary_cycles(2, 1) -> 'cycles' -> 0 ->> 'item_id')::uuid;
    v_it_l3 := (public.admin_list_legendary_cycles(3, 1) -> 'cycles' -> 0 ->> 'item_id')::uuid;
    r := r || ('Un ciclo sin extra: el campo extra es null|null|' || jsonb_typeof(public.admin_list_legendary_cycles(1, 1) -> 'cycles' -> 0 -> 'extra'));
    -- Los cosméticos que se van a elegir ya existen (solo premio, sin precio), con archivos propios.
    v_ex_skin := pg_temp.id_de(pg_temp.crear('skin', 'Skin extra', v_y1, v_y2, null, true, null, null));
    v_ex_back := pg_temp.id_de(pg_temp.crear('back', 'Dorso extra', null, null, v_y3, true, null, null));
    v_e3s := pg_temp.id_de(pg_temp.crear('skin', 'Skin extra apagada', pg_temp.url(), null, null, false, null, null));
    SELECT count(*) INTO v_antes FROM public.cosmetics;
    j := public.admin_set_legendary_extra(v_it_l1, v_ex_skin, v_bk1);
    r := r || ('El extra enlaza la skin y el dorso elegidos (aunque el dorso esté en venta), sin bloquear todavía|sí, sí, false|' || pg_temp.si((j -> 'skin' ->> 'id')::uuid = v_ex_skin) || ', ' || pg_temp.si((j -> 'back' ->> 'id')::uuid = v_bk1) || ', ' || (j ->> 'locked'));
    r := r || ('No crea ningún cosmético nuevo|0|' || ((select count(*) from public.cosmetics) - v_antes));
    r := r || ('Quedan enlazados 2 al artículo de la legendaria|2|' || (select count(*) from public.shop_item_bonuses where item_id = v_it_l1));
    r := r || ('El listado de ciclos del admin muestra el nombre y si está activo|Skin extra, sí, Dorso uno, sí|' ||
      (public.admin_list_legendary_cycles(1, 1) -> 'cycles' -> 0 -> 'extra' -> 'skin' ->> 'name') || ', ' || pg_temp.si((public.admin_list_legendary_cycles(1, 1) -> 'cycles' -> 0 -> 'extra' -> 'skin' ->> 'active')::boolean) || ', ' ||
      (public.admin_list_legendary_cycles(1, 1) -> 'cycles' -> 0 -> 'extra' -> 'back' ->> 'name') || ', ' || pg_temp.si((public.admin_list_legendary_cycles(1, 1) -> 'cycles' -> 0 -> 'extra' -> 'back' ->> 'active')::boolean));
    r := r || ('admin_list_cosmetics dice de qué legendaria es extra|1|' || (select jsonb_array_length(e -> 'extra_of') from jsonb_array_elements(public.admin_list_cosmetics() -> 'cosmetics') e where e ->> 'id' = v_ex_skin::text));
    -- Antes de comprar nada del extra se ve.
    txt := pg_temp.como(v_b, 'public.get_shop()')::text || pg_temp.como(v_b, 'public.get_my_legendary()')::text || pg_temp.mis(v_b)::text;
    r := r || ('Antes de comprar, get_shop, get_my_legendary y get_my_cosmetics no muestran ni un archivo del extra ni su nombre|no, no, no, no|' || pg_temp.si(position(v_y1 in txt) > 0) || ', ' || pg_temp.si(position(v_y2 in txt) > 0) || ', ' || pg_temp.si(position(v_y3 in txt) > 0) || ', ' || pg_temp.si(position('Skin extra' in txt) > 0));
    r := r || ('get_my_legendary dice extra null antes de comprar|null|' || jsonb_typeof(pg_temp.como(v_b, 'public.get_my_legendary()') -> 'extra'));
    r := r || ('B no puede leer el extra por consulta directa|permission denied for table shop_item_bonuses, permission denied for table cosmetics|' || pg_temp.err_stmt(v_b, 'select * from public.shop_item_bonuses') || ', ' || pg_temp.err_stmt(v_b, 'select * from public.cosmetics'));
    -- Lo que no se puede elegir.
    r := r || ('Un id que no existe se rechaza|Ese cosmético no existe.|' || pg_temp.err_servicio('public.admin_set_legendary_extra(''' || v_it_l1 || ''', gen_random_uuid(), null)'));
    r := r || ('Un dorso en el lugar de la skin se rechaza|Ese cosmético no es una skin.|' || pg_temp.err_servicio('public.admin_set_legendary_extra(''' || v_it_l1 || ''', ''' || v_bk1 || ''', null)'));
    r := r || ('Una skin en el lugar del dorso se rechaza|Ese cosmético no es un dorso.|' || pg_temp.err_servicio('public.admin_set_legendary_extra(''' || v_it_l1 || ''', null, ''' || v_sk1 || ''')'));
    r := r || ('Un artículo que no es legendaria se rechaza|Esa no es la legendaria de un ciclo.|' || pg_temp.err_servicio('public.admin_set_legendary_extra(''' || v_it_sk3 || ''', null, null)'));
    r := r || ('Un error al elegir no cambia lo que había|2|' || (select count(*) from public.shop_item_bonuses where item_id = v_it_l1));
    -- Cambiar el extra antes de comprar: el cosmético que se quita no se borra.
    j := public.admin_set_legendary_extra(v_it_l1, null, v_bk1);
    r := r || ('Quitar la skin del extra la desenlaza y NO la borra|null, sí, 1|' || coalesce(j ->> 'skin', 'null') || ', ' || pg_temp.si(exists (select 1 from public.cosmetics where id = v_ex_skin)) || ', ' || (select count(*) from public.shop_item_bonuses where item_id = v_it_l1));
    j := public.admin_set_legendary_extra(v_it_l1, v_ex_skin, v_bk1);
    r := r || ('Volver a elegirla la enlaza otra vez|2|' || (select count(*) from public.shop_item_bonuses where item_id = v_it_l1));
    -- La compra de A: ya tenía el dorso (lo compró en la tienda), así que solo recibe la skin.
    v_antes := pg_temp.saldo(v_a);
    j := pg_temp.comprar(v_a, v_it_l1);
    r := r || ('A compra la legendaria: recibe la carta, el cobro es uno y solo se avisa la skin (el dorso ya lo tenía)|sí, 500, 1, skin|' || pg_temp.si((j -> 'delivery' -> 'card') is not null) || ', ' || (v_antes - pg_temp.saldo(v_a)) || ', ' || jsonb_array_length(j -> 'delivery' -> 'extras') || ', ' || (j -> 'delivery' -> 'extras' -> 0 ->> 'kind'));
    r := r || ('La respuesta dice «Además recibiste»: tipo, nombre y vista previa|Skin extra, sí|' || (j -> 'delivery' -> 'extras' -> 0 ->> 'name') || ', ' || pg_temp.si((j -> 'delivery' -> 'extras' -> 0 ->> 'preview_url') is not null));
    r := r || ('A tiene la skin con origen legendary y el dorso sigue siendo el de la tienda|legendary, shop|' || (select source from public.user_cosmetics where user_id = v_a and cosmetic_id = v_ex_skin) || ', ' || (select source from public.user_cosmetics where user_id = v_a and cosmetic_id = v_bk1));
    r := r || ('Ya se ve en Ajustes del jugador (get_my_cosmetics)|sí|' || pg_temp.si(exists (select 1 from jsonb_array_elements(pg_temp.mis(v_a) -> 'owned') o where o ->> 'id' = v_ex_skin::text)));
    v_antes := pg_temp.saldo(v_a);
    r := r || ('Comprarla de nuevo se rechaza, no cobra y no duplica nada|ya_la_compraste, 0, 1|' || (pg_temp.comprar(v_a, v_it_l1) ->> '__error') || ', ' || (v_antes - pg_temp.saldo(v_a)) || ', ' || (select count(*) from public.user_cosmetics where user_id = v_a and cosmetic_id = v_ex_skin));
    -- Desde 2.26 el extra se puede cambiar SIEMPRE, también con compras; quien ya compró no recibe nada nuevo.
    j := public.admin_set_legendary_extra(v_it_l1, null, null);
    r := r || ('Con compras, el extra SÍ se puede quitar (ya no se bloquea)|sin error, 0|' || pg_temp.err_servicio('public.admin_set_legendary_extra(''' || v_it_l1 || ''', null, null)') || ', ' || (select count(*) from public.shop_item_bonuses where item_id = v_it_l1));
    r := r || ('…y quien ya compró (A) conserva lo que recibió y no recibe nada más|1|' || (select count(*) from public.user_cosmetics where user_id = v_a and cosmetic_id = v_ex_skin));
    j := public.admin_set_legendary_extra(v_it_l1, v_ex_skin, v_bk1);
    r := r || ('Con compras también se puede volver a elegir el extra|2|' || (select count(*) from public.shop_item_bonuses where item_id = v_it_l1));
    r := r || ('Elegir el mismo extra con compras no entrega nada a A (la entrega es al comprar)|1, 1|' || (select count(*) from public.user_cosmetics where user_id = v_a and cosmetic_id = v_ex_skin) || ', ' || (select count(*) from public.user_cosmetics where user_id = v_a and cosmetic_id = v_bk1));
    r := r || ('El listado dice que el ciclo ya tiene compras (locked, solo informativo)|true|' || (public.admin_list_legendary_cycles(1, 1) -> 'cycles' -> 0 -> 'extra' ->> 'locked'));
    -- Un cosmético que es extra ya se puede editar y ponerle precio (cualquiera puede serlo).
    r := r || ('Editar un cosmético que es extra de un ciclo con compras ya no se rechaza|sin error|' || pg_temp.err_servicio('public.admin_upsert_cosmetic(''' || v_ex_skin || ''', ''skin'', ''Skin extra'', null, ''' || v_y1 || ''', ''' || v_y2 || ''', null, null, true, null, null, null, null, 0)'));
    r := r || ('…y ponerle precio tampoco|sin error|' || pg_temp.err_servicio('public.admin_upsert_cosmetic(''' || v_ex_skin || ''', ''skin'', ''Skin extra'', null, ''' || v_y1 || ''', ''' || v_y2 || ''', null, null, true, 700, null, null, null, 0)'));
    j := pg_temp.comprar(v_b, v_it_l1);
    r := r || ('B no tenía ninguno: recibe la carta y los 2 extras|sí, 2|' || pg_temp.si((j -> 'delivery' -> 'card') is not null) || ', ' || jsonb_array_length(j -> 'delivery' -> 'extras'));
    -- Ciclo 2: el extra elegido está apagado y el dorso lo tiene B por un premio; D compra y no recibe error.
    perform public.grant_coins(v_d, 5000, 'admin_gift', 'prueba', 'd', 'cos-d');
    j := public.admin_set_legendary_extra(v_it_l2, v_e3s, v_bk2);
    r := r || ('Elegir un cosmético apagado se permite y el listado lo marca como apagado|no|' || pg_temp.si((public.admin_list_legendary_cycles(2, 1) -> 'cycles' -> 0 -> 'extra' -> 'skin' ->> 'active')::boolean));
    perform pg_temp.fecha(date '2027-02-05');
    j2 := pg_temp.comprar(v_d, v_it_l2);
    r := r || ('Al comprar, el cosmético apagado se omite sin error y se entrega el otro|sí, 1, back, no|' || pg_temp.si((j2 -> 'delivery' -> 'card') is not null) || ', ' || jsonb_array_length(j2 -> 'delivery' -> 'extras') || ', ' || (j2 -> 'delivery' -> 'extras' -> 0 ->> 'kind') || ', ' || pg_temp.si(pg_temp.tiene(v_d, v_e3s)));
    -- Ciclo 3: elegir y quitar; los cosméticos siguen existiendo.
    perform pg_temp.fecha(date '2027-03-05');
    j := public.admin_set_legendary_extra(v_it_l3, v_e3s, v_ex_back);
    j2 := public.admin_clear_legendary_extra(v_it_l3);
    r := r || ('Quitar el extra sin compras desenlaza todo y no borra ningún cosmético|0, sí, sí|' || (select count(*) from public.shop_item_bonuses where item_id = v_it_l3) || ', ' || pg_temp.si(exists (select 1 from public.cosmetics where id = v_e3s)) || ', ' || pg_temp.si(exists (select 1 from public.cosmetics where id = v_ex_back)));
    j2 := pg_temp.comprar(v_a, v_it_l3);
    r := r || ('Un ciclo sin extra entrega la carta y una lista de extras vacía|sí, 0|' || pg_temp.si((j2 -> 'delivery' -> 'card') is not null) || ', ' || coalesce(jsonb_array_length(j2 -> 'delivery' -> 'extras'), -1));
    r := r || ('Sin extra, legendary_extra_json del ciclo es null|null|' || coalesce(public.legendary_extra_json(v_it_l3)::text, 'null'));

    -- ===== 7. Borrar =====
    -- El cosmético con compras: se borra de todos y su artículo queda apagado.
    r := r || ('B tiene la skin en venta antes de borrarla|sí|' || pg_temp.si(pg_temp.tiene(v_b, v_pre)));
    j := public.admin_delete_cosmetic(v_pre);
    r := r || ('Borrar dice a cuántos jugadores se les quita y qué pasó con el artículo|1, deactivated|' || (j ->> 'players') || ', ' || (j ->> 'item'));
    r := r || ('Se quita de todos los jugadores|0, 0|' || (select count(*) from public.cosmetics where id = v_pre) || ', ' || (select count(*) from public.user_cosmetics where cosmetic_id = v_pre));
    r := r || ('El artículo con compras se conserva, apagado (historial)|1, no, 1|' || (select count(*) from public.shop_items where id = v_it_sk1) || ', ' || pg_temp.si((select active from public.shop_items where id = v_it_sk1)) || ', ' || (select count(*) from public.shop_purchases where item_id = v_it_sk1));
    update public.shop_items set active = true where id = v_it_sk1;
    r := r || ('get_shop ignora un artículo cuyo cosmético ya no existe, aunque esté activo|no|' || pg_temp.si(pg_temp.en_tienda(v_a, v_it_sk1) is not null));
    r := r || ('…y comprarlo se rechaza sin cobrar|Ese artículo no está disponible., 0|' || (pg_temp.comprar(v_a, v_it_sk1) ->> '__error') || ', ' || (select count(*) from public.shop_purchases where user_id = v_a and item_id = v_it_sk1));
    -- Sin compras: el artículo se borra.
    j := pg_temp.crear('back', 'Dorso para borrar', null, null, pg_temp.url(), true, 100, null);
    v_pre := pg_temp.id_de(j);
    v_it_l1 := pg_temp.item_de(v_pre);
    perform pg_temp.comprar(v_a, v_it_l1);
    perform pg_temp.equipar(v_a, null, v_pre);
    r := r || ('A compró y equipó el dorso para borrar|sí, Dorso para borrar|' || pg_temp.si(pg_temp.tiene(v_a, v_pre)) || ', ' || (pg_temp.mis(v_a) -> 'equipped' -> 'back' ->> 'name'));
    j := public.admin_delete_cosmetic(v_pre);
    r := r || ('Borrar un dorso con compras: 1 jugador, artículo apagado|1, deactivated|' || (j ->> 'players') || ', ' || (j ->> 'item'));
    r := r || ('El jugador que lo tenía equipado vuelve a Base sin error|null, null|' || coalesce(pg_temp.mis(v_a) -> 'equipped' ->> 'back', 'null') || ', ' || coalesce((select back_id::text from public.user_equipped_cosmetics where user_id = v_a), 'null'));
    j := pg_temp.crear('back', 'Dorso sin compras', null, null, pg_temp.url(), true, 100, null);
    v_pre := pg_temp.id_de(j);
    j := public.admin_delete_cosmetic(v_pre);
    r := r || ('Borrar un cosmético en venta sin compras borra también su artículo|0, deleted, 0|' || (j ->> 'players') || ', ' || (j ->> 'item') || ', ' || (select count(*) from public.shop_items where ref_id = v_pre));
    j := pg_temp.crear('skin', 'Premio sin dueño', pg_temp.url(), null, null, true, null, null);
    j := public.admin_delete_cosmetic(pg_temp.id_de(j));
    r := r || ('Borrar un premio sin artículo ni dueños|0, none|' || (j ->> 'players') || ', ' || (j ->> 'item'));
    r := r || ('Borrar un cosmético que no existe se rechaza|Ese cosmético no existe.|' || pg_temp.err_servicio('public.admin_delete_cosmetic(gen_random_uuid())'));
    -- Un extra borrado se quita de los jugadores y del ciclo.
    j := public.admin_delete_cosmetic(v_ex_skin);
    r := r || ('Borrar la skin elegida como extra (con compras): la pierden los 2 jugadores y se desenlaza del ciclo|2, 0, 0|' || (j ->> 'players') || ', ' || (select count(*) from public.user_cosmetics where cosmetic_id = v_ex_skin) || ', ' || (select count(*) from public.shop_item_bonuses where cosmetic_id = v_ex_skin));
    r := r || ('admin_set_cosmetic_active de un cosmético que no existe se rechaza|Ese cosmético no existe.|' || pg_temp.err_servicio('public.admin_set_cosmetic_active(gen_random_uuid(), true)'));
    -- Borrar la cuenta quita sus cosméticos y lo equipado (ON DELETE CASCADE).
    perform pg_temp.equipar(v_d, v_sk2, null);
    r := r || ('D tiene cosméticos y algo equipado|sí, 1|' || pg_temp.si(exists (select 1 from public.user_cosmetics where user_id = v_d)) || ', ' || (select count(*) from public.user_equipped_cosmetics where user_id = v_d));
    delete from auth.users where id = v_d;
    r := r || ('Al borrar la cuenta se van sus cosméticos y su equipamiento|0, 0|' || (select count(*) from public.user_cosmetics where user_id = v_d) || ', ' || (select count(*) from public.user_equipped_cosmetics where user_id = v_d));

    -- Deshace TODO lo de arriba (rollback interno a propósito).
    raise exception 'DESHACER_PRUEBA';
  exception
    when others then
      if sqlerrm <> 'DESHACER_PRUEBA' then
        raise;  -- un error de verdad: se muestra tal cual
      end if;
  end;

  -- ===== 8. No quedó nada =====
  r := r || ('Sin datos: cuentas de prueba que quedaron|0|' || (select count(*) from auth.users where email like 'cos-%@prueba.local'));
  r := r || ('Sin datos: expansiones y cartas de prueba|0, 0|' || (select count(*) from public.card_sets where slug = 'cos-' || v_s) || ', ' || (select count(*) from public.cards where slug like 'cs-' || v_s || '%'));
  r := r || ('Sin datos: cosméticos que quedaron|' || v_cos_antes || '|' || (select count(*) from public.cosmetics));
  r := r || ('Sin datos: filas de user_cosmetics, equipado y enlaces de extras de las cuentas de prueba|0, 0|' || (select count(*) from public.user_cosmetics where user_id in (v_a, v_b, v_d)) || ', ' || (select count(*) from public.user_equipped_cosmetics where user_id in (v_a, v_b, v_d)));
  r := r || ('El reloj y los ajustes quedaron como estaban|' || v_clock_antes || ', ' || v_start_antes || '|' ||
    (select allow_test_clock::text || '/' || test_clock_offset_minutes::text || ', ' || legendary_cycle_start::text from public.game_settings where id = true));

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

create or replace function pg_temp.sin_sesion(p_sql text)
returns text
language plpgsql
as $$
declare
  v jsonb;
begin
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claims', '', true);
  begin
    execute 'set local role authenticated';
    execute 'select to_jsonb(' || p_sql || ')' into v;
    execute 'reset role';
    return 'sin error';
  exception when others then
    execute 'reset role';
    return sqlerrm;
  end;
end;
$$;

-- Ayudas que se usan arriba (definidas aquí porque las funciones de pg_temp se resuelven al ejecutar).
create or replace function pg_temp.restr(p_sql text)
returns text
language plpgsql
as $$
begin
  execute p_sql;
  return 'sin error';
exception when others then
  return coalesce(substring(sqlerrm from 'constraint "([^"]+)"'), sqlerrm);
end;
$$;

select * from pg_temp.prueba_cosmeticos();
