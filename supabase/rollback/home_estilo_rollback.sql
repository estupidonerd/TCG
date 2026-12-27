-- Quita las seis columnas de 20261130000000_home_brand_style (se pierden los
-- colores e interruptores elegidos). Correr ANTES del rollback de home_brand si
-- se van a quitar las dos.
begin;
alter table public.game_settings
  drop column if exists logo_horizontal_paint_dark,
  drop column if exists logo_vertical_paint_dark,
  drop column if exists home_icon_paint_dark,
  drop column if exists home_banner_color,
  drop column if exists home_banner_dark_distinct,
  drop column if exists home_banner_color_dark;
commit;
notify pgrst, 'reload schema';
