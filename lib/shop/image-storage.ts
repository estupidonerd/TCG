import "server-only";
import { randomUUID } from "node:crypto";
import type { createAdminClient } from "@/lib/supabase/admin";
import { BANNER_ALLOWED_MIME, BANNER_BUCKET, BANNER_CACHE_CONTROL, BANNER_MAX_BYTES } from "@/lib/challenges/types";
import { formatKb } from "@/lib/splash/types";

type AdminClient = ReturnType<typeof createAdminClient>;

const FOLDER = "shop-items";
// Otras carpetas del mismo bucket con las mismas reglas (por ejemplo, las portadas y premios de las temporadas).
export type ImageFolder = "shop-items" | "seasons" | "forge-items";
const EXTENSIONS: Record<string, string> = { "image/webp": "webp", "image/jpeg": "jpg", "image/png": "png" };

// Las imágenes de la tienda (de los artículos y la imagen especial de cada ciclo de la legendaria).
// Mismas reglas que los banners: WebP, JPG o PNG tal cual, hasta 1 MB, nombre único por archivo.
export async function uploadShopImage(admin: AdminClient, file: File, folder: ImageFolder = FOLDER): Promise<string> {
  if (!(BANNER_ALLOWED_MIME as readonly string[]).includes(file.type)) {
    throw new Error("La imagen tiene que ser WebP, JPG o PNG.");
  }
  if (file.size > BANNER_MAX_BYTES) {
    throw new Error(`La imagen pesa ${formatKb(file.size)} y el máximo es 1 MB. Comprímela o conviértela a WebP.`);
  }
  const path = `${folder}/${randomUUID()}.${EXTENSIONS[file.type]}`;
  const { error } = await admin.storage.from(BANNER_BUCKET).upload(path, file, {
    contentType: file.type,
    cacheControl: BANNER_CACHE_CONTROL,
    upsert: false,
  });
  if (error) throw new Error(`Error subiendo la imagen: ${error.message}`);
  return admin.storage.from(BANNER_BUCKET).getPublicUrl(path).data.publicUrl;
}

// Solo toca shop-items/ (nunca otra carpeta). Un fallo al borrar deja un archivo huérfano, nada más.
export async function removeShopImage(admin: AdminClient, url: string | null, folder: ImageFolder = FOLDER) {
  if (!url) return;
  const marker = `/storage/v1/object/public/${BANNER_BUCKET}/${folder}/`;
  const index = url.indexOf(marker);
  if (index === -1) return;
  const path = `${folder}/${url.slice(index + marker.length)}`;
  if (path.includes("..")) return;
  const { error } = await admin.storage.from(BANNER_BUCKET).remove([path]);
  if (error) console.error("[tienda] No se pudo borrar la imagen:", error.message);
}
