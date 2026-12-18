-- ============================================================================
-- STORAGE: nadie puede LISTAR los archivos del bucket card-images.
--
-- La política card_images_select_public (SELECT en storage.objects para anon y authenticated, bucket_id = 'card-images')
-- deja que cualquiera, incluso sin sesión, liste el bucket con el endpoint «list» de Storage. Las rutas llevan el id de
-- cada carta (<id>/image-front.<ext>), así que se descubrirían las imágenes de cartas secretas e inactivas aunque la
-- tabla cards ya esté cerrada (20261101000000_card_read_lockdown).
--
-- Quitarla NO rompe las imágenes: card-images es un bucket PÚBLICO (public = true) y el endpoint de las URL públicas
-- (/storage/v1/object/public/card-images/...) no usa esta política. Ninguna pantalla lista ni descarga de card-images con
-- una sesión: la subida y el borrado los hace el admin con service_role, que no pasa por RLS.
--
-- No se toca nada más: currency_select_public (iconos de moneda) queda igual, card-print sigue sin políticas.
-- Esta migración es independiente de la de lectura de cartas (pueden correr en cualquier orden), pero la regla de
-- CLAUDE.md pide las dos antes del push.
--
-- La huella del esquema (huella-esquema.sql) solo mira el esquema public: esta migración NO cambia ninguna de sus filas.
-- Para comprobarla se usa la consulta de políticas de storage.objects de los pasos de la pieza.
-- Rollback: supabase/rollback/card_images_listado_rollback.sql
-- No se ejecutó automáticamente: pegar en el SQL Editor de Supabase (primero en Pruebas).
-- ============================================================================

begin;

drop policy if exists card_images_select_public on storage.objects;

-- ----------------------------------------------------------------------------
-- Autoverificación: si algo falla, se deshace todo.
-- ----------------------------------------------------------------------------
do $verificar$
declare
  v_otras text;
begin
  if exists (
    select 1 from pg_policies
    where schemaname = 'storage' and tablename = 'objects' and policyname = 'card_images_select_public'
  ) then
    raise exception 'card_images_select_public sigue existiendo. Se deshace todo.';
  end if;

  -- Las imágenes se sirven por su URL pública: el bucket tiene que seguir siendo público.
  if not exists (select 1 from storage.buckets where id = 'card-images' and public) then
    raise exception 'El bucket card-images no es público: sin la política, las imágenes dejarían de verse. Se deshace todo.';
  end if;

  -- Si alguien creó a mano (desde el panel) otra política que también deja leer card-images, se avisa: seguiría
  -- permitiendo listar el bucket.
  select string_agg(policyname || ' (' || cmd || ' para ' || array_to_string(roles, ',') || ')', ', ')
    into v_otras
  from pg_policies
  where schemaname = 'storage' and tablename = 'objects'
    and cmd in ('SELECT', 'ALL')
    and (coalesce(qual, '') like '%card-images%' or coalesce(qual, '') = 'true');
  if v_otras is not null then
    raise notice 'Ojo: quedan otras políticas de storage.objects que podrían dejar listar card-images: %. Revísalas.', v_otras;
  end if;
end
$verificar$;

commit;
