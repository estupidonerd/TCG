-- ============================================================================
-- ROLLBACK de 20261102000000_card_images_no_listing: recrea la política que deja listar card-images.
-- Se puede correr más de una vez. No toca archivos ni datos.
--
-- Ojo: reabre el listado público del bucket (cualquiera, incluso sin sesión, vería los ids de las cartas secretas e
-- inactivas por las rutas de sus imágenes). Úsalo solo si una pantalla se rompe y no hay otra salida inmediata.
-- ============================================================================

begin;

drop policy if exists card_images_select_public on storage.objects;
create policy card_images_select_public
  on storage.objects for select
  to anon, authenticated
  using (bucket_id = 'card-images');

commit;
