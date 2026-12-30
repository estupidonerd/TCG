// Aviso (no bloqueo) de un ícono de medalla sin transparencia: como silueta («Sin título») se vería como una mancha plana.
// Se mira en el navegador al elegir el archivo; esta parte es pura.

export const NO_TRANSPARENCY_WARNING =
  "Ojo: este archivo no tiene transparencia. Como «Sin título» se verá como una mancha plana. Usa un PNG o WebP con el detalle transparente.";

// rgba: los datos de getImageData, 4 por punto. Basta un punto que no sea del todo opaco (con margen para el ruido).
export function hasTransparency(rgba: ArrayLike<number>): boolean {
  for (let i = 3; i < rgba.length; i += 4) if (rgba[i] < 250) return true;
  return false;
}
