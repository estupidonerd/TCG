// Reglas del ícono de una medalla (1.3): PNG, JPG o WebP de hasta 3 MB. Se muestra TAL CUAL es (cuadrado o con el aspect
// ratio propio del PNG que se suba): sin recorte circular y sin bordes redondeados. No se validan las medidas.
export const MEDAL_ICON_MAX_BYTES = 3 * 1024 * 1024;
export const MEDAL_ICON_MIME = ["image/png", "image/jpeg", "image/webp"] as const;
export const MEDAL_ICON_RECOMMENDED = "512 × 512 px (cuadrado), PNG con fondo transparente";

export function medalIconExt(mime: string): "png" | "webp" | "jpg" {
  if (mime === "image/png") return "png";
  if (mime === "image/webp") return "webp";
  return "jpg";
}

// El error de un archivo que no cumple, o null si está bien.
export function medalIconFileError(file: { type: string; size: number }): string | null {
  if (!(MEDAL_ICON_MIME as readonly string[]).includes(file.type)) {
    return `Formato de imagen no soportado: ${file.type || "desconocido"}. Usa PNG, JPG o WebP.`;
  }
  if (file.size > MEDAL_ICON_MAX_BYTES) {
    return `El ícono supera el tamaño máximo permitido (${Math.round(MEDAL_ICON_MAX_BYTES / 1024 / 1024)} MB).`;
  }
  return null;
}
