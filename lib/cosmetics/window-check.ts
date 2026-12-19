// Aviso (no bloqueo) de un cover cuyo centro no es transparente: tapa la ilustración de la carta. Se mira en el navegador
// al elegir el archivo; esta parte pura decide qué puntos mirar y qué cuenta como «opaco».
import { COVER } from "./standards.ts";

// Un punto cuenta como opaco con una opacidad de 16 (de 255) o más.
const OPAQUE_FROM = 16;
// Si más de esta parte de los puntos del centro es opaca, el cover tapa la ilustración (aprobado: 5 %).
const MAX_OPAQUE_SHARE = 0.05;
const STEP = 50;

// Los puntos que se miran: una rejilla dentro de la zona central de la ilustración.
export function artSamplePoints(): { x: number; y: number }[] {
  const a = COVER.art;
  const points: { x: number; y: number }[] = [];
  for (let y = a.y; y <= a.y + a.height; y += STEP) {
    for (let x = a.x; x <= a.x + a.width; x += STEP) points.push({ x, y });
  }
  return points;
}

export function opaqueShare(alphas: number[]): number {
  if (alphas.length === 0) return 0;
  return alphas.filter((a) => a >= OPAQUE_FROM).length / alphas.length;
}

export function centerIsTransparent(alphas: number[]): boolean {
  return opaqueShare(alphas) <= MAX_OPAQUE_SHARE;
}

export const OPAQUE_CENTER_WARNING =
  "Ojo: el centro de este cover no es transparente. Tapará la ilustración de la carta. La zona central (x 150–850, y 210–1190 px) tiene que quedar vacía.";
