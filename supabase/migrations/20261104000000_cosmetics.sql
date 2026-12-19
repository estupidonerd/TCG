-- ============================================================================
-- COSMÉTICOS DEL JUGADOR (2.10): skins (cover + mat) y dorsos de carta. Se compran en la tienda, se
-- ganan como premio o llegan como extra sorpresa de la legendaria de un ciclo.
--
-- Qué crea (todo nuevo; no renombra ni borra ninguna columna ni tabla existente):
--   Tablas:  cosmetics, user_cosmetics, user_equipped_cosmetics, shop_item_bonuses.
--   Columna: game_settings.cosmetics_enabled (boolean, true): apaga todo en una emergencia.
--   Bucket:  cosmetics (público, nombres de archivo con uuid, SIN ninguna política sobre storage.objects:
--            nadie puede listar el bucket; escribe solo service_role desde las Server Actions del admin).
--   Funciones del jugador (authenticated): get_my_cosmetics, equip_cosmetics.
--   Funciones del admin y de premios (solo service_role): grant_cosmetic, admin_upsert_cosmetic,
--     admin_set_cosmetic_active, admin_delete_cosmetic, admin_list_cosmetics, admin_give_cosmetic,
--     admin_set_legendary_extra, admin_clear_legendary_extra, y las auxiliares cosmetic_url_ok,
--     cosmetic_brief_json, cosmetic_player_json y legendary_extra_json.
--   Cambios mínimos y aditivos en tres funciones que ya existían (CREATE OR REPLACE, mismas firmas y
--     permisos; el resto de su cuerpo es idéntico):
--       buy_shop_item              rama 'skin' y 'back' (antes decía «disponible cuando existan los
--                                  cosméticos») y la entrega de los extras de la legendaria.
--       get_shop                   deja ver los artículos skin y dorso (con su cosmético activo y los
--                                  cosméticos encendidos) y marca «ya_lo_tienes» lo que el jugador tiene.
--       admin_list_legendary_cycles  el campo «extra» de cada ciclo (antes siempre null).
--   NO toca: redeem_code, open_pack_for_user, grant_cards_to_user, create_trade, accept_trade, el
--     resto de las ramas de buy_shop_item, shop_item_status, legendary_state (su «extra» sigue null: el
--     jugador no ve nada del extra antes de comprar), ni admin_upsert_shop_item.
--
-- Acceso: NINGÚN acceso directo a las cuatro tablas para anon ni authenticated (ni siquiera SELECT de las
-- filas propias); todo el jugador pasa por get_my_cosmetics() y equip_cosmetics(). Así nadie puede listar
-- un extra antes de comprar la legendaria.
--
-- Semántica de «activo» (cosmetics.active): es el interruptor general de un cosmético. Apagado, no se
-- vende (su artículo de la tienda se apaga con él) y no se aplica: si un jugador lo tenía equipado, vuelve
-- a Base sin ningún error. Lo que ya tenía el jugador NO se borra (sigue en user_cosmetics): al volver a
-- encenderlo, regresa. Borrar el cosmético sí lo quita de todos los jugadores (ON DELETE CASCADE).
--
-- Borrar con compras: el cosmético se borra SIEMPRE; su artículo de la tienda se borra si no tiene
-- compras y, si las tiene, se deja apagado para conservar el historial (shop_purchases.item_id es
-- RESTRICT). shop_items.ref_id no tiene llave, así que ese artículo queda apuntando a un cosmético que ya
-- no existe; get_shop lo ignora.
--
-- Orden de bloqueos (para no cruzarse con una compra): primero la fila del artículo de la tienda
-- (shop_items), después la del cosmético. buy_shop_item hace lo mismo (artículo, y solo después toca el
-- cosmético al entregarlo).
--
-- Hora: usa game_now() (reloj de pruebas), nunca now().
--
-- Rollback: supabase/rollback/cosmeticos_rollback.sql
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase (primero en Pruebas).
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- game_settings: el interruptor de emergencia
-- ----------------------------------------------------------------------------
alter table public.game_settings
  add column cosmetics_enabled boolean not null default true;

comment on column public.game_settings.cosmetics_enabled is
  'Interruptor de emergencia de los cosméticos: apagado, nada se aplica, no se equipa y la tienda no los vende.';

-- ----------------------------------------------------------------------------
-- Tablas
-- ----------------------------------------------------------------------------
create table public.cosmetics (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('skin', 'back')),
  name text not null check (char_length(btrim(name)) between 1 and 80),
  description text check (description is null or char_length(description) <= 300),
  -- Una skin: el marco decorativo alrededor de la carta (cover) y/o el fondo repetible (mat).
  cover_url text,
  mat_url text,
  -- Un dorso: la imagen del dorso de la carta en pantalla.
  back_url text,
  -- La imagen que se ve en la tienda y en los avisos. Si falta, se usa el cover, el dorso o el mat.
  preview_url text,
  active boolean not null default false,
  created_at timestamptz not null default public.game_now(),
  constraint cosmetics_skin_files check (kind <> 'skin' or ((cover_url is not null or mat_url is not null) and back_url is null)),
  constraint cosmetics_back_files check (kind <> 'back' or (back_url is not null and cover_url is null and mat_url is null))
);

comment on table public.cosmetics is
  'Skins (cover y mat) y dorsos. Los jugadores no la leen directo: get_my_cosmetics. Los archivos tienen nombre uuid en el bucket cosmetics.';

create table public.user_cosmetics (
  user_id uuid not null references auth.users (id) on delete cascade,
  cosmetic_id uuid not null references public.cosmetics (id) on delete cascade,
  acquired_at timestamptz not null default public.game_now(),
  source text not null check (source in ('shop', 'prize', 'gift', 'legendary')),
  primary key (user_id, cosmetic_id)
);

comment on table public.user_cosmetics is
  'Los cosméticos que tiene cada jugador. Se llena solo con grant_cosmetic. Los jugadores no la leen directo: get_my_cosmetics.';

create index idx_user_cosmetics_cosmetic on public.user_cosmetics (cosmetic_id);

create table public.user_equipped_cosmetics (
  user_id uuid primary key references auth.users (id) on delete cascade,
  skin_id uuid references public.cosmetics (id) on delete set null,
  back_id uuid references public.cosmetics (id) on delete set null,
  updated_at timestamptz not null default public.game_now()
);

comment on table public.user_equipped_cosmetics is
  'Lo que cada jugador tiene equipado (Base = null). Se escribe solo con equip_cosmetics.';

create index idx_user_equipped_skin on public.user_equipped_cosmetics (skin_id) where skin_id is not null;
create index idx_user_equipped_back on public.user_equipped_cosmetics (back_id) where back_id is not null;

create table public.shop_item_bonuses (
  item_id uuid not null references public.shop_items (id) on delete cascade,
  cosmetic_id uuid not null references public.cosmetics (id) on delete cascade,
  primary key (item_id, cosmetic_id)
);

comment on table public.shop_item_bonuses is
  'Los extras sorpresa de una legendaria: se entregan al comprarla. Nadie la lee: la ve solo el admin.';

create index idx_shop_item_bonuses_cosmetic on public.shop_item_bonuses (cosmetic_id);

-- ----------------------------------------------------------------------------
-- RLS + GRANTS. Desde el 30 de octubre de 2026 las tablas nuevas no dan acceso solas, pero se revoca
-- primero por si acaso. Ningún acceso directo para jugadores ni anon: todo por funciones.
-- ----------------------------------------------------------------------------
alter table public.cosmetics enable row level security;
alter table public.user_cosmetics enable row level security;
alter table public.user_equipped_cosmetics enable row level security;
alter table public.shop_item_bonuses enable row level security;

revoke all on table public.cosmetics, public.user_cosmetics, public.user_equipped_cosmetics, public.shop_item_bonuses
  from public, anon, authenticated;
grant all on table public.cosmetics, public.user_cosmetics, public.user_equipped_cosmetics, public.shop_item_bonuses
  to service_role;

-- ----------------------------------------------------------------------------
-- Storage: el bucket de los archivos. Público (las imágenes se sirven por su URL), SIN ninguna política
-- sobre storage.objects para él (nadie puede LISTARLO, igual que se cerró para card-images en la
-- 20261102) y sin política de escritura: sube el admin desde una Server Action con service_role, después
-- de requireAdmin(). Los nombres de archivo son uuid para que nadie adivine la dirección de un extra que
-- todavía no se anuncia.
-- ----------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('cosmetics', 'cosmetics', true, 3145728, array['image/png', 'image/webp', 'image/jpeg'])
on conflict (id) do nothing;

-- ============================================================================
-- FUNCIONES AUXILIARES (solo service_role; las llaman las funciones SECURITY DEFINER)
-- ============================================================================

-- ¿Es una dirección del bucket cosmetics? (null vale: «sin archivo»). Evita pegar direcciones ajenas.
create or replace function public.cosmetic_url_ok(p_url text)
returns boolean
language sql
immutable
set search_path = public
as $$
  select p_url is null
         or (char_length(p_url) <= 600 and p_url ~ '^https?://[^ ]+/storage/v1/object/public/cosmetics/[^ ]+$');
$$;

-- Lo mínimo de un cosmético para avisar «Además recibiste: …» (nombre, tipo y vista previa).
create or replace function public.cosmetic_brief_json(p_c public.cosmetics)
returns jsonb
language sql
immutable
set search_path = public
as $$
  select jsonb_build_object(
    'id', p_c.id, 'kind', p_c.kind, 'name', p_c.name,
    'preview_url', coalesce(p_c.preview_url, p_c.back_url, p_c.cover_url, p_c.mat_url));
$$;

-- Un cosmético tal como lo ve su dueño (con sus archivos).
create or replace function public.cosmetic_player_json(p_c public.cosmetics)
returns jsonb
language sql
immutable
set search_path = public
as $$
  select jsonb_build_object(
    'id', p_c.id, 'kind', p_c.kind, 'name', p_c.name, 'description', p_c.description,
    'cover_url', p_c.cover_url, 'mat_url', p_c.mat_url, 'back_url', p_c.back_url,
    'preview_url', coalesce(p_c.preview_url, p_c.back_url, p_c.cover_url, p_c.mat_url));
$$;

-- El extra de una legendaria, para el admin: null si no tiene; si no, la skin y el dorso con sus archivos y
-- si ya está bloqueado (tiene compras). Se usa en admin_list_legendary_cycles.
create or replace function public.legendary_extra_json(p_item_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select case when exists (select 1 from public.shop_item_bonuses where item_id = p_item_id) then
    jsonb_build_object(
      'skin', (select jsonb_build_object('id', c.id, 'cover_url', c.cover_url, 'mat_url', c.mat_url)
               from public.shop_item_bonuses b join public.cosmetics c on c.id = b.cosmetic_id
               where b.item_id = p_item_id and c.kind = 'skin' limit 1),
      'back', (select jsonb_build_object('id', c.id, 'back_url', c.back_url)
               from public.shop_item_bonuses b join public.cosmetics c on c.id = b.cosmetic_id
               where b.item_id = p_item_id and c.kind = 'back' limit 1),
      'locked', exists (select 1 from public.shop_purchases where item_id = p_item_id))
  end;
$$;

-- El ÚNICO camino para dar un cosmético sin comprarlo (premios, regalos, extras). Idempotente: devuelve
-- true solo si de verdad se entregó (false si el jugador ya lo tenía). No lo equipa.
create or replace function public.grant_cosmetic(p_user_id uuid, p_cosmetic_id uuid, p_source text)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_n integer;
begin
  if p_source is null or p_source not in ('shop', 'prize', 'gift', 'legendary') then
    raise exception 'El origen del cosmético no es válido.';
  end if;
  insert into public.user_cosmetics (user_id, cosmetic_id, source)
  values (p_user_id, p_cosmetic_id, p_source)
  on conflict (user_id, cosmetic_id) do nothing;
  get diagnostics v_n = row_count;
  return v_n > 0;
end;
$$;

-- ============================================================================
-- PARA EL JUGADOR (usan auth.uid(); nunca reciben el usuario como dato)
-- ============================================================================

-- Lo que tiene, lo que tiene equipado y si tiene algo de cada tipo. Solo cuenta lo ACTIVO y solo si los
-- cosméticos están encendidos. Es la única forma de leer los archivos de un cosmético desde el jugador.
create or replace function public.get_my_cosmetics()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_owned jsonb;
  v_skin jsonb;
  v_back jsonb;
begin
  if v_uid is null then
    raise exception 'Necesitas iniciar sesión.';
  end if;
  if not coalesce((select cosmetics_enabled from public.game_settings where id = true), false) then
    return jsonb_build_object('enabled', false, 'owned', '[]'::jsonb,
                              'equipped', jsonb_build_object('skin', null, 'back', null),
                              'has_skin', false, 'has_back', false);
  end if;

  select coalesce(jsonb_agg(public.cosmetic_player_json(c) order by c.kind desc, uc.acquired_at desc, c.name), '[]'::jsonb)
    into v_owned
  from public.user_cosmetics uc join public.cosmetics c on c.id = uc.cosmetic_id
  where uc.user_id = v_uid and c.active;

  select public.cosmetic_player_json(c) into v_skin
  from public.user_equipped_cosmetics e
  join public.cosmetics c on c.id = e.skin_id and c.kind = 'skin' and c.active
  join public.user_cosmetics uc on uc.cosmetic_id = c.id and uc.user_id = v_uid
  where e.user_id = v_uid;

  select public.cosmetic_player_json(c) into v_back
  from public.user_equipped_cosmetics e
  join public.cosmetics c on c.id = e.back_id and c.kind = 'back' and c.active
  join public.user_cosmetics uc on uc.cosmetic_id = c.id and uc.user_id = v_uid
  where e.user_id = v_uid;

  return jsonb_build_object(
    'enabled', true,
    'owned', v_owned,
    'equipped', jsonb_build_object('skin', v_skin, 'back', v_back),
    'has_skin', exists (select 1 from jsonb_array_elements(v_owned) o where o ->> 'kind' = 'skin'),
    'has_back', exists (select 1 from jsonb_array_elements(v_owned) o where o ->> 'kind' = 'back')
  );
end;
$$;

-- Fija las dos ranuras de una vez (reemplaza por completo lo de antes). Cada una: un cosmético que el
-- jugador tiene, activo y del tipo correcto, o null (Base). Devuelve el estado nuevo (como get_my_cosmetics).
create or replace function public.equip_cosmetics(p_skin_id uuid, p_back_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_kind text;
begin
  if v_uid is null then
    raise exception 'Necesitas iniciar sesión.';
  end if;
  if not coalesce((select cosmetics_enabled from public.game_settings where id = true), false) then
    raise exception 'Los cosméticos están apagados por ahora.';
  end if;

  if p_skin_id is not null then
    select c.kind into v_kind
    from public.cosmetics c join public.user_cosmetics uc on uc.cosmetic_id = c.id and uc.user_id = v_uid
    where c.id = p_skin_id and c.active;
    if not found then
      raise exception 'No tienes esa skin.';
    end if;
    if v_kind <> 'skin' then
      raise exception 'Ese cosmético no es una skin.';
    end if;
  end if;
  if p_back_id is not null then
    select c.kind into v_kind
    from public.cosmetics c join public.user_cosmetics uc on uc.cosmetic_id = c.id and uc.user_id = v_uid
    where c.id = p_back_id and c.active;
    if not found then
      raise exception 'No tienes ese dorso.';
    end if;
    if v_kind <> 'back' then
      raise exception 'Ese cosmético no es un dorso.';
    end if;
  end if;

  insert into public.user_equipped_cosmetics (user_id, skin_id, back_id, updated_at)
  values (v_uid, p_skin_id, p_back_id, public.game_now())
  on conflict (user_id) do update
    set skin_id = excluded.skin_id, back_id = excluded.back_id, updated_at = excluded.updated_at;

  return public.get_my_cosmetics();
end;
$$;

-- ============================================================================
-- PARA EL ADMIN (solo service_role: las llaman las Server Actions tras requireAdmin())
-- ============================================================================

-- Crea (p_id nulo) o edita un cosmético. Con precio, crea o actualiza en la misma operación su artículo
-- de la tienda (kind 'skin' o 'back', ref_id del cosmético) con el precio, el stock general y el límite por
-- jugador (por defecto 1 por jugador para siempre). Con precio vacío queda solo como premio: si tenía
-- artículo, se borra (o se apaga si ya tiene compras). El artículo copia el nombre, la descripción, el estado
-- activo y una imagen del cosmético.
create or replace function public.admin_upsert_cosmetic(
  p_id uuid,
  p_kind text,
  p_name text,
  p_description text,
  p_cover_url text,
  p_mat_url text,
  p_back_url text,
  p_preview_url text,
  p_active boolean,
  p_price integer,
  p_global_stock integer,
  p_per_user_limit integer,
  p_per_user_period text,
  p_sort_order integer
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_old public.cosmetics;
  v_row public.cosmetics;
  v_item public.shop_items;
  v_cover text := nullif(btrim(p_cover_url), '');
  v_mat text := nullif(btrim(p_mat_url), '');
  v_back text := nullif(btrim(p_back_url), '');
  v_preview text := nullif(btrim(p_preview_url), '');
  v_limit integer;
  v_period text;
  v_image text;
begin
  if p_kind is null or p_kind not in ('skin', 'back') then
    raise exception 'El tipo tiene que ser skin o dorso.';
  end if;
  if p_name is null or char_length(btrim(p_name)) not between 1 and 80 then
    raise exception 'El nombre es obligatorio y puede tener hasta 80 letras.';
  end if;
  if p_description is not null and char_length(p_description) > 300 then
    raise exception 'La descripción puede tener hasta 300 letras.';
  end if;
  if not (public.cosmetic_url_ok(v_cover) and public.cosmetic_url_ok(v_mat)
          and public.cosmetic_url_ok(v_back) and public.cosmetic_url_ok(v_preview)) then
    raise exception 'Una de las direcciones de archivo no es válida: tiene que ser un archivo subido al almacén de cosméticos.';
  end if;
  if p_kind = 'skin' then
    if v_cover is null and v_mat is null then
      raise exception 'Una skin necesita al menos el cover o el mat.';
    end if;
    if v_back is not null then
      raise exception 'Una skin no lleva dorso.';
    end if;
  else
    if v_back is null then
      raise exception 'Un dorso necesita su archivo.';
    end if;
    if v_cover is not null or v_mat is not null then
      raise exception 'Un dorso no lleva cover ni mat.';
    end if;
  end if;
  if p_price is not null and p_price not between 1 and 100000000 then
    raise exception 'El precio tiene que ser de 1 moneda o más.';
  end if;
  if p_global_stock is not null and p_global_stock < 0 then
    raise exception 'El stock no puede ser negativo.';
  end if;
  if p_per_user_period = 'season' then
    raise exception 'Disponible cuando existan las temporadas';
  end if;
  if p_per_user_limit is not null and p_per_user_limit < 1 then
    raise exception 'El límite por jugador tiene que ser de 1 o más.';
  end if;
  v_limit := coalesce(p_per_user_limit, 1);
  v_period := case when p_per_user_limit is null then 'forever' else coalesce(p_per_user_period, 'forever') end;

  if p_id is not null then
    -- Primero el artículo, después el cosmético (el mismo orden de buy_shop_item).
    select * into v_item from public.shop_items where kind in ('skin', 'back') and ref_id = p_id for update;
    select * into v_old from public.cosmetics where id = p_id for no key update;
    if not found then
      raise exception 'Ese cosmético no existe.';
    end if;
    if v_old.kind <> p_kind then
      raise exception 'El tipo de un cosmético no se puede cambiar: crea uno nuevo.';
    end if;
    if exists (select 1 from public.shop_item_bonuses where cosmetic_id = p_id) then
      if p_price is not null then
        raise exception 'Un extra de una legendaria no se vende por separado.';
      end if;
      if exists (select 1 from public.shop_item_bonuses b join public.shop_purchases sp on sp.item_id = b.item_id
                 where b.cosmetic_id = p_id) then
        raise exception 'Este extra es de una legendaria que ya tiene compras: no se puede cambiar.';
      end if;
    end if;
  end if;

  if p_id is null then
    insert into public.cosmetics (kind, name, description, cover_url, mat_url, back_url, preview_url, active)
    values (p_kind, btrim(p_name), nullif(btrim(p_description), ''), v_cover, v_mat, v_back, v_preview,
            coalesce(p_active, false))
    returning * into v_row;
  else
    update public.cosmetics
    set name = btrim(p_name), description = nullif(btrim(p_description), ''), cover_url = v_cover, mat_url = v_mat,
        back_url = v_back, preview_url = v_preview, active = coalesce(p_active, false)
    where id = p_id
    returning * into v_row;
  end if;

  v_image := coalesce(v_preview, case p_kind when 'skin' then coalesce(v_cover, v_mat) else v_back end);

  if p_price is not null then
    if v_item.id is null then
      insert into public.shop_items (kind, title, description, image_url, ref_id, quantity, config, price, active,
                                     global_stock, per_user_limit, per_user_period, sort_order)
      values (p_kind, v_row.name, v_row.description, v_image, v_row.id, 1, '{}'::jsonb, p_price, v_row.active,
              p_global_stock, v_limit, v_period, coalesce(p_sort_order, 0))
      returning * into v_item;
    else
      if p_global_stock is not null and p_global_stock < v_item.global_sold then
        raise exception 'El stock no puede ser menor que lo ya vendido (%).', v_item.global_sold;
      end if;
      update public.shop_items
      set title = v_row.name, description = v_row.description, image_url = v_image, price = p_price,
          active = v_row.active, global_stock = p_global_stock, per_user_limit = v_limit,
          per_user_period = v_period, sort_order = coalesce(p_sort_order, 0)
      where id = v_item.id
      returning * into v_item;
    end if;
  elsif v_item.id is not null then
    -- Precio vacío: ya no se vende. Con compras se apaga (historial); sin compras se borra.
    if exists (select 1 from public.shop_purchases where item_id = v_item.id) then
      update public.shop_items set active = false where id = v_item.id returning * into v_item;
    else
      delete from public.shop_items where id = v_item.id;
      v_item := null;
    end if;
  end if;

  return jsonb_build_object('cosmetic', to_jsonb(v_row),
                            'item', case when v_item.id is not null then to_jsonb(v_item) end);
end;
$$;

-- Enciende o apaga un cosmético; su artículo de la tienda (si tiene) va con él.
create or replace function public.admin_set_cosmetic_active(p_id uuid, p_active boolean)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.cosmetics;
begin
  if p_active is null then
    raise exception 'Indica si se enciende o se apaga.';
  end if;
  perform 1 from public.shop_items where kind in ('skin', 'back') and ref_id = p_id for update;
  update public.cosmetics set active = p_active where id = p_id returning * into v_row;
  if not found then
    raise exception 'Ese cosmético no existe.';
  end if;
  update public.shop_items set active = p_active where kind in ('skin', 'back') and ref_id = p_id;
  return to_jsonb(v_row);
end;
$$;

-- Borra el cosmético SIEMPRE (la pantalla pide confirmación y dice cuántos jugadores lo tienen): se quita de
-- todos los jugadores, de lo equipado y de los extras. Su artículo de la tienda se borra si no tiene compras
-- y, si las tiene, queda apagado para conservar el historial (get_shop lo ignora).
create or replace function public.admin_delete_cosmetic(p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_item public.shop_items;
  v_players integer;
  v_action text := 'none';
begin
  select * into v_item from public.shop_items where kind in ('skin', 'back') and ref_id = p_id for update;
  perform 1 from public.cosmetics where id = p_id;
  if not found then
    raise exception 'Ese cosmético no existe.';
  end if;
  select count(*)::integer into v_players from public.user_cosmetics where cosmetic_id = p_id;

  if v_item.id is not null then
    if exists (select 1 from public.shop_purchases where item_id = v_item.id) then
      update public.shop_items set active = false where id = v_item.id;
      v_action := 'deactivated';
    else
      delete from public.shop_items where id = v_item.id;
      v_action := 'deleted';
    end if;
  end if;

  delete from public.cosmetics where id = p_id;
  return jsonb_build_object('deleted', true, 'players', v_players, 'item', v_action);
end;
$$;

-- La lista de la pantalla «Skins y dorsos»: cada cosmético con cuántos jugadores lo tienen, su artículo de la
-- tienda (si tiene) y de qué legendaria es extra (si lo es).
create or replace function public.admin_list_cosmetics()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'enabled', coalesce((select cosmetics_enabled from public.game_settings where id = true), false),
    'cosmetics', coalesce((
      select jsonb_agg(
               to_jsonb(c) || jsonb_build_object(
                 'owners', (select count(*) from public.user_cosmetics uc where uc.cosmetic_id = c.id),
                 'item', (select jsonb_build_object(
                                   'id', i.id, 'price', i.price, 'active', i.active, 'global_stock', i.global_stock,
                                   'global_sold', i.global_sold, 'per_user_limit', i.per_user_limit,
                                   'per_user_period', i.per_user_period, 'sort_order', i.sort_order,
                                   'purchases', (select count(*) from public.shop_purchases sp where sp.item_id = i.id))
                          from public.shop_items i where i.kind in ('skin', 'back') and i.ref_id = c.id),
                 'extra_of', (select jsonb_agg(jsonb_build_object('item_id', b.item_id, 'title', si.title))
                              from public.shop_item_bonuses b join public.shop_items si on si.id = b.item_id
                              where b.cosmetic_id = c.id))
               order by c.kind, c.created_at desc)
      from public.cosmetics c), '[]'::jsonb)
  );
$$;

-- «Dar a un jugador»: un premio. No lo equipa; si ya lo tenía, no cambia nada (delivered = false).
create or replace function public.admin_give_cosmetic(p_user_id uuid, p_cosmetic_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  if not exists (select 1 from public.cosmetics where id = p_cosmetic_id) then
    raise exception 'Ese cosmético no existe.';
  end if;
  if p_user_id is null or not exists (select 1 from public.profiles where id = p_user_id) then
    raise exception 'Ese jugador no existe.';
  end if;
  return jsonb_build_object('delivered', public.grant_cosmetic(p_user_id, p_cosmetic_id, 'prize'));
end;
$$;

-- El extra sorpresa de la legendaria de un ciclo. Los tres archivos son el estado FINAL que se quiere (null =
-- no lleva): con cover y/o mat se crea o se actualiza la skin del extra; con dorso, el dorso. Sin precio, y
-- enlazados en shop_item_bonuses. Si ya hay compras de esa legendaria, el extra no se puede cambiar. Un
-- archivo que se quita borra su cosmético si nadie lo tiene (si alguien lo tiene, por un premio, solo se
-- desenlaza del ciclo). Devuelve el extra como lo ve el admin (legendary_extra_json).
create or replace function public.admin_set_legendary_extra(
  p_item_id uuid,
  p_cover_url text,
  p_mat_url text,
  p_back_url text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_item public.shop_items;
  v_cover text := nullif(btrim(p_cover_url), '');
  v_mat text := nullif(btrim(p_mat_url), '');
  v_back text := nullif(btrim(p_back_url), '');
  v_skin public.cosmetics;
  v_dorso public.cosmetics;
  v_short text;
begin
  -- El artículo primero (el mismo orden de buy_shop_item); si alguien compra a la vez, una de las dos espera.
  select * into v_item from public.shop_items where id = p_item_id for update;
  if not found or v_item.kind <> 'legendary' then
    raise exception 'Esa no es la legendaria de un ciclo.';
  end if;
  if exists (select 1 from public.shop_purchases where item_id = p_item_id) then
    raise exception 'Este ciclo ya tiene compras: no se puede cambiar el extra.';
  end if;
  if not (public.cosmetic_url_ok(v_cover) and public.cosmetic_url_ok(v_mat) and public.cosmetic_url_ok(v_back)) then
    raise exception 'Una de las direcciones de archivo no es válida: tiene que ser un archivo subido al almacén de cosméticos.';
  end if;
  v_short := left(v_item.title, 50);

  select c.* into v_skin
  from public.shop_item_bonuses b join public.cosmetics c on c.id = b.cosmetic_id
  where b.item_id = p_item_id and c.kind = 'skin' limit 1;
  select c.* into v_dorso
  from public.shop_item_bonuses b join public.cosmetics c on c.id = b.cosmetic_id
  where b.item_id = p_item_id and c.kind = 'back' limit 1;

  -- La skin del extra (cover y/o mat).
  if v_cover is not null or v_mat is not null then
    if v_skin.id is null then
      insert into public.cosmetics (kind, name, cover_url, mat_url, preview_url, active)
      values ('skin', format('Extra de «%s» (skin)', v_short), v_cover, v_mat, coalesce(v_cover, v_mat), true)
      returning * into v_skin;
      insert into public.shop_item_bonuses (item_id, cosmetic_id) values (p_item_id, v_skin.id);
    else
      update public.cosmetics
      set cover_url = v_cover, mat_url = v_mat, preview_url = coalesce(v_cover, v_mat)
      where id = v_skin.id;
    end if;
  elsif v_skin.id is not null then
    delete from public.shop_item_bonuses where item_id = p_item_id and cosmetic_id = v_skin.id;
    if not exists (select 1 from public.user_cosmetics where cosmetic_id = v_skin.id) then
      delete from public.cosmetics where id = v_skin.id;
    end if;
  end if;

  -- El dorso del extra.
  if v_back is not null then
    if v_dorso.id is null then
      insert into public.cosmetics (kind, name, back_url, preview_url, active)
      values ('back', format('Extra de «%s» (dorso)', v_short), v_back, v_back, true)
      returning * into v_dorso;
      insert into public.shop_item_bonuses (item_id, cosmetic_id) values (p_item_id, v_dorso.id);
    else
      update public.cosmetics set back_url = v_back, preview_url = v_back where id = v_dorso.id;
    end if;
  elsif v_dorso.id is not null then
    delete from public.shop_item_bonuses where item_id = p_item_id and cosmetic_id = v_dorso.id;
    if not exists (select 1 from public.user_cosmetics where cosmetic_id = v_dorso.id) then
      delete from public.cosmetics where id = v_dorso.id;
    end if;
  end if;

  return public.legendary_extra_json(p_item_id);
end;
$$;

-- Quita el extra del ciclo (y borra sus cosméticos si nadie los tiene).
create or replace function public.admin_clear_legendary_extra(p_item_id uuid)
returns jsonb
language sql
security definer
set search_path = public
as $$
  select public.admin_set_legendary_extra(p_item_id, null, null, null);
$$;

-- ============================================================================
-- CAMBIOS MÍNIMOS EN TRES FUNCIONES QUE YA EXISTÍAN (CREATE OR REPLACE: mismas firmas y permisos; lo único
-- distinto del cuerpo son los bloques que mencionan cosméticos o extras)
-- ============================================================================

-- buy_shop_item: la rama de los cosméticos y la entrega de los extras de la legendaria.
create or replace function public.buy_shop_item(p_item_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_day date := public.game_day();
  v_now timestamptz := public.game_now();
  v_item public.shop_items;
  v_pack public.pack_types;
  v_balance integer;
  v_status jsonb;
  v_purchase uuid := gen_random_uuid();
  v_delivery jsonb;
  v_card uuid;
  v_granted jsonb;
  v_fit integer;
  v_inv integer;
  v_max integer;
  v_cosmetic public.cosmetics;
  v_extras jsonb;
begin
  if v_uid is null then
    raise exception 'Necesitas iniciar sesión.';
  end if;
  if public.is_banned(v_uid) then
    raise exception 'Tu cuenta está inhabilitada temporalmente y no puede hacer compras.';
  end if;

  -- Candados por jugador, siempre en este orden (los mismos de la forja y del escudo automático): así
  -- esta compra nunca se cruza con ellos (ver el encabezado).
  perform pg_advisory_xact_lock(hashtextextended('forge:' || v_uid::text, 0));
  perform pg_advisory_xact_lock(hashtextextended('shield:' || v_uid::text, 0));

  select * into v_item from public.shop_items where id = p_item_id for update;
  if not found or not v_item.active
     or (v_item.starts_at is not null and v_item.starts_at > v_now)
     or (v_item.ends_at is not null and v_item.ends_at <= v_now) then
    raise exception 'Ese artículo no está disponible.';
  end if;
  if v_item.kind in ('skin', 'back') then
    -- Un cosmético: los cosméticos tienen que estar encendidos, el cosmético existir y estar activo, y no se
    -- vende lo que el jugador ya tiene (se rechaza ANTES de cobrar).
    if not coalesce((select cosmetics_enabled from public.game_settings where id = true), false) then
      raise exception 'Los cosméticos están apagados por ahora.';
    end if;
    select * into v_cosmetic from public.cosmetics where id = v_item.ref_id and kind = v_item.kind and active;
    if not found then
      raise exception 'Ese artículo no está disponible.';
    end if;
    if exists (select 1 from public.user_cosmetics where user_id = v_uid and cosmetic_id = v_cosmetic.id) then
      raise exception 'ya_lo_tienes';
    end if;
  end if;
  if v_item.per_user_period = 'season' then
    raise exception 'Disponible cuando existan las temporadas';
  end if;

  if v_item.kind = 'pack' then
    select * into v_pack from public.pack_types where id = v_item.ref_id;
    if not found or v_pack.archived_at is not null then
      raise exception 'Ese sobre no está disponible ahora.';
    end if;
  end if;

  if v_item.kind = 'legendary' then
    -- La carta tiene que seguir visible (activa, de una expansión activa y no una variante).
    if not exists (
      select 1 from public.cards c join public.card_sets s on s.id = c.set_id
      where c.id = v_item.ref_id and c.is_active and s.is_active and c.variant_of is null
    ) then
      raise exception 'Esa carta no está disponible.';
    end if;
    -- Una sola por jugador y ciclo. Tener ya la carta (por un sobre, por ejemplo) NO lo impide: se puede
    -- reclamar igual (la copia de más sirve, por ejemplo, para cambiarla).
    if exists (select 1 from public.shop_purchases where user_id = v_uid and item_id = v_item.id) then
      raise exception 'ya_la_compraste';
    end if;
  end if;

  select coalesce((select balance from public.user_wallets where user_id = v_uid), 0) into v_balance;
  v_status := public.shop_item_status(v_item, v_uid, v_day, v_balance);
  if v_status ->> 'status' <> 'ok' then
    raise exception '%', v_status ->> 'status';
  end if;

  -- Cobra (bloquea el saldo y falla con saldo_insuficiente si no alcanza) y solo entonces entrega.
  v_balance := public.spend_coins(v_uid, v_item.price, 'shop_purchase', 'shop', v_item.id::text,
                                  'shop:' || v_purchase::text);

  if v_item.kind = 'pack' then
    v_delivery := public.open_pack_for_user(v_uid, v_item.ref_id);
  elsif v_item.kind = 'random_card' then
    v_card := public.draw_shop_random_card(v_uid, v_item.config);
    v_granted := public.grant_cards_to_user(
      v_uid, jsonb_build_array(jsonb_build_object('card_id', v_card, 'quantity', 1)));
    v_delivery := jsonb_build_object('card', v_granted -> 0);
  elsif v_item.kind = 'legendary' then
    v_granted := public.grant_cards_to_user(
      v_uid, jsonb_build_array(jsonb_build_object('card_id', v_item.ref_id, 'quantity', 1)));
    v_delivery := jsonb_build_object('card', v_granted -> 0);
    -- Los extras sorpresa del ciclo (si los tiene): se entregan con la carta y solo se avisan los que de
    -- verdad se entregaron.
    v_extras := '[]'::jsonb;
    for v_cosmetic in
      select c.* from public.shop_item_bonuses b join public.cosmetics c on c.id = b.cosmetic_id
      where b.item_id = v_item.id order by c.kind desc, c.name
    loop
      if public.grant_cosmetic(v_uid, v_cosmetic.id, 'legendary') then
        v_extras := v_extras || jsonb_build_array(public.cosmetic_brief_json(v_cosmetic));
      end if;
    end loop;
    v_delivery := v_delivery || jsonb_build_object('extras', v_extras);
  elsif v_item.kind in ('skin', 'back') then
    perform public.grant_cosmetic(v_uid, v_cosmetic.id, 'shop');
    v_delivery := jsonb_build_object('cosmetic', public.cosmetic_brief_json(v_cosmetic));
  else
    -- shield o forge_token: entrega la cantidad completa o nada.
    begin
      v_fit := public.grant_item(v_uid, v_item.kind, v_item.quantity, 'shop_purchase', 'shop:' || v_purchase::text, null);
    exception when others then
      -- Si otro movimiento llenó el inventario justo ahora, es «inventario lleno» (no un límite de la tienda).
      if sqlerrm = 'limite_alcanzado' then
        raise exception 'inventario_lleno';
      end if;
      raise;
    end;
    if v_fit < v_item.quantity then
      raise exception 'inventario_lleno';
    end if;
    select coalesce((select quantity from public.user_items where user_id = v_uid and item_key = v_item.kind), 0),
           (select max_quantity from public.item_catalog where item_key = v_item.kind)
      into v_inv, v_max;
    v_delivery := jsonb_build_object('item_key', v_item.kind, 'quantity', v_fit, 'inventory', v_inv, 'max', v_max);
  end if;

  update public.shop_items set global_sold = global_sold + 1 where id = v_item.id;
  insert into public.shop_purchases (id, user_id, item_id, price_paid, game_day)
  values (v_purchase, v_uid, v_item.id, v_item.price, v_day);

  return jsonb_build_object(
    'purchase_id', v_purchase,
    'kind', v_item.kind,
    'title', v_item.title,
    'price_paid', v_item.price,
    'balance', v_balance,
    'delivery', v_delivery
  );
end;
$$;

-- get_shop: deja ver los artículos skin y dorso y marca «ya_lo_tienes» lo que el jugador tiene. La legendaria
-- (el campo «legendary») sigue siendo legendary_state: no muestra nada del extra antes de comprar.
create or replace function public.get_shop()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_day date := public.game_day();
  v_now timestamptz := public.game_now();
  v_balance integer;
begin
  if v_uid is null then
    raise exception 'Necesitas iniciar sesión.';
  end if;
  select coalesce((select balance from public.user_wallets where user_id = v_uid), 0) into v_balance;

  return jsonb_build_object(
    'balance', v_balance,
    'legendary', (select case when st ->> 'status' = 'sin_legendaria' then null else st end
                  from (select public.legendary_state(v_uid) as st) q),
    'items', coalesce((
      select jsonb_agg(x.item order by x.sort_order, x.created_at)
      from (
        select i.sort_order, i.created_at,
               jsonb_build_object(
                 'id', i.id,
                 'kind', i.kind,
                 'title', i.title,
                 'description', i.description,
                 'image_url', coalesce(i.image_url, case when i.kind = 'pack' then coalesce(pt.image_url, gs.pack_image_url) end),
                 'skin', case when i.kind = 'pack' then pt.skin end,
                 'price', i.price,
                 'quantity', i.quantity,
                 'per_user_limit', i.per_user_limit,
                 'per_user_period', i.per_user_period
               ) || public.shop_item_status(i, v_uid, v_day, v_balance)
                 || case when i.kind in ('skin', 'back') and exists (
                              select 1 from public.user_cosmetics uc where uc.user_id = v_uid and uc.cosmetic_id = i.ref_id)
                         then jsonb_build_object('status', 'ya_lo_tienes') else '{}'::jsonb end as item
        from public.shop_items i
        cross join public.game_settings gs
        left join public.pack_types pt on i.kind = 'pack' and pt.id = i.ref_id
        where gs.id = true
          and i.active
          and (i.starts_at is null or i.starts_at <= v_now)
          and (i.ends_at is null or i.ends_at > v_now)
          and i.kind in ('pack', 'shield', 'random_card', 'forge_token', 'skin', 'back')
          and i.per_user_period is distinct from 'season'
          and (i.kind <> 'pack' or (pt.id is not null and pt.archived_at is null))
          -- Una skin o un dorso solo si los cosméticos están encendidos y su cosmético existe y está activo
          -- (un artículo que quedó apuntando a un cosmético borrado se ignora).
          and (i.kind not in ('skin', 'back') or (
                gs.cosmetics_enabled
                and exists (select 1 from public.cosmetics co where co.id = i.ref_id and co.kind = i.kind and co.active)))
      ) x
    ), '[]'::jsonb)
  );
end;
$$;

-- admin_list_legendary_cycles: el campo «extra» de cada ciclo, para el admin.
create or replace function public.admin_list_legendary_cycles(p_from integer default null, p_count integer default 13)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_now timestamptz := public.game_now();
  v_current integer := public.legendary_cycle_index(public.game_day());
  v_first integer;
begin
  if p_count is null or p_count < 1 or p_count > 60 then
    raise exception 'Se pueden pedir de 1 a 60 ciclos.';
  end if;
  v_first := coalesce(p_from, v_current + 1) - 1;

  return jsonb_build_object(
    'current_cycle', v_current + 1,
    'cycles', coalesce((
      select jsonb_agg(row order by n)
      from (
        select g.n,
          jsonb_build_object(
            'cycle_number', g.n + 1,
            'starts_at', w.starts_at,
            'ends_at', w.ends_at,
            'starts_day', (w.starts_at at time zone 'America/Bogota')::date,
            'ends_day', (w.ends_at at time zone 'America/Bogota')::date - 1,
            'item_id', i.id,
            'card', case when i.id is not null and i.active then (
                      select jsonb_build_object('card_id', c.id, 'name', c.name, 'rarity', c.rarity,
                                                'image_front_url', c.image_front_url,
                                                'visible', (c.is_active and s.is_active and c.variant_of is null))
                      from public.cards c join public.card_sets s on s.id = c.set_id where c.id = i.ref_id) end,
            'price', coalesce(i.price, 2000),
            'banner_url', i.banner_url,
            'extra', public.legendary_extra_json(i.id),
            'status', case
                        when i.id is null or not i.active then 'sin carta'
                        when v_now < w.starts_at then 'lista'
                        when v_now >= w.ends_at then 'cerrada'
                        else 'activa' end,
            'purchases', coalesce((select count(*) from public.shop_purchases sp where sp.item_id = i.id), 0)
          ) as row
        from generate_series(v_first, v_first + p_count - 1) as g(n)
        cross join lateral public.legendary_cycle_window(g.n) w
        left join lateral (
          select * from public.shop_items x
          where x.kind = 'legendary'
            and x.starts_at >= w.starts_at - interval '7 days' and x.starts_at < w.starts_at + interval '7 days'
          order by (x.starts_at = w.starts_at) desc, x.created_at limit 1
        ) i on true
      ) t
    ), '[]'::jsonb)
  );
end;
$$;

-- ============================================================================
-- PERMISOS: toda función nueva (y las tres reemplazadas) sin EXECUTE para PUBLIC ni anon.
-- ============================================================================
revoke execute on function
  public.cosmetic_url_ok(text),
  public.cosmetic_brief_json(public.cosmetics),
  public.cosmetic_player_json(public.cosmetics),
  public.legendary_extra_json(uuid),
  public.grant_cosmetic(uuid, uuid, text),
  public.admin_upsert_cosmetic(uuid, text, text, text, text, text, text, text, boolean, integer, integer, integer, text, integer),
  public.admin_set_cosmetic_active(uuid, boolean),
  public.admin_delete_cosmetic(uuid),
  public.admin_list_cosmetics(),
  public.admin_give_cosmetic(uuid, uuid),
  public.admin_set_legendary_extra(uuid, text, text, text),
  public.admin_clear_legendary_extra(uuid),
  public.admin_list_legendary_cycles(integer, integer),
  public.get_my_cosmetics(),
  public.equip_cosmetics(uuid, uuid),
  public.get_shop(),
  public.buy_shop_item(uuid)
  from public, anon, authenticated;

grant execute on function
  public.cosmetic_url_ok(text),
  public.cosmetic_brief_json(public.cosmetics),
  public.cosmetic_player_json(public.cosmetics),
  public.legendary_extra_json(uuid),
  public.grant_cosmetic(uuid, uuid, text),
  public.admin_upsert_cosmetic(uuid, text, text, text, text, text, text, text, boolean, integer, integer, integer, text, integer),
  public.admin_set_cosmetic_active(uuid, boolean),
  public.admin_delete_cosmetic(uuid),
  public.admin_list_cosmetics(),
  public.admin_give_cosmetic(uuid, uuid),
  public.admin_set_legendary_extra(uuid, text, text, text),
  public.admin_clear_legendary_extra(uuid),
  public.admin_list_legendary_cycles(integer, integer)
  to service_role;

grant execute on function
  public.get_my_cosmetics(),
  public.equip_cosmetics(uuid, uuid),
  public.get_shop(),
  public.buy_shop_item(uuid)
  to authenticated, service_role;

-- ============================================================================
-- VERIFICACIÓN: si algo no quedó como debe, se deshace todo.
-- ============================================================================
do $verificar$
declare
  f text;
  t text;
  v_lista text;
  v_servicio text[] := array[
    'public.cosmetic_url_ok(text)',
    'public.cosmetic_brief_json(public.cosmetics)',
    'public.cosmetic_player_json(public.cosmetics)',
    'public.legendary_extra_json(uuid)',
    'public.grant_cosmetic(uuid, uuid, text)',
    'public.admin_upsert_cosmetic(uuid, text, text, text, text, text, text, text, boolean, integer, integer, integer, text, integer)',
    'public.admin_set_cosmetic_active(uuid, boolean)',
    'public.admin_delete_cosmetic(uuid)',
    'public.admin_list_cosmetics()',
    'public.admin_give_cosmetic(uuid, uuid)',
    'public.admin_set_legendary_extra(uuid, text, text, text)',
    'public.admin_clear_legendary_extra(uuid)',
    'public.admin_list_legendary_cycles(integer, integer)'
  ];
  v_jugador text[] := array[
    'public.get_my_cosmetics()',
    'public.equip_cosmetics(uuid, uuid)',
    'public.get_shop()',
    'public.buy_shop_item(uuid)'
  ];
begin
  foreach f in array v_servicio || v_jugador loop
    if to_regprocedure(f) is null then
      raise exception 'No existe la función %. Se deshace todo.', f;
    end if;
    if has_function_privilege('anon', f, 'execute') then
      raise exception 'La función % no debe poder ejecutarla anon. Se deshace todo.', f;
    end if;
    if exists (select 1 from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
               where p.oid = to_regprocedure(f) and a.grantee = 0 and a.privilege_type = 'EXECUTE') then
      raise exception 'La función % tiene EXECUTE para PUBLIC. Se deshace todo.', f;
    end if;
    if not has_function_privilege('service_role', f, 'execute') then
      raise exception 'La función % debe poder ejecutarla service_role. Se deshace todo.', f;
    end if;
  end loop;
  foreach f in array v_servicio loop
    if has_function_privilege('authenticated', f, 'execute') then
      raise exception 'La función % solo debe ser de service_role. Se deshace todo.', f;
    end if;
  end loop;
  foreach f in array v_jugador loop
    if not has_function_privilege('authenticated', f, 'execute') then
      raise exception 'La función % debe poder ejecutarla authenticated. Se deshace todo.', f;
    end if;
  end loop;

  -- Las cuatro tablas: RLS activado, sin ningún permiso para anon ni authenticated, todo para service_role.
  foreach t in array array['cosmetics', 'user_cosmetics', 'user_equipped_cosmetics', 'shop_item_bonuses'] loop
    if not (select relrowsecurity from pg_class where oid = ('public.' || t)::regclass) then
      raise exception 'La tabla % no tiene RLS activado. Se deshace todo.', t;
    end if;
    if exists (select 1 from information_schema.role_table_grants
               where table_schema = 'public' and table_name = t and grantee in ('anon', 'authenticated', 'PUBLIC')) then
      raise exception 'La tabla % tiene permisos para anon, authenticated o PUBLIC. Se deshace todo.', t;
    end if;
    if not exists (select 1 from information_schema.role_table_grants
                   where table_schema = 'public' and table_name = t and grantee = 'service_role' and privilege_type = 'SELECT') then
      raise exception 'La tabla % no tiene permisos para service_role. Se deshace todo.', t;
    end if;
    if exists (select 1 from pg_policies where schemaname = 'public' and tablename = t) then
      raise exception 'La tabla % tiene una política de RLS y no debería (todo es por funciones). Se deshace todo.', t;
    end if;
  end loop;

  if not exists (select 1 from information_schema.columns
                 where table_schema = 'public' and table_name = 'game_settings' and column_name = 'cosmetics_enabled') then
    raise exception 'No quedó game_settings.cosmetics_enabled. Se deshace todo.';
  end if;

  -- El bucket: público, y NINGUNA política de storage.objects que deje listarlo (ni la que nombra el bucket ni
  -- una sin filtro de bucket que abriría todos).
  if not exists (select 1 from storage.buckets where id = 'cosmetics' and public) then
    raise exception 'No quedó el bucket público cosmetics. Se deshace todo.';
  end if;
  select string_agg(policyname || ' (' || cmd || ' para ' || array_to_string(roles, ',') || ')', ', ')
    into v_lista
  from pg_policies
  where schemaname = 'storage' and tablename = 'objects'
    and cmd in ('SELECT', 'ALL')
    and roles && array['public', 'anon', 'authenticated']::name[]
    and (qual is null or qual not like '%bucket_id%' or qual like '%cosmetics%');
  if v_lista is not null then
    raise exception 'Hay políticas de storage.objects que dejarían listar el bucket cosmetics: %. Bórralas o dales un filtro de bucket y vuelve a correr la migración. Se deshace todo.', v_lista;
  end if;
end
$verificar$;

-- Regla de CLAUDE.md: ninguna columna que apunte a usuarios sin ON DELETE CASCADE ni SET NULL.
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
