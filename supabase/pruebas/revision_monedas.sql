-- ============================================================================
-- REVISIÓN DE 2.3 (monedas, inventario y reloj) -- SOLO LECTURA.
-- Un solo SELECT: no crea, cambia ni borra nada (ni siquiera funciones
-- temporales). Se puede correr tal cual en PRODUCCIÓN y en PRUEBAS.
--
-- Devuelve una tabla (n, sección, revisión, esperado, obtenido, resultado):
--   OK / FALLA  una comprobación con valor esperado
--   INFO        un dato para mirar (no es una falla)
--
-- Secciones:
--   1. Permisos   quién puede ejecutar cada función y qué ven los jugadores en
--                 las tablas nuevas (anon, authenticated, PUBLIC y service_role).
--   2. Integridad search_path fijo, SECURITY DEFINER, bloqueo de fila (FOR UPDATE),
--                 idempotencia, CHECK de saldo y cantidades, ON DELETE, datos iniciales.
--   3. Consistencia  el saldo de cada billetera contra la suma de su libro, y las
--                 cantidades de objetos contra su historial.
--   4. Huella     la huella del esquema (la misma consulta de supabase/huella-esquema.sql)
--                 contra la esperada DESPUÉS de 20261007000000_coins_review_fixes.
--                 Si esa migración todavía no está en la base, las filas de la huella de
--                 funciones y del TOTAL fallan, y las dos filas «ya aplicado» también:
--                 es lo esperado.
-- ============================================================================

with
fn as (
  select p.oid, p.proname, p.prosecdef, p.proconfig, p.proacl, p.proowner,
         pg_get_functiondef(p.oid) as def
  from pg_proc p
  where p.pronamespace = 'public'::regnamespace
    and p.proname = any (array[
      'grant_coins', 'spend_coins', 'grant_item', 'consume_item',
      'admin_adjust_coins', 'admin_get_user_wallet', 'admin_grant_item',
      'get_my_wallet', 'get_my_coin_history',
      'game_day', 'game_week_start', 'next_game_day_start'])
),
internas as (
  select * from fn
  where proname in ('grant_coins', 'spend_coins', 'grant_item', 'consume_item',
                    'admin_adjust_coins', 'admin_get_user_wallet', 'admin_grant_item')
),
jugador as (
  select * from fn where proname in ('get_my_wallet', 'get_my_coin_history')
),
tiempo as (
  select * from fn where proname in ('game_day', 'game_week_start', 'next_game_day_start')
),
tablas as (
  select unnest(array['coin_reasons', 'coin_ledger', 'user_wallets', 'item_catalog', 'user_items', 'item_ledger']) as t
),
solo_lectura as (
  select unnest(array['user_wallets', 'user_items', 'coin_reasons', 'item_catalog']) as t
),
sin_acceso as (
  select unnest(array['coin_ledger', 'item_ledger']) as t
),
partes as (
  select '1 columnas' as parte,
         count(*) as elementos,
         coalesce(md5(string_agg(
           table_name || '.' || column_name || ':' || data_type || ':' || is_nullable || ':' || coalesce(column_default, ''),
           E'\n' order by table_name, column_name)), md5('')) as huella
  from information_schema.columns
  where table_schema = 'public'

  union all
  select '2 restricciones', count(*),
         coalesce(md5(string_agg(
           c.conrelid::regclass::text || '.' || c.conname || ':' || pg_get_constraintdef(c.oid),
           E'\n' order by c.conrelid::regclass::text, c.conname)), md5(''))
  from pg_constraint c
  join pg_namespace n on n.oid = c.connamespace
  where n.nspname = 'public'

  union all
  select '3 índices', count(*),
         coalesce(md5(string_agg(indexdef, E'\n' order by tablename, indexname)), md5(''))
  from pg_indexes
  where schemaname = 'public'

  union all
  select '4 funciones', count(*),
         coalesce(md5(string_agg(
           p.proname || '(' || pg_get_function_identity_arguments(p.oid) || '):' || md5(pg_get_functiondef(p.oid)),
           E'\n' order by p.proname, pg_get_function_identity_arguments(p.oid))), md5(''))
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.prokind = 'f'

  union all
  select '5 triggers', count(*),
         coalesce(md5(string_agg(pg_get_triggerdef(t.oid), E'\n' order by t.tgrelid::regclass::text, t.tgname)), md5(''))
  from pg_trigger t
  join pg_class c on c.oid = t.tgrelid
  join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public' and not t.tgisinternal

  union all
  select '6 políticas RLS', count(*),
         coalesce(md5(string_agg(
           tablename || '.' || policyname || ':' || cmd || ':' || array_to_string(roles, ',') || ':' ||
           coalesce(qual, '') || ':' || coalesce(with_check, ''),
           E'\n' order by tablename, policyname)), md5(''))
  from pg_policies
  where schemaname = 'public'

  union all
  select '7 RLS activado por tabla', count(*),
         coalesce(md5(string_agg(c.relname || ':' || c.relrowsecurity::text, E'\n' order by c.relname)), md5(''))
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public' and c.relkind = 'r'

  union all
  select '8 permisos de tablas', count(*),
         coalesce(md5(string_agg(
           table_name || ':' || grantee || ':' || privilege_type,
           E'\n' order by table_name, grantee, privilege_type)), md5(''))
  from information_schema.role_table_grants
  where table_schema = 'public' and grantee in ('anon', 'authenticated', 'service_role')

  union all
  select '9 permisos de funciones', count(*),
         coalesce(md5(string_agg(
           routine_name || ':' || grantee,
           E'\n' order by routine_name, grantee)), md5(''))
  from information_schema.routine_privileges
  where routine_schema = 'public' and grantee in ('anon', 'authenticated', 'service_role')
),
huella_pruebas (parte, elementos, huella) as (
  values
    ('1 columnas', 221, 'c69b3748fb51f34da2ff4fbef0644e27'),
    ('2 restricciones', 135, 'e5134d7a61d9b21f8d8f620f43081fbb'),
    ('3 índices', 70, '6e8cea021436442d3917df2cebed293e'),
    ('4 funciones', 57, 'e4739bb1b30f80f2192b995226a004c0'),
    ('5 triggers', 2, 'd263b8b5a5a083f4175c36126c09a189'),
    ('6 políticas RLS', 27, '6f9cc735fc5ee0703bd8f455200b59d0'),
    ('7 RLS activado por tabla', 31, 'ba9a20c182a7ac22e3dc246c4cea9034'),
    ('8 permisos de tablas', 460, '7fd16a19bbbfbc5ed11611ac20b4f59a'),
    ('9 permisos de funciones', 85, '66efbc733a4416de0ef78a55a4276440')
),
filas (ord, seccion, revision, esperado, obtenido) as (

  -- ================= 1. PERMISOS =================
  select 110, '1 Permisos', f.proname || ': ¿anon o authenticated la pueden ejecutar?', 'no',
         case when has_function_privilege('anon', f.oid, 'execute')
                or has_function_privilege('authenticated', f.oid, 'execute') then 'sí' else 'no' end
  from internas f

  union all
  select 111, '1 Permisos', f.proname || ': ¿PUBLIC tiene EXECUTE?', 'no',
         case when exists (
           select 1 from aclexplode(coalesce(f.proacl, acldefault('f', f.proowner))) a
           where a.grantee = 0 and a.privilege_type = 'EXECUTE') then 'sí' else 'no' end
  from fn f

  union all
  select 112, '1 Permisos', f.proname || ': ¿service_role la puede ejecutar?', 'sí',
         case when has_function_privilege('service_role', f.oid, 'execute') then 'sí' else 'no' end
  from fn f

  union all
  select 113, '1 Permisos', f.proname || ': ¿authenticated la puede ejecutar?', 'sí',
         case when has_function_privilege('authenticated', f.oid, 'execute') then 'sí' else 'no' end
  from jugador f

  union all
  select 114, '1 Permisos', f.proname || ': ¿anon la puede ejecutar?', 'no',
         case when has_function_privilege('anon', f.oid, 'execute') then 'sí' else 'no' end
  from jugador f

  union all
  select 115, '1 Permisos', f.proname || ' (día y semana): authenticated sí, anon no', 'sí / no',
         case when has_function_privilege('authenticated', f.oid, 'execute') then 'sí' else 'no' end || ' / ' ||
         case when has_function_privilege('anon', f.oid, 'execute') then 'sí' else 'no' end
  from tiempo f

  union all
  select 120, '1 Permisos', t.t || ': ¿RLS activado?', 'sí',
         case when (select relrowsecurity from pg_class where oid = ('public.' || t.t)::regclass) then 'sí' else 'no' end
  from tablas t

  union all
  select 121, '1 Permisos', t.t || ': ¿anon tiene algún permiso?', 'no',
         case when has_table_privilege('anon', 'public.' || t.t, 'select,insert,update,delete,truncate,references,trigger')
              then 'sí' else 'no' end
  from tablas t

  union all
  select 122, '1 Permisos', t.t || ': qué puede hacer authenticated', 'solo leer',
         case
           when has_table_privilege('authenticated', 'public.' || t.t, 'insert,update,delete,truncate,references,trigger')
             then 'puede escribir'
           when has_table_privilege('authenticated', 'public.' || t.t, 'select') then 'solo leer'
           else 'nada'
         end
  from solo_lectura t

  union all
  select 123, '1 Permisos', t.t || ': qué puede hacer authenticated', 'nada',
         case
           when has_table_privilege('authenticated', 'public.' || t.t, 'select,insert,update,delete,truncate,references,trigger')
             then 'tiene acceso'
           else 'nada'
         end
  from sin_acceso t

  union all
  select 124, '1 Permisos', 'service_role tiene todo en ' || t.t, 'sí',
         case when has_table_privilege('service_role', 'public.' || t.t, 'select,insert,update,delete') then 'sí' else 'no' end
  from tablas t

  union all
  select 125, '1 Permisos', 'Políticas de ' || t.t, case when t.t in ('coin_ledger', 'item_ledger') then '0' else '1' end,
         (select count(*) from pg_policies p where p.schemaname = 'public' and p.tablename = t.t)::text
  from tablas t

  union all
  select 126, '1 Permisos', t.t || ': la política limita a las filas propias (auth.uid())', 'sí',
         case when exists (select 1 from pg_policies p
                           where p.schemaname = 'public' and p.tablename = t.t and position('auth.uid()' in coalesce(p.qual, '')) > 0)
              then 'sí' else 'no' end
  from (select unnest(array['user_wallets', 'user_items']) as t) t

  union all
  select 127, '1 Permisos', 'Storage: políticas del bucket currency (debe haber solo la de lectura)', 'SELECT',
         coalesce((select string_agg(distinct p.cmd, ',' order by p.cmd) from pg_policies p
                   where p.schemaname = 'storage' and p.tablename = 'objects'
                     and (coalesce(p.qual, '') like '%currency%' or coalesce(p.with_check, '') like '%currency%')), 'ninguna')

  union all
  select 128, '1 Permisos', 'Storage: el bucket currency es público y limita el tipo y el peso', 'público · 512 KB · 3 tipos',
         coalesce((select case when b.public then 'público' else 'privado' end || ' · ' ||
                          coalesce((b.file_size_limit / 1024)::text || ' KB', 'sin límite') || ' · ' ||
                          coalesce(cardinality(b.allowed_mime_types)::text, '0') || ' tipos'
                   from storage.buckets b where b.id = 'currency'), 'no existe')

  -- ================= 2. INTEGRIDAD =================
  union all
  select 210, '2 Integridad', f.proname || ': SECURITY DEFINER con search_path fijo', 'sí',
         case when f.prosecdef and exists (select 1 from unnest(coalesce(f.proconfig, '{}'::text[])) c where c like 'search_path=%')
              then 'sí' else 'no' end
  from fn f

  union all
  select 211, '2 Integridad', f.proname || ': bloquea la fila (FOR UPDATE)', 'sí',
         case when position('for update' in lower(f.def)) > 0 then 'sí' else 'no' end
  from fn f where f.proname in ('grant_coins', 'spend_coins', 'grant_item', 'consume_item')

  union all
  select 212, '2 Integridad', f.proname || ': el bloqueo va ANTES de revisar el saldo o el máximo', 'sí',
         case when position('for update' in lower(f.def)) > 0
               and position('for update' in lower(f.def)) < position(
                 case f.proname when 'spend_coins' then 'saldo_insuficiente'
                                when 'consume_item' then 'item_insuficiente'
                                when 'grant_item' then 'limite_alcanzado'
                                else 'insert into public.coin_ledger' end in lower(f.def))
              then 'sí' else 'no' end
  from fn f where f.proname in ('grant_coins', 'spend_coins', 'grant_item', 'consume_item')

  union all
  select 213, '2 Integridad', f.proname || ': revisa la idem_key', 'sí',
         case when position('idem_key' in lower(f.def)) > 0 then 'sí' else 'no' end
  from fn f where f.proname in ('grant_coins', 'spend_coins', 'grant_item')

  union all
  select 214, '2 Integridad', f.proname || ': la hora usa game_now(), no now()', 'sí',
         case when f.def ~* '\mnow\(\)' then 'usa now()' else 'sí' end
  from fn f where f.proname in ('grant_coins', 'spend_coins', 'game_day', 'next_game_day_start', 'grant_item')

  union all
  select 215, '2 Integridad', 'get_my_coin_history: pide límite + 1 (ya no cuenta todo el libro)', 'sí',
         case when position('v_limit + 1' in f.def) > 0
               and position('count(*) from public.coin_ledger' in lower(f.def)) = 0 then 'sí' else 'no' end
  from fn f where f.proname = 'get_my_coin_history'

  union all
  select 216, '2 Integridad', 'admin_adjust_coins: revisa el rango extremo (monto_invalido)', 'sí',
         case when position('abs(p_amount::bigint)' in f.def) > 0 then 'sí' else 'no' end
  from fn f where f.proname = 'admin_adjust_coins'

  union all
  select 220, '2 Integridad', 'CHECK ' || x.nombre, 'sí',
         case when exists (select 1 from pg_constraint c
                           where c.conrelid = ('public.' || x.tabla)::regclass and c.contype = 'c'
                             and replace(pg_get_constraintdef(c.oid), ' ', '') like '%' || x.patron || '%') then 'sí' else 'no' end
  from (values
    ('user_wallets', 'el saldo no puede ser negativo', 'balance>=0'),
    ('user_items', 'la cantidad no puede ser negativa', 'quantity>=0'),
    ('coin_ledger', 'el monto nunca es 0', 'amount<>0'),
    ('item_ledger', 'el cambio de un objeto nunca es 0', 'delta<>0'),
    ('item_catalog', 'el máximo es positivo o no hay máximo', 'max_quantity>0')
  ) as x (tabla, nombre, patron)

  union all
  select 221, '2 Integridad', 'Índice único parcial de idem_key en ' || x.tabla, 'sí',
         case when exists (select 1 from pg_indexes i
                           where i.schemaname = 'public' and i.tablename = x.tabla
                             and i.indexdef ilike '%unique index%' and i.indexdef ilike '%idem_key is not null%')
              then 'sí' else 'no' end
  from (values ('coin_ledger'), ('item_ledger')) as x (tabla)

  union all
  select 230, '2 Integridad', 'ON DELETE de las llaves a usuarios en ' || t.t || ' (sin CASCADE ni SET NULL)', '0',
         (select count(*) from pg_constraint c
          where c.contype = 'f' and c.conrelid = ('public.' || t.t)::regclass
            and c.confrelid in ('auth.users'::regclass, 'public.profiles'::regclass)
            and c.confdeltype not in ('c', 'n'))::text
  from tablas t

  union all
  select 231, '2 Integridad', 'ON DELETE de las demás llaves (a catálogos): regla de cada una', '(informativo)',
         coalesce((select string_agg(c.conrelid::regclass::text || '.' || a.attname || '=' ||
                     case c.confdeltype when 'a' then 'NO ACTION' when 'r' then 'RESTRICT' when 'c' then 'CASCADE'
                                        when 'n' then 'SET NULL' else 'SET DEFAULT' end, ', ' order by a.attname)
                   from pg_constraint c
                   join pg_attribute a on a.attrelid = c.conrelid and a.attnum = any (c.conkey)
                   where c.contype = 'f' and c.conrelid in (select ('public.' || t)::regclass from tablas)
                     and c.confrelid not in ('auth.users'::regclass, 'public.profiles'::regclass)), 'ninguna')

  union all
  select 240, '2 Integridad', 'Motivos iniciales (9) y objetos iniciales (2)', '9 y 2',
         (select count(*) from public.coin_reasons)::text || ' y ' || (select count(*) from public.item_catalog where item_key in ('shield', 'forge_token'))::text

  union all
  select 241, '2 Integridad', 'Máximos del catálogo: forja extra 3, escudo 2', 'forge_token=3, shield=2',
         coalesce((select string_agg(item_key || '=' || coalesce(max_quantity::text, 'sin máximo'), ', ' order by item_key)
                   from public.item_catalog where item_key in ('shield', 'forge_token')), 'vacío')

  -- ================= 3. CONSISTENCIA =================
  union all
  select 310, '3 Consistencia', 'Billeteras cuyo saldo NO coincide con la suma de su libro', '0',
         (select count(*) from public.user_wallets w
          where w.balance <> coalesce((select sum(l.amount) from public.coin_ledger l where l.user_id = w.user_id), 0))::text

  union all
  select 311, '3 Consistencia', 'Jugadores con movimientos pero sin billetera', '0',
         (select count(distinct l.user_id) from public.coin_ledger l
          where not exists (select 1 from public.user_wallets w where w.user_id = l.user_id))::text

  union all
  select 312, '3 Consistencia', 'Billeteras con saldo negativo', '0',
         (select count(*) from public.user_wallets where balance < 0)::text

  union all
  select 313, '3 Consistencia', 'Total de saldos contra total de movimientos', 'iguales',
         case when coalesce((select sum(balance) from public.user_wallets), 0)
                 = coalesce((select sum(amount) from public.coin_ledger), 0) then 'iguales' else 'distintos' end

  union all
  select 314, '3 Consistencia', 'user_items cuya cantidad NO coincide con la suma de su item_ledger', '0',
         (select count(*) from public.user_items ui
          where ui.quantity <> coalesce((select sum(il.delta) from public.item_ledger il
                                         where il.user_id = ui.user_id and il.item_key = ui.item_key), 0))::text

  union all
  select 315, '3 Consistencia', 'Movimientos de objetos de alguien sin fila en user_items', '0',
         (select count(*) from (select distinct il.user_id, il.item_key from public.item_ledger il) x
          where not exists (select 1 from public.user_items ui where ui.user_id = x.user_id and ui.item_key = x.item_key))::text

  union all
  select 316, '3 Consistencia', 'Objetos por encima del máximo del catálogo', '0',
         (select count(*) from public.user_items ui join public.item_catalog c using (item_key)
          where c.max_quantity is not null and ui.quantity > c.max_quantity)::text

  union all
  select 317, '3 Consistencia', 'Movimientos con motivo que no existe en coin_reasons', '0',
         (select count(*) from public.coin_ledger l
          where not exists (select 1 from public.coin_reasons r where r.reason = l.reason))::text

  union all
  select 320, '3 Consistencia', 'Resumen: billeteras · movimientos · filas de objetos · movimientos de objetos', '(informativo)',
         (select count(*) from public.user_wallets)::text || ' · ' || (select count(*) from public.coin_ledger)::text || ' · ' ||
         (select count(*) from public.user_items)::text || ' · ' || (select count(*) from public.item_ledger)::text

  -- ================= 4. HUELLA =================
  union all
  select 410, '4 Huella', p.parte, h.elementos::text || ' · ' || h.huella, p.elementos::text || ' · ' || p.huella
  from partes p
  join huella_pruebas h on h.parte = p.parte

  union all
  select 411, '4 Huella', 'TOTAL', '1088 · ad810b866e175ea8687cb083affce944',
         (select sum(elementos)::text || ' · ' || md5(string_agg(huella, '' order by parte)) from partes)
)
select row_number() over (order by ord, seccion, revision)::int as n,
       seccion,
       revision,
       esperado,
       obtenido,
       case when esperado like '(%' then 'INFO'
            when esperado = obtenido then 'OK' else 'FALLA' end as resultado
from filas
order by ord, seccion, revision;
