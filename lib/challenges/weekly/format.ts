// Textos y cuentas de la pantalla Semanal. Todo puro (sin React ni red) para poder probarlo.
import type { WeekDay, WeekDayStatus, WeekState } from "./types";

const LETTERS = ["D", "L", "M", "X", "J", "V", "S"]; // domingo a sábado
const WEEKDAYS = ["domingo", "lunes", "martes", "miércoles", "jueves", "viernes", "sábado"];

function parts(day: string): { y: number; m: number; d: number } | null {
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(day);
  if (!match) return null;
  return { y: Number(match[1]), m: Number(match[2]), d: Number(match[3]) };
}

function weekdayIndex(day: string): number | null {
  const p = parts(day);
  if (!p) return null;
  return new Date(Date.UTC(p.y, p.m - 1, p.d)).getUTCDay();
}

// «J» (jueves), «V», «S», «D», «L», «M», «X» (miércoles): la inicial que va sobre cada círculo.
export function dayLetter(day: string): string {
  const index = weekdayIndex(day);
  return index === null ? "" : LETTERS[index];
}

// El número del día del mes: «24».
export function dayNumber(day: string): string {
  const p = parts(day);
  return p ? String(p.d) : "";
}

// «jueves 24»: para decir de qué día se habla (sin año, sin pasar por la zona horaria del aparato).
export function dayName(day: string): string {
  const index = weekdayIndex(day);
  const p = parts(day);
  if (index === null || !p) return day;
  return `${WEEKDAYS[index]} ${p.d}`;
}

export function statusLabel(status: WeekDayStatus): string {
  switch (status) {
    case "completed":
      return "completado";
    case "covered":
      return "cubierto con un escudo";
    case "today":
      return "hoy, pendiente";
    case "missed":
      return "perdido";
    default:
      return "todavía no llega";
  }
}

// «1 día», «5 días».
export function daysLabel(n: number): string {
  return `${n} ${n === 1 ? "día" : "días"}`;
}

// El tiempo que queda de la semana: «3 d 12 h», «5 h 10 min», «12 min» o «Terminó».
export function formatTimeLeft(seconds: number): string {
  const s = Math.max(0, Math.floor(seconds));
  if (s <= 0) return "Terminó";
  const days = Math.floor(s / 86400);
  const hours = Math.floor((s % 86400) / 3600);
  const minutes = Math.floor((s % 3600) / 60);
  if (days > 0) return `${days} d ${hours} h`;
  if (hours > 0) return `${hours} h ${minutes} min`;
  return `${Math.max(1, minutes)} min`;
}

// Los días perdidos que se pueden cubrir (solo si quedan escudos).
export function coverableDays(state: Pick<WeekState, "days" | "shields">): WeekDay[] {
  if (state.shields <= 0) return [];
  return state.days.filter((d) => d.status === "missed");
}

export function missedDays(days: WeekDay[]): WeekDay[] {
  return days.filter((d) => d.status === "missed");
}

// Cuántos días de la semana ya cuentan (completados o cubiertos).
export function doneCount(days: WeekDay[]): number {
  return days.filter((d) => d.status === "completed" || d.status === "covered").length;
}

// Los errores de use_shield ya vienen en español de la base; el resto (red, permisos) se
// resume en un mensaje simple.
const KNOWN_ERRORS = [
  "Solo puedes cubrir días que ya pasaron.",
  "Solo puedes cubrir días de esta semana.",
  "Ese día ya lo completaste.",
  "Ese día ya está cubierto.",
  "No tienes escudos.",
  "Elige el día que quieres cubrir.",
  "Necesitas iniciar sesión.",
];

export function weeklyErrorText(message: string | null | undefined): string {
  const text = (message ?? "").trim();
  const known = KNOWN_ERRORS.find((k) => text.includes(k));
  return known ?? "No se pudo completar. Intenta de nuevo.";
}
