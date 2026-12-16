// Lectura y validación de lo que manda el admin sobre el marco (tarjeta de un género y editor de una
// expansión). Pura: no sube archivos ni escribe en la base, eso lo hacen los Server Actions.

import { FRAME_MODES, validHex, type FrameMode } from "./frame.ts";

// El marco va encima del arte: sin transparencia lo taparía entero, así que JPEG no sirve.
export const FRAME_MIME: Record<string, string> = { "image/png": "png", "image/webp": "webp" };
export const FRAME_MAX_BYTES = 8 * 1024 * 1024;

type Result<T> = { ok: true; value: T } | { ok: false; error: string };

// Solo se incluyen los campos que hay que escribir: apagar la casilla conserva el color guardado.
export type GenreFrameUpdate = { frame_recolor: boolean; frame_color_hex?: string };

export function parseGenreFrame(formData: FormData, id: string, name: string): Result<GenreFrameUpdate> {
  if (formData.get(`frame_recolor_${id}`) !== "on") return { ok: true, value: { frame_recolor: false } };
  const color = validHex(String(formData.get(`frame_color_${id}`) ?? "").trim());
  if (!color) return { ok: false, error: `${name}: elige el color del marco en formato #rrggbb.` };
  return { ok: true, value: { frame_recolor: true, frame_color_hex: color } };
}

export type SetFrameForm = {
  // Lo que se escribe tal cual. Lo que no aparece no se toca (cambiar de modo no borra el color ni la imagen).
  update: { frame_mode: FrameMode; frame_color_hex?: string; frame_url?: null; icon_color_hex?: string | null };
  // Imagen nueva por subir; su URL se agrega al update después de subirla.
  file: File | null;
};

export function parseSetFrame(formData: FormData, currentUrl: string | null): Result<SetFrameForm> {
  const mode = String(formData.get("frame_mode") ?? "generic");
  if (!(FRAME_MODES as readonly string[]).includes(mode)) return { ok: false, error: "Elige un tipo de marco válido." };
  const update: SetFrameForm["update"] = { frame_mode: mode as FrameMode };
  if (mode !== "own" && formData.get("frame_remove") === "on") update.frame_url = null;

  // El color de los íconos existe en todos los modos menos 'generic', donde no se toca lo guardado.
  if (mode !== "generic") {
    if (formData.get("icon_color_custom") === "on") {
      const iconColor = validHex(String(formData.get("icon_color_hex") ?? "").trim());
      if (!iconColor) return { ok: false, error: "Elige el color de los íconos en formato #rrggbb." };
      update.icon_color_hex = iconColor;
    } else {
      update.icon_color_hex = null;
    }
  }

  if (mode === "color") {
    const color = validHex(String(formData.get("frame_color_hex") ?? "").trim());
    if (!color) return { ok: false, error: "Elige el color del marco en formato #rrggbb." };
    update.frame_color_hex = color;
    return { ok: true, value: { update, file: null } };
  }

  if (mode !== "own") return { ok: true, value: { update, file: null } };

  const entry = formData.get("frame_file");
  const file = entry instanceof File && entry.size > 0 ? entry : null;
  if (file) {
    if (!FRAME_MIME[file.type]) return { ok: false, error: "El marco tiene que ser un PNG o un WebP con transparencia." };
    if (file.size > FRAME_MAX_BYTES) return { ok: false, error: "La imagen del marco supera los 8 MB." };
    return { ok: true, value: { update, file } };
  }
  if (formData.get("frame_remove") === "on" || !currentUrl) {
    return { ok: false, error: "Para usar un marco propio tienes que subir la imagen. Si no quieres marco, elige «Sin marco»." };
  }
  return { ok: true, value: { update, file: null } };
}
