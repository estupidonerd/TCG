-- Quita las ocho columnas del Home y la barra (20261129000000_home_brand). Se
-- pierden las direcciones guardadas; los archivos siguen en card-images/site.
-- Correr DESPUÉS de volver a publicar el código anterior (o aceptar que el Home
-- salga solo con sus respaldos, que es lo que hace sin estas columnas).
begin;
alter table public.game_settings
  drop column if exists brand_logo_vertical_url,
  drop column if exists brand_logo_horizontal_url,
  drop column if exists home_banner_text,
  drop column if exists home_icon_url,
  drop column if exists home_card_collection_url,
  drop column if exists home_card_arcade_url,
  drop column if exists home_card_market_url,
  drop column if exists home_card_workshop_url;
commit;
notify pgrst, 'reload schema';
