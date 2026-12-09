// Lectura mínima de las dimensiones de una imagen, sin librerías: PNG, WebP y
// SVG (el formato de ícono de la moneda). Devuelve null si no se puede leer.
export type ImageSize = { width: number; height: number };

function u32be(b: Uint8Array, o: number) {
  return ((b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3]) >>> 0;
}

function ascii(b: Uint8Array, start: number, end: number) {
  return String.fromCharCode(...b.slice(start, end));
}

export function pngSize(b: Uint8Array): ImageSize | null {
  if (b.length < 24 || b[0] !== 0x89 || ascii(b, 1, 4) !== "PNG") return null;
  return { width: u32be(b, 16), height: u32be(b, 20) };
}

export function webpSize(b: Uint8Array): ImageSize | null {
  if (b.length < 30 || ascii(b, 0, 4) !== "RIFF" || ascii(b, 8, 12) !== "WEBP") return null;
  const kind = ascii(b, 12, 16);
  if (kind === "VP8 ") {
    return { width: (b[26] | (b[27] << 8)) & 0x3fff, height: (b[28] | (b[29] << 8)) & 0x3fff };
  }
  if (kind === "VP8L") {
    return {
      width: 1 + (((b[22] & 0x3f) << 8) | b[21]),
      height: 1 + (((b[24] & 0x0f) << 10) | (b[23] << 2) | ((b[22] & 0xc0) >> 6)),
    };
  }
  if (kind === "VP8X") {
    return {
      width: 1 + (b[24] | (b[25] << 8) | (b[26] << 16)),
      height: 1 + (b[27] | (b[28] << 8) | (b[29] << 16)),
    };
  }
  return null;
}

// Del SVG se toma el viewBox; si no tiene, el ancho y el alto de la etiqueta <svg>.
export function svgSize(text: string): ImageSize | null {
  const tag = text.match(/<svg\b[^>]*>/i)?.[0];
  if (!tag) return null;
  const viewBox = tag.match(/\bviewBox\s*=\s*["']\s*([-\d.eE+]+)[\s,]+([-\d.eE+]+)[\s,]+([-\d.eE+]+)[\s,]+([-\d.eE+]+)\s*["']/i);
  if (viewBox) {
    const width = Number(viewBox[3]);
    const height = Number(viewBox[4]);
    if (width > 0 && height > 0) return { width, height };
  }
  const w = tag.match(/\bwidth\s*=\s*["']\s*([\d.]+)(?:px)?\s*["']/i);
  const h = tag.match(/\bheight\s*=\s*["']\s*([\d.]+)(?:px)?\s*["']/i);
  if (w && h && Number(w[1]) > 0 && Number(h[1]) > 0) return { width: Number(w[1]), height: Number(h[1]) };
  return null;
}

// Un SVG puede llevar scripts y referencias externas. Como <img> no los ejecuta,
// pero si alguien abre el archivo directo sí podría: por eso no se aceptan.
// Devuelve el motivo del rechazo, o null si parece seguro.
export function unsafeSvgReason(text: string): string | null {
  const rules: [RegExp, string][] = [
    [/<script\b/i, "un script"],
    [/\bon[a-z]+\s*=/i, "un evento (onload, onclick…)"],
    [/javascript\s*:/i, "un enlace javascript:"],
    [/<foreignObject\b/i, "un foreignObject"],
    [/<(iframe|embed|object)\b/i, "un elemento incrustado"],
    [/<!ENTITY/i, "una entidad externa"],
    [/\b(?:xlink:)?href\s*=\s*["']\s*(?:https?:)?\/\//i, "una referencia a otra dirección"],
    [/url\(\s*["']?\s*(?:https?:)?\/\//i, "una referencia a otra dirección"],
  ];
  for (const [pattern, reason] of rules) {
    if (pattern.test(text)) return reason;
  }
  return null;
}
