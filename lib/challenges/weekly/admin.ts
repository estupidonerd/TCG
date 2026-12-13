// Semana: lo que comparten la pantalla del admin y sus acciones (límite del bono, lectura de
// los datos que llegan del navegador y textos de los errores de la base).
import type { Rarity } from "@/lib/supabase/types";

export const WEEKLY_BONUS_LIMITS = { min: 0, max: 10000 } as const;

// El bono semanal: un entero de 0 a 10000 (los mismos límites que revisa la base). 0 = solo la
// carta.
export function parseWeeklyBonus(value: unknown): { ok: true; bonus: number } | { ok: false; error: string } {
  if (typeof value !== "number" || !Number.isInteger(value)) {
    return { ok: false, error: "El bono tiene que ser un número entero." };
  }
  if (value < WEEKLY_BONUS_LIMITS.min || value > WEEKLY_BONUS_LIMITS.max) {
    return { ok: false, error: `El bono va de ${WEEKLY_BONUS_LIMITS.min} a ${WEEKLY_BONUS_LIMITS.max}.` };
  }
  return { ok: true, bonus: value };
}

// Una semana siempre es su jueves (aaaa-mm-dd).
export function parseWeekStart(value: unknown): string | null {
  if (typeof value !== "string") return null;
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(value);
  if (!match) return null;
  const date = new Date(Date.UTC(Number(match[1]), Number(match[2]) - 1, Number(match[3])));
  if (Number.isNaN(date.getTime()) || date.toISOString().slice(0, 10) !== value) return null;
  return date.getUTCDay() === 4 ? value : null;
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

// La carta que se fija: un id, o null para «Elegir al azar».
export function parseCardId(value: unknown): { ok: true; cardId: string | null } | { ok: false } {
  if (value === null) return { ok: true, cardId: null };
  if (typeof value === "string" && UUID.test(value)) return { ok: true, cardId: value };
  return { ok: false };
}

// Los errores de la base ya vienen en español; el resto se resume.
const KNOWN_ERRORS = [
  "Esa semana ya tiene entregas: no se puede cambiar su carta.",
  "Solo se puede cambiar la carta de la semana en curso o de las que vienen.",
  "Una variante no puede ser la carta de la semana.",
  "Esa carta está oculta.",
  "Esa carta no existe.",
  "No hay ninguna carta común o rara visible para elegir.",
  "La semana tiene que empezar un jueves.",
];

export function adminWeeklyError(message: string | undefined | null): string {
  const text = message ?? "";
  return KNOWN_ERRORS.find((known) => text.includes(known)) ?? "No se pudo completar. Intenta de nuevo.";
}

// Quién eligió la carta, en palabras.
export function chosenByLabel(chosenBy: "admin" | "auto" | null, noCardPossible: boolean): string {
  if (noCardPossible) return "Sin carta posible";
  if (chosenBy === "admin") return "La elegiste tú";
  if (chosenBy === "auto") return "Automática (al azar)";
  return "Sin elegir: se elegirá sola";
}

export const RARITY_ORDER: Rarity[] = ["comun", "rara", "epica", "legendaria"];
