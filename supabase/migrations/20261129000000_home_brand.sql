-- ============================================================================
-- HOME Y BARRA: lo que sube el admin (logos, texto del banner, ícono de Home y
-- las imágenes de las cuatro tarjetas).
--
-- Solo agrega ocho columnas que aceptan vacío a game_settings (la fila única de
-- configuración). No toca filas existentes, no crea tablas ni funciones y no
-- cambia permisos: game_settings ya es de lectura pública (son imágenes que ve
-- cualquiera) y solo escribe service_role, desde /admin. El fondo del Home es la
-- portada activa (splash_themes), que ya existe.
--
-- Rollback: supabase/rollback/home_marca_rollback.sql
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase (primero en
-- el proyecto de Pruebas).
-- ============================================================================

begin;

alter table public.game_settings
  add column brand_logo_vertical_url text,
  add column brand_logo_horizontal_url text,
  add column home_banner_text text,
  add column home_icon_url text,
  add column home_card_collection_url text,
  add column home_card_arcade_url text,
  add column home_card_market_url text,
  add column home_card_workshop_url text;

comment on column public.game_settings.brand_logo_vertical_url is
  'Logo vertical del Home (celular). URL pública en card-images/site. Nulo = se muestra el texto.';
comment on column public.game_settings.brand_logo_horizontal_url is
  'Logo horizontal del Home (escritorio). Nulo = se muestra el texto.';
comment on column public.game_settings.home_banner_text is
  'Texto del banner del Home cuando no hay logo. Nulo = «Estúpido Nerd TCG».';
comment on column public.game_settings.home_icon_url is
  'Ícono de Home de la barra. Nulo = el rayo del sitio.';
comment on column public.game_settings.home_card_collection_url is
  'Imagen de la tarjeta Colección del Home. Nulo = color sólido.';
comment on column public.game_settings.home_card_arcade_url is
  'Imagen de la tarjeta Arcade del Home. Nulo = color sólido.';
comment on column public.game_settings.home_card_market_url is
  'Imagen de la tarjeta Mercado del Home. Nulo = color sólido.';
comment on column public.game_settings.home_card_workshop_url is
  'Imagen de la tarjeta Taller del Home. Nulo = color sólido.';

-- ----------------------------------------------------------------------------
-- Verificación: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare v_total int;
begin
  select count(*) into v_total
  from information_schema.columns
  where table_schema = 'public' and table_name = 'game_settings' and is_nullable = 'YES' and data_type = 'text'
    and column_name in ('brand_logo_vertical_url', 'brand_logo_horizontal_url', 'home_banner_text', 'home_icon_url', 'home_card_collection_url', 'home_card_arcade_url', 'home_card_market_url', 'home_card_workshop_url');
  if v_total <> 8 then
    raise exception 'game_settings debía tener las 8 columnas nuevas y tiene %. Se deshace todo.', v_total;
  end if;
  if has_table_privilege('anon', 'public.game_settings', 'update')
     or has_table_privilege('authenticated', 'public.game_settings', 'update') then
    raise exception 'El navegador no debe poder escribir en game_settings. Se deshace todo.';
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

-- Recarga la caché de esquema de PostgREST para que vea las columnas.
notify pgrst, 'reload schema';
