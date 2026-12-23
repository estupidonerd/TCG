// Lee de los BYTES de un archivo qué imagen es y cuánto mide, sin fiarse del nombre ni del tipo que declare el navegador.
// Solo PNG y WebP (lo que admite una marca de título); cualquier otra cosa, incluido un SVG, devuelve null.
export type ImageInfo = { type: "image/png" | "image/webp"; width: number; height: number; hasAlpha: boolean };

const text = (b: Uint8Array, start: number, length: number) => String.fromCharCode(...b.subarray(start, start + length));
const be32 = (b: Uint8Array, i: number) => b[i] * 0x1000000 + (b[i + 1] << 16) + (b[i + 2] << 8) + b[i + 3];
const le16 = (b: Uint8Array, i: number) => b[i] | (b[i + 1] << 8);
const le24 = (b: Uint8Array, i: number) => le16(b, i) | (b[i + 2] << 16);

function png(b: Uint8Array): ImageInfo | null {
  if (b.length < 33 || text(b, 1, 3) !== "PNG" || b[0] !== 0x89 || text(b, 12, 4) !== "IHDR") return null;
  const colorType = b[25];
  let hasAlpha = colorType === 4 || colorType === 6;
  // Sin canal alfa propio, la transparencia va en un bloque tRNS antes de los datos.
  for (let i = 8; !hasAlpha && i + 12 <= b.length; i += 12 + be32(b, i)) {
    const chunk = text(b, i + 4, 4);
    if (chunk === "tRNS") hasAlpha = true;
    if (chunk === "IDAT") break;
  }
  return { type: "image/png", width: be32(b, 16), height: be32(b, 20), hasAlpha };
}

function webp(b: Uint8Array): ImageInfo | null {
  if (b.length < 30 || text(b, 0, 4) !== "RIFF" || text(b, 8, 4) !== "WEBP") return null;
  const chunk = text(b, 12, 4);
  if (chunk === "VP8X") {
    return { type: "image/webp", width: le24(b, 24) + 1, height: le24(b, 27) + 1, hasAlpha: (b[20] & 0x10) !== 0 };
  }
  if (chunk === "VP8L" && b[20] === 0x2f) {
    const bits = le16(b, 21) + le16(b, 23) * 0x10000;
    return { type: "image/webp", width: (bits & 0x3fff) + 1, height: ((bits >>> 14) & 0x3fff) + 1, hasAlpha: ((bits >>> 28) & 1) === 1 };
  }
  if (chunk === "VP8 ") {
    return { type: "image/webp", width: le16(b, 26) & 0x3fff, height: le16(b, 28) & 0x3fff, hasAlpha: false };
  }
  return null;
}

export function imageInfo(bytes: Uint8Array): ImageInfo | null {
  return png(bytes) ?? webp(bytes);
}
