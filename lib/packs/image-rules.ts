// Reglas de la imagen de un sobre, compartidas por /admin/sobres (imagen de cada tipo de sobre) y por el sobre de la compra de
// la legendaria (2.26): mismos formatos y mismo peso máximo; sin validar medidas (se dibuja con object-cover).
export const PACK_IMAGE_MAX_BYTES = 8 * 1024 * 1024;
export const PACK_IMAGE_MIME = ["image/png", "image/jpeg", "image/webp"] as const;

// Medidas recomendadas (no se exigen): el sobre se dibuja a 192 × 256 y 240 × 320 px (3:4) con object-cover.
export const PACK_IMAGE_RECOMMENDED = "720 × 960 px (3:4)";

export function packImageExt(mime: string): "png" | "webp" | "jpg" {
  if (mime === "image/png") return "png";
  if (mime === "image/webp") return "webp";
  return "jpg";
}

// El error de un archivo que no cumple, o null si está bien. Mismos textos que /admin/sobres.
export function packImageFileError(file: { type: string; size: number }): string | null {
  if (!(PACK_IMAGE_MIME as readonly string[]).includes(file.type)) {
    return `Formato de imagen no soportado: ${file.type || "desconocido"}.`;
  }
  if (file.size > PACK_IMAGE_MAX_BYTES) {
    return `La imagen supera el tamaño máximo permitido (${Math.round(PACK_IMAGE_MAX_BYTES / 1024 / 1024)}MB).`;
  }
  return null;
}

// El orden del sobre cuando no tiene imagen propia (el mismo de /canjear): a) la imagen propia (la del tipo de sobre o la del
// ciclo de la legendaria), b) la imagen base de /admin/sitio/ajustes (game_settings.pack_image_url), c) el degradado violeta y rojo
// con emoji. La base de datos entrega ya resuelto a) o b); esto sirve para dibujar la vista previa del admin.
export type PackImageSource = "own" | "base" | "gradient";

export function resolvePackImage(own: string | null | undefined, base: string | null | undefined): { url: string | null; source: PackImageSource } {
  const a = own?.trim() ? own : null;
  if (a) return { url: a, source: "own" };
  const b = base?.trim() ? base : null;
  if (b) return { url: b, source: "base" };
  return { url: null, source: "gradient" };
}

// El mismo orden cuando alguna imagen no carga: la que falló se salta (propia, luego base, luego el degradado).
export function nextPackImage(own: string | null | undefined, base: string | null | undefined, failed: ReadonlySet<string>) {
  return resolvePackImage(own && failed.has(own) ? null : own, base && failed.has(base) ? null : base);
}
