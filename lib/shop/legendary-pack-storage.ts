import "server-only";
import { randomUUID } from "node:crypto";
import type { createAdminClient } from "@/lib/supabase/admin";
import { packImageExt, packImageFileError } from "@/lib/packs/image-rules";

type AdminClient = ReturnType<typeof createAdminClient>;

// El sobre de la compra de la legendaria (2.26) vive en el mismo bucket que la imagen de los tipos de sobre (card-images), en
// su propia carpeta y con nombre único por archivo: al reemplazarla la dirección cambia (no queda una versión vieja en
// caché) y borrar la anterior es borrar un solo archivo.
const BUCKET = "card-images";
export const LEGENDARY_PACK_FOLDER = "legendary-packs";

export async function uploadLegendaryPackImage(admin: AdminClient, file: File): Promise<string> {
  const problem = packImageFileError(file);
  if (problem) throw new Error(problem);
  const path = `${LEGENDARY_PACK_FOLDER}/${randomUUID()}.${packImageExt(file.type)}`;
  const { error } = await admin.storage.from(BUCKET).upload(path, file, {
    contentType: file.type,
    cacheControl: "31536000", // un año: cada archivo tiene nombre único
    upsert: false,
  });
  if (error) throw new Error(`Error subiendo imagen: ${error.message}`);
  return admin.storage.from(BUCKET).getPublicUrl(path).data.publicUrl;
}

// Solo toca legendary-packs/ (nunca otra carpeta). Un fallo al borrar deja un archivo huérfano, nada más.
export async function removeLegendaryPackImage(admin: AdminClient, url: string | null) {
  if (!url) return;
  const marker = `/storage/v1/object/public/${BUCKET}/${LEGENDARY_PACK_FOLDER}/`;
  const index = url.indexOf(marker);
  if (index === -1) return;
  const name = url.slice(index + marker.length);
  if (name === "" || name.includes("/") || name.includes("..")) return;
  const { error } = await admin.storage.from(BUCKET).remove([`${LEGENDARY_PACK_FOLDER}/${name}`]);
  if (error) console.error("[legendaria] No se pudo borrar la imagen del sobre:", error.message);
}
