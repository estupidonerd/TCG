// Quién ve el recorrido de bienvenida por sí solo. Puro.
import type { AccessMode } from "../access/constants.ts";

// El cierre de la beta: solo las cuentas creadas después son «nuevas».
export const BETA_CLOSED_AT = "2026-11-30T23:59:59.999-05:00";

export function isNewAccount(createdAt: string | null | undefined): boolean {
  if (!createdAt) return false;
  return Date.parse(createdAt) > Date.parse(BETA_CLOSED_AT);
}

// Solo con el juego en «Abierto» (ni en «Aviso» ni en «Cerrado»), cuenta nueva y sin haberlo visto. seen null = no se
// pudo saber: mejor no mostrarlo.
export function shouldShowTour(input: { accessMode: AccessMode; createdAt: string | null | undefined; seen: boolean | null }): boolean {
  return input.accessMode === "open" && input.seen === false && isNewAccount(input.createdAt);
}
