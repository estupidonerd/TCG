// Reglas de la marca de un título: PNG o WebP con transparencia, de hasta 200 KB y 1024 x 512 px. El servidor las revisa
// leyendo el archivo (image-info.ts).
import { imageInfo, type ImageInfo } from "./image-info.ts";

export const MARK_MAX_BYTES = 200 * 1024;
export const MARK_MAX_WIDTH = 1024;
export const MARK_MAX_HEIGHT = 512;

export type MarkCheck = { ok: true; info: ImageInfo } | { ok: false; error: string };

export function checkMark(bytes: Uint8Array): MarkCheck {
  if (bytes.length > MARK_MAX_BYTES) return { ok: false, error: `La marca supera el tamaño máximo (${MARK_MAX_BYTES / 1024} KB).` };
  const info = imageInfo(bytes);
  if (!info) return { ok: false, error: "La marca tiene que ser un PNG o un WebP (no SVG)." };
  if (info.width < 1 || info.height < 1 || info.width > MARK_MAX_WIDTH || info.height > MARK_MAX_HEIGHT) {
    return { ok: false, error: `La marca puede medir hasta ${MARK_MAX_WIDTH} x ${MARK_MAX_HEIGHT} px (esta mide ${info.width} x ${info.height}).` };
  }
  if (!info.hasAlpha) return { ok: false, error: "La marca necesita fondo transparente." };
  return { ok: true, info };
}
