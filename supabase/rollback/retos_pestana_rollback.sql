-- ============================================================================
-- ROLLBACK de 20261010000000_challenges_tab.sql: borra TODO lo nuevo de la
-- sección de retos (la tabla challenge_banners y las dos columnas nuevas de
-- game_settings, con sus restricciones). No toca nada que existiera antes.
--
-- OJO: se pierden los títulos, subtítulos y direcciones de imagen de los banners
-- y el nombre y las pestañas activas.
--
-- Las imágenes viven en Storage (bucket card-images, carpeta challenge-banners/) y
-- Supabase no deja borrar archivos con SQL. Si el admin ya subió alguna, quítalas
-- antes desde /admin/retos («Quitar imagen») o bórralas en Storage; si no, este
-- rollback se detiene sin cambiar nada y lo dice.
--
-- Es seguro correrlo más de una vez. No se ejecuta automáticamente.
-- ============================================================================

begin;

do $revisar$
begin
  if exists (
    select 1 from storage.objects
    where bucket_id = 'card-images' and name like 'challenge-banners/%'
  ) then
    raise exception 'Quedan archivos en card-images/challenge-banners/. Quítalos desde /admin/retos («Quitar imagen») o bórralos en Storage y vuelve a correr este rollback. No se cambió nada.';
  end if;
end
$revisar$;

drop table if exists public.challenge_banners;

alter table public.game_settings
  drop column if exists challenges_tabs_enabled,
  drop column if exists challenges_tab_label;

commit;
