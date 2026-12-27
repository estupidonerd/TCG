-- ============================================================================
-- HOME Y BARRA, segunda parte: cómo se ven en claro y en oscuro.
--
-- Solo agrega seis columnas a game_settings (la fila única de configuración), sin
-- tocar datos existentes, sin tablas ni funciones y sin cambiar permisos: es de
-- lectura pública y solo escribe service_role, desde /admin. Va DESPUÉS de
-- 20261129000000_home_brand.
--
--   logo_horizontal_paint_dark, logo_vertical_paint_dark, home_icon_paint_dark
--       «Pintar en oscuro»: la imagen se pinta de un solo color en el tema oscuro.
--       Encendidos por defecto.
--   home_banner_color          color del texto del banner. Nulo = rojo de la marca.
--   home_banner_dark_distinct  «Color distinto en oscuro». Apagado por defecto.
--   home_banner_color_dark     el color en oscuro. Nulo = el mismo de claro.
--
-- Los dos colores van a estilos: la base solo admite #RRGGBB.
-- Rollback: supabase/rollback/home_estilo_rollback.sql
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase (primero en
-- el proyecto de Pruebas).
-- ============================================================================

begin;

alter table public.game_settings
  add column logo_horizontal_paint_dark boolean not null default true,
  add column logo_vertical_paint_dark boolean not null default true,
  add column home_icon_paint_dark boolean not null default true,
  add column home_banner_color text
    constraint game_settings_home_banner_color check (home_banner_color ~ '^#[0-9A-Fa-f]{6}$'),
  add column home_banner_dark_distinct boolean not null default false,
  add column home_banner_color_dark text
    constraint game_settings_home_banner_color_dark check (home_banner_color_dark ~ '^#[0-9A-Fa-f]{6}$');

comment on column public.game_settings.logo_horizontal_paint_dark is
  'En oscuro el logo horizontal se pinta del color del texto, usando su forma como molde.';
comment on column public.game_settings.logo_vertical_paint_dark is
  'Lo mismo, para el logo vertical.';
comment on column public.game_settings.home_icon_paint_dark is
  'Lo mismo, para el ícono de Home de la barra.';
comment on column public.game_settings.home_banner_color is
  'Color del texto del banner del Home (#RRGGBB). Nulo = rojo de la marca.';
comment on column public.game_settings.home_banner_dark_distinct is
  'Usar en oscuro el color de home_banner_color_dark.';
comment on column public.game_settings.home_banner_color_dark is
  'Color del texto del banner en oscuro (#RRGGBB). Nulo = el mismo de claro.';

-- ----------------------------------------------------------------------------
-- Verificación: si algo no quedó como debe, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  v_malo text;
  v_columna text;
  v_aceptado boolean;
begin
  if not exists (
    select 1 from public.game_settings
    where id = true and logo_horizontal_paint_dark and logo_vertical_paint_dark and home_icon_paint_dark
      and not home_banner_dark_distinct and home_banner_color is null and home_banner_color_dark is null
  ) then
    raise exception 'La fila de configuración no quedó con los valores por defecto. Se deshace todo.';
  end if;

  -- Cada color que no sea #RRGGBB tiene que ser rechazado.
  foreach v_columna in array array['home_banner_color', 'home_banner_color_dark'] loop
    foreach v_malo in array array['', 'red', '#FFF', '#GGGGGG', '#12345', '#1234567', '123456', ' #123456', '#123456;'] loop
      v_aceptado := false;
      begin
        execute format('update public.game_settings set %I = %L where id = true', v_columna, v_malo);
        v_aceptado := true;
      exception when check_violation then
        null;
      end;
      if v_aceptado then
        raise exception '% aceptó «%», que no es #RRGGBB. Se deshace todo.', v_columna, v_malo;
      end if;
    end loop;
  end loop;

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
