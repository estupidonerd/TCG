// El PDF de la guía: hasta 4 MB (Vercel corta los envíos al servidor cerca de 4,5 MB) y revisado por su CONTENIDO, no por
// el nombre del archivo ni el tipo que diga el navegador.
export const GUIDE_PDF_MAX_BYTES = 4 * 1024 * 1024;

export function guidePdfSizeError(size: number): string | null {
  if (size <= GUIDE_PDF_MAX_BYTES) return null;
  const mb = (size / 1024 / 1024).toFixed(1).replace(".", ",");
  return `El PDF pesa ${mb} MB y el tope es 4 MB. Comprímelo y vuelve a subirlo.`;
}

export function guidePdfError(bytes: Uint8Array): string | null {
  const tooBig = guidePdfSizeError(bytes.length);
  if (tooBig) return tooBig;
  const text = (from: number, to: number) => String.fromCharCode(...bytes.subarray(from, to));
  if (text(0, 5) !== "%PDF-" || !text(Math.max(0, bytes.length - 2048), bytes.length).includes("%%EOF")) {
    return "El archivo no es un PDF válido.";
  }
  return null;
}
