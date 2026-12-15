-- ============================================================================
-- ROLLBACK de 20261026000000_shop_external_link.sql (el botón externo de la Tienda): borra la
-- restricción y las dos columnas nuevas de game_settings (shop_link_label y shop_link_url). No toca
-- nada que existiera antes. Se pierde el texto y la dirección que el admin haya puesto.
--
-- Es seguro correrlo más de una vez. No se ejecuta automáticamente.
-- ============================================================================

begin;

alter table public.game_settings drop constraint if exists game_settings_shop_link_valid;
alter table public.game_settings drop column if exists shop_link_url;
alter table public.game_settings drop column if exists shop_link_label;

commit;
