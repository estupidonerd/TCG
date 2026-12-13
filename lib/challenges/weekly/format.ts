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
  return joinLabels(days.map((d) => dayName(d.day)));
}

// «a», «a y b», «a, b y c».
export function joinLabels(labels: string[]): string {
  if (labels.length <= 1) return labels.join("");
  return `${labels.slice(0, -1).join(", ")} y ${labels[labels.length - 1]}`;
}

// Cuántos días de la semana ya cuentan (completados o cubiertos).
export function doneCount(days: WeekDay[]): number {
  return days.filter((d) => d.status === "completed" || d.status === "covered").length;
}

const MONTHS = ["enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre"];

// De qué semana se habla, a partir de su jueves: «10 al 16 de diciembre» o, si cruza de mes,
// «30 de diciembre al 5 de enero». Sin zona horaria del aparato.
export function weekRangeLabel(weekStart: string): string {
  const start = parts(weekStart);
  if (!start) return weekStart;
  const end = new Date(Date.UTC(start.y, start.m - 1, start.d + 6));
  const endDay = end.getUTCDate();
  const endMonth = end.getUTCMonth();
  if (endMonth === start.m - 1) return `${start.d} al ${endDay} de ${MONTHS[endMonth]}`;
  return `${start.d} de ${MONTHS[start.m - 1]} al ${endDay} de ${MONTHS[endMonth]}`;
}

// Un día en una frase para el aviso de los escudos: «sábado 19» o, si es de la semana pasada,
// «miércoles 16 (semana pasada)».
export function shieldDayLabel(day: string, weekStart: string): string {
  return day < weekStart ? `${dayName(day)} (semana pasada)` : dayName(day);
}

// Resta días a un aaaa-mm-dd (para pedir desde la semana pasada).
export function addDaysTo(day: string, delta: number): string {
  const p = parts(day);
  if (!p) return day;
  return new Date(Date.UTC(p.y, p.m - 1, p.d + delta)).toISOString().slice(0, 10);
}
