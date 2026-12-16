-- Rollback de los marcos completos (20261030000000_card_frames.sql y 20261031000000_card_set_icon_color.sql):
-- borra las 6 columnas nuevas y con ellas sus 4 CHECK. Sirve aunque solo se haya corrido la primera migración.
-- Se pierde la configuración de marcos (colores, modos y la URL del marco propio). Las imágenes subidas quedan en
-- Storage (card-images/card-sets/), sin que nada las use. No toca ninguna otra columna.
-- Primero se vuelve a desplegar el código anterior y después se corre esto: el código nuevo lee estas columnas.
-- Se puede correr más de una vez.

begin;

alter table public.genres
  drop column if exists frame_recolor,
  drop column if exists frame_color_hex;

alter table public.card_sets
  drop column if exists frame_mode,
  drop column if exists frame_color_hex,
  drop column if exists frame_url,
  drop column if exists icon_color_hex;

commit;
