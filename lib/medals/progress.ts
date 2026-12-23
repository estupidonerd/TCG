// «Por conseguir» (1.3.E): la visibilidad de una familia y el texto de su barra.
import type { MedalVisibility, PendingMedal, PlayerMedal } from "./types.ts";

export const VISIBILITY_OPTIONS: { value: MedalVisibility; label: string }[] = [
  { value: "visible", label: "Visible (con su progreso)" },
  { value: "secreta", label: "Secreta (solo el ícono hasta ganarla)" },
  { value: "oculta", label: "Oculta (no sale hasta ganarla)" },
];

// Lo mismo que hace la base con una familia nueva: con regla, visible; manual, oculta.
export const defaultVisibility = (ruleType: string | null): MedalVisibility => (ruleType ? "visible" : "oculta");

export const isVisibility = (value: string): value is MedalVisibility => VISIBILITY_OPTIONS.some((o) => o.value === value);

const number = new Intl.NumberFormat("es-CO");

// Nulo: la medalla no tiene contador («Pendiente»). La barra nunca pasa de la meta.
export function progressOf(value: number | null | undefined, target: number | null | undefined) {
  if (value === null || value === undefined || !target || target < 1) return null;
  const now = Math.max(0, Math.min(value, target));
  return { now, max: target, percent: (now / target) * 100, text: `${number.format(value)} de ${number.format(target)}` };
}

// De lo que falta: lo de familias en las que el jugador ya ganó algo va dentro de su ficha (como su siguiente nivel) y
// el resto son fichas en gris. Se emparejan por el nombre de la familia.
export function splitPending(pending: PendingMedal[], owned: Pick<PlayerMedal, "family_name">[]) {
  const names = new Set(owned.map((m) => m.family_name).filter(Boolean));
  const next = new Map<string, PendingMedal>();
  const missing: PendingMedal[] = [];
  for (const medal of pending) {
    if (names.has(medal.family_name)) next.set(medal.family_name, medal);
    else missing.push(medal);
  }
  return { next, missing };
}
