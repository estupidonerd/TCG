// Textos y cuentas de la pantalla Semanal. Todo puro (sin React ni red) para poder probarlo.
import type { WeekDay, WeekDayStatus } from "./types";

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

export function missedDays(days: WeekDay[]): WeekDay[] {
  return days.filter((d) => d.status === "missed");
}

// Los días que un escudo cubrió solo.
export function coveredDays(days: WeekDay[]): WeekDay[] {
  return days.filter((d) => d.status === "covered");
}

// «viernes 18 y sábado 19» / «viernes 18, sábado 19 y domingo 20».
export function joinDayNames(days: WeekDay[]): string {
  const names = days.map((d) => dayName(d.day));
  if (names.length <= 1) return names.join("");
  return `${names.slice(0, -1).join(", ")} y ${names[names.length - 1]}`;
}

// Cuántos días de la semana ya cuentan (completados o cubiertos).
export function doneCount(days: WeekDay[]): number {
  return days.filter((d) => d.status === "completed" || d.status === "covered").length;
}
