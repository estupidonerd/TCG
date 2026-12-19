import "server-only";
import { randomUUID } from "node:crypto";
import type { createAdminClient } from "@/lib/supabase/admin";
import { readImageSize } from "./image-size";
import { COSMETIC_BUCKET, FILE_EXTENSIONS, type CosmeticFileKind } from "./standards";
import { dimensionsError, mimeError, sizeError } from "./validate";

type AdminClient = ReturnType<typeof createAdminClient>;

// Los archivos de los cosméticos van al bucket `cosmetics` (público, sin política de lectura: nadie puede listarlo) con
// un nombre uuid, para que nadie adivine la dirección de un extra que todavía no se anuncia. Solo sube el admin, con
// service_role y después de requireAdmin(). El servidor es quien manda en las medidas: lee el ancho y el alto de los
// primeros bytes del archivo y exige las medidas exactas del estándar.
export async function uploadCosmeticFile(admin: AdminClient, file: File, kind: CosmeticFileKind): Promise<string> {
  const bad = mimeError(kind, file.type) ?? sizeError(file.size);
  if (bad) throw new Error(bad);
  const bytes = new Uint8Array(await file.arrayBuffer());
  const info = readImageSize(bytes);
  if (!info) throw new Error("No se pudo leer la imagen. Usa un PNG, WebP o JPG válido.");
  const wrongSize = dimensionsError(kind, info.width, info.height);
  if (wrongSize) throw new Error(wrongSize);

  const path = `${randomUUID()}.${FILE_EXTENSIONS[file.type]}`;
  const { error } = await admin.storage.from(COSMETIC_BUCKET).upload(path, bytes, {
    contentType: file.type,
    // El nombre es único por archivo: nunca cambia su contenido, así que se puede guardar un año.
    cacheControl: "31536000",
    upsert: false,
  });
  if (error) throw new Error(`Error subiendo el archivo: ${error.message}`);
  return admin.storage.from(COSMETIC_BUCKET).getPublicUrl(path).data.publicUrl;
}

const MARKER = `/storage/v1/object/public/${COSMETIC_BUCKET}/`;

function pathOf(url: string | null): string | null {
  if (!url) return null;
  const index = url.indexOf(MARKER);
  if (index === -1) return null;
  const path = url.slice(index + MARKER.length);
  return path === "" || path.includes("..") || path.includes("/") ? null : path;
}

// Borra del bucket los archivos que ya no usa ningún cosmético (un archivo que otro cosmético todavía usa se queda).
// Un fallo al borrar solo deja un archivo huérfano.
export async function removeUnusedCosmeticFiles(admin: AdminClient, urls: (string | null)[]): Promise<void> {
  const candidates = [...new Set(urls.filter((u): u is string => !!u))];
  if (candidates.length === 0) return;
  const stillUsed = new Set<string>();
  for (const column of ["cover_url", "mat_url", "back_url", "preview_url"] as const) {
    const { data } = await admin.from("cosmetics").select(column).in(column, candidates);
    for (const row of (data ?? []) as unknown as Record<string, string | null>[]) {
      if (row[column]) stillUsed.add(row[column]!);
    }
  }
  const paths = candidates.filter((u) => !stillUsed.has(u)).map(pathOf).filter((p): p is string => !!p);
  if (paths.length === 0) return;
  const { error } = await admin.storage.from(COSMETIC_BUCKET).remove(paths);
  if (error) console.error("[cosméticos] No se pudieron borrar archivos:", error.message);
}

// Borra del bucket archivos recién subidos cuando algo falló después (sin mirar si algún cosmético los usa: son nuevos).
export async function removeNewCosmeticFiles(admin: AdminClient, urls: (string | null)[]): Promise<void> {
  const paths = urls.map(pathOf).filter((p): p is string => !!p);
  if (paths.length === 0) return;
  const { error } = await admin.storage.from(COSMETIC_BUCKET).remove(paths);
  if (error) console.error("[cosméticos] No se pudieron borrar archivos nuevos:", error.message);
}
