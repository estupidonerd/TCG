// Subida y borrado de las imágenes de una carta en Supabase Storage. Recibe el cliente por parámetro (en
// producción el de service_role, en las pruebas uno falso) y no depende de Next.

import { ALLOWED_IMAGE_MIME } from "./card-fields.ts";

export type StorageBucket = "card-images" | "card-print";

// Lo mínimo que se usa del cliente de Supabase.
export type CardAdmin = {
  storage: {
    from(bucket: StorageBucket): {
      upload(
        path: string,
        file: File,
        options: { upsert: boolean; contentType: string },
      ): PromiseLike<{ error: { message: string } | null }>;
      remove(paths: string[]): PromiseLike<{ error: { message: string } | null }>;
      getPublicUrl(path: string): { data: { publicUrl: string } };
    };
  };
  from(table: "cards"): {
    insert(row: Record<string, unknown>): PromiseLike<{
      error: { message: string; code?: string; details?: string | null } | null;
    }>;
    select(columns: string): {
      eq(
        column: string,
        value: string,
      ): {
        maybeSingle(): PromiseLike<{ data: unknown; error: { message: string } | null }>;
      };
    };
  };
};

export function extFromMime(mime: string) {
  if (mime === "image/png") return "png";
  if (mime === "image/webp") return "webp";
  return "jpg";
}

// El archivo de impresión es opcional; la imagen web es la única obligatoria.
export function hasNewFile(file: FormDataEntryValue | null): file is File {
  return file instanceof File && file.size > 0;
}

// Sube el archivo si vino uno nuevo en el form. Devuelve undefined cuando no hay archivo nuevo (el caller no
// tiene que tocar esa columna), o el valor a guardar cuando sí subió algo: una URL pública para card-images,
// o el path dentro del bucket para card-print (privado, sin URL pública estable).
export async function uploadIfPresent(
  admin: CardAdmin,
  bucket: StorageBucket,
  path: string,
  file: FormDataEntryValue | null,
  maxBytes: number,
): Promise<string | null | undefined> {
  if (!(file instanceof File) || file.size === 0) return undefined;

  if (!ALLOWED_IMAGE_MIME.includes(file.type)) {
    throw new Error(`Formato de imagen no soportado: ${file.type || "desconocido"}.`);
  }
  if (file.size > maxBytes) {
    throw new Error(
      `La imagen supera el tamaño máximo permitido (${Math.round(maxBytes / 1024 / 1024)}MB).`,
    );
  }

  const fullPath = `${path}.${extFromMime(file.type)}`;
  const { error } = await admin.storage.from(bucket).upload(fullPath, file, {
    upsert: true,
    contentType: file.type,
  });
  if (error) throw new Error(`Error subiendo imagen: ${error.message}`);

  if (bucket === "card-images") {
    // El path es siempre el mismo (upsert a propósito, para no acumular archivos huérfanos) -- sin esto, el
    // navegador (o un CDN de por medio) sigue sirviendo la imagen vieja desde caché porque la URL no cambió,
    // aunque el archivo en Storage ya se haya reemplazado.
    const publicUrl = admin.storage.from(bucket).getPublicUrl(fullPath).data.publicUrl;
    return `${publicUrl}?v=${Date.now()}`;
  }
  return fullPath;
}

// image_front_url guarda la URL pública (con ?v=...); el path dentro del bucket es lo que va después de
// /card-images/.
export function pathFromPublicUrl(url: string | null | undefined): string | null {
  if (!url) return null;
  const marker = "/card-images/";
  const index = url.indexOf(marker);
  if (index === -1) return null;
  const path = url.slice(index + marker.length).split("?")[0];
  return path ? decodeURIComponent(path) : null;
}

// Borra archivos de Storage sin romper el guardado: si falla, solo queda un archivo suelto, que es menos grave
// que perder el cambio de la carta.
export async function removeFromStorage(
  admin: CardAdmin,
  bucket: StorageBucket,
  paths: (string | null | undefined)[],
) {
  const clean = paths.filter((p): p is string => Boolean(p && p.trim()));
  if (clean.length === 0) return;
  const { error } = await admin.storage.from(bucket).remove(clean);
  if (error) console.error(`No se pudo borrar de ${bucket}:`, error.message);
}
