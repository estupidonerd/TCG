import "server-only";
import { randomUUID } from "node:crypto";
import type { createAdminClient } from "@/lib/supabase/admin";
import { medalIconExt, medalIconFileError } from "./icon-rules";
import { checkMark, MARK_MAX_BYTES } from "./mark-rules";

type AdminClient = ReturnType<typeof createAdminClient>;

// El ícono de una medalla vive en el bucket público card-images, en su propia carpeta y con nombre único por archivo:
// al reemplazarlo la dirección cambia (no queda una versión vieja en caché) y borrar el anterior es borrar un solo archivo.
const BUCKET = "card-images";
export const MEDAL_ICON_FOLDER = "medals";

export async function uploadMedalIcon(admin: AdminClient, file: File): Promise<string> {
  const problem = medalIconFileError(file);
  if (problem) throw new Error(problem);
  const path = `${MEDAL_ICON_FOLDER}/${randomUUID()}.${medalIconExt(file.type)}`;
  const { error } = await admin.storage.from(BUCKET).upload(path, file, {
    contentType: file.type,
    cacheControl: "31536000", // un año: cada archivo tiene nombre único
    upsert: false,
  });
  if (error) throw new Error(`Error subiendo el ícono: ${error.message}`);
  return admin.storage.from(BUCKET).getPublicUrl(path).data.publicUrl;
}

// La marca de un título va en la misma carpeta. La extensión y el tipo salen de lo que se LEYÓ del archivo.
export async function uploadMedalMark(admin: AdminClient, file: File): Promise<string> {
  if (file.size > MARK_MAX_BYTES) throw new Error(`La marca supera el tamaño máximo (${MARK_MAX_BYTES / 1024} KB).`);
  const bytes = new Uint8Array(await file.arrayBuffer());
  const check = checkMark(bytes);
  if (!check.ok) throw new Error(check.error);
  const path = `${MEDAL_ICON_FOLDER}/${randomUUID()}.${medalIconExt(check.info.type)}`;
  const { error } = await admin.storage.from(BUCKET).upload(path, bytes, {
    contentType: check.info.type,
    cacheControl: "31536000",
    upsert: false,
  });
  if (error) throw new Error(`Error subiendo la marca: ${error.message}`);
  return admin.storage.from(BUCKET).getPublicUrl(path).data.publicUrl;
}

// Solo toca medals/ (nunca otra carpeta). Un fallo al borrar deja un archivo huérfano, nada más.
export async function removeMedalIcon(admin: AdminClient, url: string | null) {
  if (!url) return;
  const marker = `/storage/v1/object/public/${BUCKET}/${MEDAL_ICON_FOLDER}/`;
  const index = url.indexOf(marker);
  if (index === -1) return;
  const name = url.slice(index + marker.length);
  if (name === "" || name.includes("/") || name.includes("..")) return;
  const { error } = await admin.storage.from(BUCKET).remove([`${MEDAL_ICON_FOLDER}/${name}`]);
  if (error) console.error("[medallas] No se pudo borrar el ícono:", error.message);
}
