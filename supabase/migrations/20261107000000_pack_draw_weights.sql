-- ============================================================================
-- PESOS DENTRO DE LA RAREZA EN EL SORTEO DE SOBRES (2.7.B).
--
-- Dos ajustes de peso, solo dentro de cada rareza (las probabilidades ENTRE rarezas no cambian: siguen saliendo de
-- pick_weighted_rarity y de rarity_weights del tipo de sobre):
--   * Las variantes salen menos: una carta con variant_of pesa variant_draw_weight (0.2 por defecto = salen unas
--     cinco veces menos que una carta normal, que pesa 1). Con 1 salen igual que las demás; con 0 no salen nunca
--     en sobres. Las cartas is_secret que NO son variantes siguen pesando 1.
--   * La carta de la semana sale más: la carta de weekly_cards de la semana de juego en curso (jueves que da
--     game_week_start(game_day())) pesa weekly_featured_multiplier (3 por defecto; 1 lo desactiva). Se lee una vez
--     por sobre y NO se crea nada: si nadie ha abierto la semana todavía, no hay carta y no hay efecto.
--   El peso de una carta es (variant_draw_weight si es variante, 1 si no) x (weekly_featured_multiplier si es la
--   carta de la semana, 1 si no).
--
-- Nuevo (game_settings, fila única, ya tiene sus GRANT y su política de lectura pública: las columnas nuevas quedan
-- cubiertas por los mismos, no hay GRANT nuevos; solo el admin las cambia, con service_role desde /admin/ajustes):
--     variant_draw_weight          numeric no nulo, 0.2 por defecto, CHECK entre 0 y 1
--     weekly_featured_multiplier   numeric no nulo, 3 por defecto, CHECK entre 1 y 10
--   OJO: con estos valores por defecto el efecto empieza en cuanto se corre la migración. Para dejar el sorteo
--   exactamente como estaba, poner los dos en 1 desde /admin/ajustes.
--
-- Cambia (nada más de su lógica):
--   open_pack_for_user  la carta de cada posición se elige con un muestreo ponderado:
--                       order by -ln(1 - random()) / peso limit 1. (Se usa 1 - random() y no random() porque
--                       random() puede devolver exactamente 0 y ln(0) rompería el canje. Con todos los pesos en 1,
--                       -ln(1 - u) conserva el orden de u: con la misma semilla salen las mismas cartas que antes.)
--                       Se excluyen las cartas de peso 0. Las exclusiones de hoy siguen igual: solo cartas activas
--                       (is_active) de las expansiones permitidas del tipo de sobre (allowed_set_ids), de la rareza
--                       sorteada. Reserva, en este orden:
--                         1. la rareza sorteada no tiene cartas candidatas: cualquier rareza, con los mismos pesos;
--                         2. tampoco queda ninguna (por ejemplo, un sobre cuyas expansiones solo tienen variantes
--                            y variant_draw_weight = 0): sorteo uniforme, SIN pesos, entre las cartas activas de
--                            las expansiones permitidas, como antes de esta pieza. Abrir un sobre nunca falla por
--                            un ajuste de pesos;
--                         3. no hay ninguna carta activa en esas expansiones: el mismo error de siempre
--                            («No hay cartas disponibles para este sobre. Contacta a un admin.»).
--                       Sigue SECURITY DEFINER, search_path = public y solo service_role (REVOKE a PUBLIC, anon y
--                       authenticated), igual que hoy. Se verifica al final.
--
-- NO cambian: pick_weighted_rarity, redeem_code, los regalos, la tienda (sobres y legendaria), la forja, la carta
-- misteriosa ni el premio de temporada (estos tres tienen su propio sorteo y no pasan por open_pack_for_user).
-- No agrega tablas, índices ni políticas. La hora usa game_now() a través de game_day() (reloj de pruebas).
--
-- Rollback: supabase/rollback/open_pack_antes_de_pesos.sql (deja la huella en TOTAL 1917 c96fdd57...).
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase (primero en el proyecto de pruebas).
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- Los dos ajustes.
-- ----------------------------------------------------------------------------
alter table public.game_settings
  add column variant_draw_weight numeric not null default 0.2
    constraint game_settings_variant_draw_weight_range check (variant_draw_weight between 0 and 1),
  add column weekly_featured_multiplier numeric not null default 3
    constraint game_settings_weekly_featured_multiplier_range check (weekly_featured_multiplier between 1 and 10);

comment on column public.game_settings.variant_draw_weight is
  'Peso de una carta variante (variant_of) en el sorteo de su rareza al abrir un sobre, comparado con una carta normal que pesa 1. Con 1 salen igual que las demás; con 0 no salen nunca en sobres (salvo la red de seguridad: si no queda ninguna carta candidata, el sorteo final es uniforme).';
comment on column public.game_settings.weekly_featured_multiplier is
  'Cuántas veces más sale la carta de la semana en curso (weekly_cards) dentro de su rareza al abrir un sobre. 1 lo desactiva.';

-- ----------------------------------------------------------------------------
-- open_pack_for_user: igual que en 20260926000000, salvo el muestreo ponderado de la carta de cada posición.
-- ----------------------------------------------------------------------------
create or replace function public.open_pack_for_user(p_user_id uuid, p_pack_type_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_pack public.pack_types%rowtype;
  v_selected_card_ids uuid[] := '{}';
  v_awarded jsonb := '[]'::jsonb;
  v_card_json jsonb;
  v_rarity public.card_rarity;
  v_card_id uuid;
  v_is_new boolean;
  v_current_qty integer;
  v_new_qty integer;
  v_base_pack_image_url text;
  v_pack_image_url text;
  v_trade_default text;
  v_variant_weight numeric;
  v_weekly_multiplier numeric;
  v_weekly_card_id uuid;
  i integer;
begin
  select * into v_pack from public.pack_types where id = p_pack_type_id;
  if not found then
    raise exception 'El tipo de sobre de este código ya no existe. Contacta a un admin.';
  end if;

  -- Los pesos de dentro de la rareza (1 = neutro si faltara la fila) y la carta de la semana en curso. Solo se lee:
  -- si la semana todavía no tiene carta, el multiplicador no actúa.
  select coalesce(variant_draw_weight, 1), coalesce(weekly_featured_multiplier, 1)
    into v_variant_weight, v_weekly_multiplier
  from public.game_settings where id = true;
  v_variant_weight := coalesce(v_variant_weight, 1);
  v_weekly_multiplier := coalesce(v_weekly_multiplier, 1);

  select card_id into v_weekly_card_id
  from public.weekly_cards
  where week_start = public.game_week_start(public.game_day());

  for i in 1..v_pack.cards_count loop
    if i = 1 and v_pack.guaranteed_rarity is not null then
      v_rarity := v_pack.guaranteed_rarity;
    else
      v_rarity := public.pick_weighted_rarity(v_pack.rarity_weights);
    end if;

    -- Muestreo ponderado: gana la carta con la menor -ln(1 - u) / peso (u = random()). Las de peso 0 no entran.
    select c.id into v_card_id
    from public.cards c
    where c.is_active
      and c.set_id = any(v_pack.allowed_set_ids)
      and c.rarity = v_rarity
      and (c.variant_of is null or v_variant_weight > 0)
    order by -ln(1 - random()) / (
      (case when c.variant_of is not null then v_variant_weight else 1 end)
      * (case when c.id = v_weekly_card_id then v_weekly_multiplier else 1 end)
    )::double precision
    limit 1;

    -- Reserva 1: la rareza sorteada no tiene candidatas; cualquier rareza, con los mismos pesos.
    if v_card_id is null then
      select c.id into v_card_id
      from public.cards c
      where c.is_active
        and c.set_id = any(v_pack.allowed_set_ids)
        and (c.variant_of is null or v_variant_weight > 0)
      order by -ln(1 - random()) / (
        (case when c.variant_of is not null then v_variant_weight else 1 end)
        * (case when c.id = v_weekly_card_id then v_weekly_multiplier else 1 end)
      )::double precision
      limit 1;
    end if;

    -- Reserva 2 (red de seguridad): si los pesos dejaron sin candidatas, sorteo uniforme sin pesos.
    if v_card_id is null then
      select c.id into v_card_id
      from public.cards c
      where c.is_active
        and c.set_id = any(v_pack.allowed_set_ids)
      order by random()
      limit 1;
    end if;

    if v_card_id is null then
      raise exception 'No hay cartas disponibles para este sobre. Contacta a un admin.';
    end if;

    v_selected_card_ids := array_append(v_selected_card_ids, v_card_id);
  end loop;

  for i in 1..array_length(v_selected_card_ids, 1) loop
    v_card_id := v_selected_card_ids[i];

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

  select pack_image_url into v_base_pack_image_url from public.game_settings where id = true;
  v_pack_image_url := coalesce(v_pack.image_url, v_base_pack_image_url);

  select trade_default into v_trade_default from public.profiles where id = p_user_id;

  return jsonb_build_object(
    'pack_type_name', v_pack.name,
    'pack_image_url', v_pack_image_url,
    'skin', v_pack.skin,
    'trade_default', v_trade_default,
    'cards', v_awarded
  );
end;
$$;

revoke execute on function public.open_pack_for_user(uuid, uuid) from public, anon, authenticated;
grant execute on function public.open_pack_for_user(uuid, uuid) to service_role;

comment on function public.open_pack_for_user(uuid, uuid) is
  'Interna: sortea y entrega las cartas de un tipo de sobre a un jugador. La llaman redeem_code, los regalos y la tienda. Dentro de la rareza, las variantes pesan variant_draw_weight y la carta de la semana weekly_featured_multiplier (game_settings). Ningún jugador puede ejecutarla.';

-- ----------------------------------------------------------------------------
-- Verificación: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  v_def text;
  v_malas text;
begin
  -- open_pack_for_user: solo service_role, SECURITY DEFINER, search_path fijo y sin EXECUTE para PUBLIC.
  if has_function_privilege('anon', 'public.open_pack_for_user(uuid, uuid)', 'execute')
     or has_function_privilege('authenticated', 'public.open_pack_for_user(uuid, uuid)', 'execute')
     or not has_function_privilege('service_role', 'public.open_pack_for_user(uuid, uuid)', 'execute') then
    raise exception 'open_pack_for_user no quedó cerrada solo para service_role. Se deshace todo.';
  end if;
  if exists (select 1 from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
             where p.oid = 'public.open_pack_for_user(uuid, uuid)'::regprocedure
               and x.grantee = 0 and x.privilege_type = 'EXECUTE') then
    raise exception 'open_pack_for_user tiene EXECUTE para PUBLIC. Se deshace todo.';
  end if;
  if not exists (select 1 from pg_proc p
                 where p.oid = 'public.open_pack_for_user(uuid, uuid)'::regprocedure
                   and p.prosecdef and p.proconfig = array['search_path=public']) then
    raise exception 'open_pack_for_user perdió SECURITY DEFINER o su search_path fijo. Se deshace todo.';
  end if;

  -- Los permisos de redeem_code no cambian.
  if has_function_privilege('anon', 'public.redeem_code(text)', 'execute')
     or not has_function_privilege('authenticated', 'public.redeem_code(text)', 'execute')
     or not has_function_privilege('service_role', 'public.redeem_code(text)', 'execute') then
    raise exception 'Los permisos de redeem_code cambiaron. Se deshace todo.';
  end if;

  -- La función usa los dos ajustes, el muestreo y la red de seguridad.
  v_def := pg_get_functiondef('public.open_pack_for_user(uuid, uuid)'::regprocedure);
  if position('variant_draw_weight' in v_def) = 0 or position('weekly_featured_multiplier' in v_def) = 0
     or position('-ln(1 - random())' in v_def) = 0 or position('weekly_cards' in v_def) = 0 then
    raise exception 'open_pack_for_user no quedó con el muestreo ponderado. Se deshace todo.';
  end if;

  -- Los dos ajustes y sus rangos.
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'game_settings'
                 and column_name = 'variant_draw_weight' and is_nullable = 'NO')
     or not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'game_settings'
                    and column_name = 'weekly_featured_multiplier' and is_nullable = 'NO')
     or not exists (select 1 from pg_constraint where conrelid = 'public.game_settings'::regclass
                    and conname = 'game_settings_variant_draw_weight_range')
     or not exists (select 1 from pg_constraint where conrelid = 'public.game_settings'::regclass
                    and conname = 'game_settings_weekly_featured_multiplier_range') then
    raise exception 'Faltan los ajustes de pesos o sus restricciones. Se deshace todo.';
  end if;
  if not exists (select 1 from public.game_settings where id = true and variant_draw_weight = 0.2 and weekly_featured_multiplier = 3) then
    raise exception 'Los ajustes de pesos no quedaron con sus valores por defecto. Se deshace todo.';
  end if;

  -- Regla de ON DELETE (no hay tablas nuevas, pero se verifica igual que en cada migración).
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
$verificar$;

commit;

notify pgrst, 'reload schema';
