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

// ---- Limpieza de SVG por LISTA BLANCA -----------------------------------
// Un SVG puede llevar scripts, enlaces y referencias externas. Como <img> no los
// ejecuta no es un problema al mostrarlo, pero si alguien abre el archivo directo
// sí podría serlo. Una lista negra («busco cosas peligrosas») se salta con
// codificaciones (entidades HTML, tabulaciones…); por eso aquí se hace al revés:
// solo se aceptan las formas simples que necesita un ícono, y todo lo demás se
// rechaza.
//
// - Etiquetas permitidas: solo las de dibujo. Nada de <a>, <style>, <image>,
//   <use>, <set>, <animate>, <script>, <foreignObject>, <filter>, <text>…
// - Atributos: cualquier href o xlink:href, cualquier evento (onload…) y src se
//   rechazan; un url(…) solo puede apuntar a algo del mismo archivo (url(#id)).
// - Se rechazan DOCTYPE, entidades, CDATA e instrucciones de procesamiento
//   (se permite solo la declaración <?xml …?>).
// Los SVG exportados por editores (Illustrator, Inkscape) suelen traer etiquetas
// extra: hay que exportarlos «limpios/optimizados» (por ejemplo con SVGO).
const ALLOWED_TAGS = new Set([
  "svg", "g", "path", "circle", "ellipse", "rect", "line", "polyline", "polygon",
  "defs", "lineargradient", "radialgradient", "stop", "clippath", "mask", "pattern",
  "title", "desc",
]);

const FORBIDDEN_ATTRS = new Set(["src", "xml:base", "action", "formaction", "srcset"]);

function decodeEntities(value: string): string {
  return value
    .replace(/&#x([0-9a-f]+);?/gi, (_, h: string) => String.fromCodePoint(parseInt(h, 16) || 32))
    .replace(/&#(\d+);?/g, (_, d: string) => String.fromCodePoint(parseInt(d, 10) || 32));
}

// Devuelve el motivo del rechazo, o null si el SVG pasa la lista blanca.
export function unsafeSvgReason(text: string): string | null {
  let i = 0;
  let sawSvg = false;
  while ((i = text.indexOf("<", i)) !== -1) {
    // Comentarios: se saltan.
    if (text.startsWith("<!--", i)) {
      const end = text.indexOf("-->", i + 4);
      if (end === -1) return "un comentario sin cerrar";
      i = end + 3;
      continue;
    }
    // <?xml …?> sí; cualquier otra instrucción (por ejemplo xml-stylesheet) no.
    if (text.startsWith("<?", i)) {
      if (!/^<\?xml[\s?]/i.test(text.slice(i, i + 8))) return "una instrucción de procesamiento";
      const end = text.indexOf("?>", i + 2);
      if (end === -1) return "una declaración sin cerrar";
      i = end + 2;
      continue;
    }
    if (text.startsWith("<!", i)) return "un DOCTYPE, una entidad o un CDATA";

    // Una etiqueta: se lee hasta su «>» respetando las comillas.
    let j = i + 1;
    let quote = "";
    while (j < text.length) {
      const c = text[j];
      if (quote) {
        if (c === quote) quote = "";
      } else if (c === '"' || c === "'") quote = c;
      else if (c === ">") break;
      j++;
    }
    if (j >= text.length) return "una etiqueta sin cerrar";
    const tag = text.slice(i, j + 1);
    i = j + 1;

    const nameMatch = tag.match(/^<\/?\s*([^\s/>]+)/);
    if (!nameMatch) return "una etiqueta que no se entiende";
    const name = nameMatch[1].toLowerCase();
    if (!ALLOWED_TAGS.has(name)) return `una etiqueta no permitida (<${nameMatch[1]}>)`;
    if (name === "svg" && !tag.startsWith("</")) sawSvg = true;

    const rest = tag.slice(nameMatch[0].length, tag.endsWith("/>") ? -2 : -1);
    const attrs = rest.matchAll(/([^\s=/"'>]+)(?:\s*=\s*("[^"]*"|'[^']*'|[^\s>]+))?/g);
    for (const attr of attrs) {
      const attrName = attr[1].toLowerCase();
      const raw = attr[2] ?? "";
      const value = decodeEntities(raw.replace(/^["']|["']$/g, ""));
      if (attrName === "href" || attrName.endsWith(":href")) return "un enlace (href)";
      if (attrName.startsWith("on")) return `un evento (${attr[1]})`;
      if (FORBIDDEN_ATTRS.has(attrName)) return `un atributo no permitido (${attr[1]})`;
      // Un url(…) solo puede apuntar a algo del mismo archivo.
      for (const ref of value.matchAll(/url\s*\(\s*["']?\s*([^)"']*)/gi)) {
        if (!ref[1].trim().startsWith("#")) return "una referencia a otra dirección (url)";
      }
      if (/@import/i.test(value)) return "un @import";
      if (/j\s*a\s*v\s*a\s*s\s*c\s*r\s*i\s*p\s*t\s*:|data\s*:/i.test(value)) return "un enlace javascript: o data:";
    }
  }
  if (!sawSvg) return "contenido que no es un SVG";
  return null;
}
