-- ============================================================================
-- PRUEBA DE EQUIVALENCIA de redeem_code (refactor 1.2). NO DEJA NADA.
--
-- Cómo se usa (solo en PRUEBAS): se corre IGUAL antes y después de la
-- migración 20260926000000_extract_open_pack_for_user y se comparan los dos
-- reportes.
--   1. Cambia el correo de la cuenta de prueba (línea marcada abajo).
--   2. Pega el archivo completo en el SQL Editor y pulsa Run.
--   3. El reporte aparece como un "error" que empieza por REPORTE: es a
--      propósito. Ese error DESHACE TODO lo que el guion creó y canjeó. Copia
--      el texto completo.
--
-- Por qué sirve para comparar: crea su propio sobre y sus propios códigos (con
-- ids fijos), fija la semilla del azar (setseed) antes de cada canje, y como
-- todo se deshace, la segunda corrida parte exactamente del mismo estado. Con
-- la misma semilla deben salir las mismas cartas y el mismo resultado.
--
-- Qué revisa: forma del resultado (campos y tipos), filas que cambian en
-- user_cards (con la protección de mazos), contador del código, registro del
-- canje, carta variante y piel del sobre, un sobre real del catálogo, todos los
-- errores de siempre, y quién puede ejecutar cada función.
-- ============================================================================

do $equivalencia$
declare
  -- ------------ EDITA SOLO ESTA LÍNEA: la cuenta de prueba -----------------
  c_correo text := 'jugador-a@ejemplo.com';
  -- -------------------------------------------------------------------------
  c_set      constant uuid := 'f0000000-0000-0000-0000-00000000e001';
  c_pack     constant uuid := 'f0000000-0000-0000-0000-00000000e002';
  c_pack_vac constant uuid := 'f0000000-0000-0000-0000-00000000e003';
  c_base     constant uuid := 'f0000000-0000-0000-0000-00000000c001';
  c_comun    constant uuid := 'f0000000-0000-0000-0000-00000000c002';
  c_rara     constant uuid := 'f0000000-0000-0000-0000-00000000c003';
  c_variante constant uuid := 'f0000000-0000-0000-0000-00000000c004';
  c_mazo     constant uuid := 'f0000000-0000-0000-0000-00000000d001';
  v_uid uuid;
  v_real_pack uuid;
  v_real_nombre text;
  r text := '';
  v_caso record;

  -- Canjea un código con semilla fija y devuelve el bloque de reporte.
  -- (Se repite el mismo cuerpo para cada canje correcto.)
  v_antes jsonb;
  v_res jsonb;
  v_codigo text;
begin
  select id into v_uid from auth.users where lower(email) = lower(trim(c_correo));
  if v_uid is null then
    raise exception 'No existe la cuenta "%". Cambia el correo en la línea marcada.', c_correo;
  end if;

  -- ---------- datos de la prueba (todo se deshace al final) ----------
  insert into public.card_sets (id, name, slug) values (c_set, 'zz Equivalencia', 'zz-equivalencia');
  insert into public.cards (id, set_id, slug, name, rarity, sort_order) values
    (c_base,  c_set, 'zz-eq-base',  'zz Base',  'comun', 1),
    (c_comun, c_set, 'zz-eq-comun', 'zz Común', 'comun', 2),
    (c_rara,  c_set, 'zz-eq-rara',  'zz Rara',  'rara',  3);
  insert into public.cards (id, set_id, slug, name, rarity, sort_order, variant_of) values
    (c_variante, c_set, 'zz-eq-variante', 'zz Variante', 'legendaria', 4, c_base);
  -- La primera carta siempre es la legendaria (la variante); piel tornasolada.
  insert into public.pack_types (id, name, cards_count, rarity_weights, allowed_set_ids, guaranteed_rarity, skin) values
    (c_pack,     'zz Sobre equivalencia', 4, '{"comun":60,"rara":40}', array[c_set], 'legendaria', 'tornasolado'),
    (c_pack_vac, 'zz Sobre sin cartas',   2, '{"comun":100}',          '{}',         null,         'normal');
  -- Protección de mazos: la cuenta ya tiene 2 copias de la variante en un mazo.
  update public.profiles set trade_default = 'publicas', banned_until = null where id = v_uid;
  insert into public.user_cards (user_id, card_id, quantity, public_quantity) values (v_uid, c_variante, 2, 0);
  insert into public.decks (id, user_id, name) values (c_mazo, v_uid, 'zz Mazo equivalencia');
  insert into public.deck_cards (deck_id, card_id, quantity) values (c_mazo, c_variante, 2);

  insert into public.codes (code, pack_type_id, max_uses, one_per_user, is_active, expires_at) values
    ('ZZEQ-AAAA-0001', c_pack,     1, false, true,  null),
    ('ZZEQ-AAAA-0002', c_pack,     1, false, true,  now() - interval '1 day'),
    ('ZZEQ-AAAA-0003', c_pack,     5, true,  true,  null),
    ('ZZEQ-AAAA-0004', c_pack,     1, false, false, null),
    ('ZZEQ-AAAA-0005', c_pack_vac, 1, false, true,  null),
    ('ZZEQ-AAAA-0007', c_pack,     1, false, true,  null);

  select pt.id, pt.name into v_real_pack, v_real_nombre
  from public.pack_types pt
  where pt.id not in (c_pack, c_pack_vac)
    and exists (select 1 from public.cards c where c.is_active and c.set_id = any(pt.allowed_set_ids))
  order by pt.name, pt.id
  limit 1;
  if v_real_pack is not null then
    insert into public.codes (code, pack_type_id, max_uses) values ('ZZEQ-AAAA-0006', v_real_pack, 1);
  end if;

  -- Sesión simulada de la cuenta de prueba (auth.uid()).
  perform set_config('request.jwt.claim.sub', v_uid::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_uid, 'role', 'authenticated')::text, true);

  -- ---------- canjes correctos ----------
  for v_caso in
    select * from (values
      (1, 'A) Sobre de prueba (variante garantizada, piel tornasolada)', 'zzeq aaaa 0001', 'ZZEQ-AAAA-0001', 0.4242),
      (2, 'B) Código de un solo canje por jugador, primera vez',         'ZZEQ-AAAA-0003', 'ZZEQ-AAAA-0003', 0.1313),
      (3, 'C) Sobre REAL del catálogo',                                  'ZZEQ-AAAA-0006', 'ZZEQ-AAAA-0006', 0.7777)
    ) as t(n, titulo, escrito, codigo, semilla)
    order by n
  loop
    if v_caso.codigo = 'ZZEQ-AAAA-0006' and v_real_pack is null then
      r := r || E'\n\n== ' || v_caso.titulo || E': no hay ningún sobre real con cartas; se omite.';
      continue;
    end if;
    select coalesce(jsonb_object_agg(card_id, jsonb_build_array(quantity, public_quantity)), '{}')
      into v_antes from public.user_cards where user_id = v_uid;

    perform setseed(v_caso.semilla);
    v_res := public.redeem_code(v_caso.escrito);
    v_codigo := v_caso.codigo;

    r := r || E'\n\n== ' || v_caso.titulo
           || case when v_codigo = 'ZZEQ-AAAA-0006' then ' [' || v_real_nombre || ']' else '' end;
    r := r || E'\n  campos y tipos: ' || (
      select string_agg(k || ':' || jsonb_typeof(v_res -> k), ', ' order by k) from jsonb_object_keys(v_res) k);
    r := r || E'\n  campos y tipos de cada carta: ' || (
      select string_agg(k || ':' || tipos, ', ' order by k)
      from (
        select k, string_agg(distinct jsonb_typeof(e -> k), '/' order by jsonb_typeof(e -> k)) as tipos
        from jsonb_array_elements(v_res -> 'cards') e, jsonb_object_keys(e) k
        group by k
      ) x);
    r := r || E'\n  pack_type_name=' || coalesce(v_res ->> 'pack_type_name', 'null')
           || ' | skin=' || coalesce(v_res ->> 'skin', 'null')
           || ' | trade_default=' || coalesce(v_res ->> 'trade_default', 'null')
           || ' | cartas=' || jsonb_array_length(v_res -> 'cards');
    r := r || E'\n  cartas:\n    ' || (
      select string_agg(format('%s | %s | nueva=%s | cantidad=%s | es_variante=%s',
                               e ->> 'slug', e ->> 'rarity', e ->> 'is_new', e ->> 'quantity',
                               (e ->> 'variant_of') is not null), E'\n    ' order by ord)
      from jsonb_array_elements(v_res -> 'cards') with ordinality t(e, ord));
    r := r || E'\n  huella del resultado completo (sin redemption_id): ' || md5((v_res - 'redemption_id')::text);
    r := r || E'\n  user_cards que cambiaron:\n    ' || coalesce((
      select string_agg(format('%s: cantidad %s->%s, públicas %s->%s', c.slug,
                               coalesce(v_antes -> uc.card_id::text ->> 0, '0'), uc.quantity,
                               coalesce(v_antes -> uc.card_id::text ->> 1, 'sin fila'), uc.public_quantity),
                        E'\n    ' order by c.slug)
      from public.user_cards uc join public.cards c on c.id = uc.card_id
      where uc.user_id = v_uid
        and (v_antes -> uc.card_id::text) is distinct from jsonb_build_array(uc.quantity, uc.public_quantity)
    ), '(ninguna)');
    r := r || E'\n  código: ' || (
      select format('uses_count=%s de max_uses=%s', uses_count, max_uses) from public.codes where code = v_codigo);
    r := r || E'\n  registro del canje: ' || (
      select format('filas=%s | cards_awarded igual a resultado.cards=%s | id igual a redemption_id=%s | one_per_user=%s | del jugador=%s',
                    count(*), bool_and(rd.cards_awarded = v_res -> 'cards'),
                    bool_and(rd.id::text = v_res ->> 'redemption_id'), bool_and(rd.one_per_user), bool_and(rd.user_id = v_uid))
      from public.redemptions rd join public.codes cd on cd.id = rd.code_id where cd.code = v_codigo);
  end loop;

  -- ---------- errores de siempre ----------
  r := r || E'\n\n== ERRORES';
  for v_caso in
    select * from (values
      (1, 'código ya usado (sin usos)',                 'ZZEQ-AAAA-0001'),
      (2, 'código vencido',                             'ZZEQ-AAAA-0002'),
      (3, 'código inexistente',                         'ZZZZ-ZZZZ-ZZZZ'),
      (4, 'un solo canje por jugador, segunda vez',     'ZZEQ-AAAA-0003'),
      (5, 'código inactivo',                            'ZZEQ-AAAA-0004'),
      (6, 'sobre sin cartas (error del sorteo)',        'ZZEQ-AAAA-0005'),
      (7, 'código demasiado corto',                     'ABC'),
      (8, 'código vacío',                               '   ')
    ) as t(n, titulo, codigo)
    order by n
  loop
    begin
      perform public.redeem_code(v_caso.codigo);
      r := r || E'\n  ' || v_caso.titulo || ': SE EJECUTÓ (no debía)';
    exception when others then
      r := r || E'\n  ' || v_caso.titulo || ': ' || sqlerrm;
    end;
  end loop;

  -- Nada debe quedar a medias tras un error (el sobre sin cartas falla ya dentro del sorteo).
  r := r || E'\n  tras los errores -> ' || (
    select format('uses_count del sobre sin cartas=%s, canjes de ese código=%s',
                  cd.uses_count, (select count(*) from public.redemptions where code_id = cd.id))
    from public.codes cd where cd.code = 'ZZEQ-AAAA-0005');

  begin
    update public.profiles set banned_until = current_date + 2 where id = v_uid;
    perform public.redeem_code('ZZEQ-AAAA-0007');
    r := r || E'\n  cuenta baneada: SE EJECUTÓ (no debía)';
  exception when others then
    r := r || E'\n  cuenta baneada: ' || sqlerrm;
  end;

  begin
    perform set_config('request.jwt.claim.sub', '', true);
    perform set_config('request.jwt.claims', '', true);
    perform public.redeem_code('ZZEQ-AAAA-0007');
    r := r || E'\n  sin sesión: SE EJECUTÓ (no debía)';
  exception when others then
    r := r || E'\n  sin sesión: ' || sqlerrm;
  end;

  -- ---------- permisos ----------
  r := r || E'\n\n== PERMISOS';
  r := r || E'\n  redeem_code: ' || format('anon=%s, authenticated=%s, service_role=%s',
    has_function_privilege('anon', 'public.redeem_code(text)', 'execute'),
    has_function_privilege('authenticated', 'public.redeem_code(text)', 'execute'),
    has_function_privilege('service_role', 'public.redeem_code(text)', 'execute'));
  if to_regprocedure('public.open_pack_for_user(uuid, uuid)') is null then
    r := r || E'\n  open_pack_for_user: todavía no existe';
  else
    r := r || E'\n  open_pack_for_user: ' || format('anon=%s, authenticated=%s, service_role=%s',
      has_function_privilege('anon', to_regprocedure('public.open_pack_for_user(uuid, uuid)'), 'execute'),
      has_function_privilege('authenticated', to_regprocedure('public.open_pack_for_user(uuid, uuid)'), 'execute'),
      has_function_privilege('service_role', to_regprocedure('public.open_pack_for_user(uuid, uuid)'), 'execute'));
    -- Intento real como jugador: debe dar permiso denegado.
    begin
      set local role authenticated;
      execute 'select public.open_pack_for_user($1, $2)' using v_uid, c_pack;
      reset role;
      r := r || E'\n  un jugador llamando a open_pack_for_user: SE EJECUTÓ (no debía)';
    exception when others then
      r := r || E'\n  un jugador llamando a open_pack_for_user: ' || sqlerrm;
    end;
  end if;

  raise exception 'REPORTE (a propósito: esto deshace todo) %', r;
end
$equivalencia$;
