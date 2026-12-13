import test from "node:test";
import assert from "node:assert/strict";
import {
  coverableDays,
  dayLetter,
  dayName,
  dayNumber,
  daysLabel,
  doneCount,
  formatTimeLeft,
  statusLabel,
  weeklyErrorText,
} from "./format.ts";
import type { WeekDay } from "./types.ts";

// 2026-12-24 es jueves.
const WEEK: WeekDay[] = [
  { day: "2026-12-24", status: "completed" },
  { day: "2026-12-25", status: "covered" },
  { day: "2026-12-26", status: "missed" },
  { day: "2026-12-27", status: "today" },
  { day: "2026-12-28", status: "future" },
  { day: "2026-12-29", status: "future" },
  { day: "2026-12-30", status: "future" },
];

test("las iniciales de la semana van de jueves a miércoles", () => {
  assert.equal(WEEK.map((d) => dayLetter(d.day)).join(""), "JVSDLMX");
});

test("el número y el nombre del día salen sin zona horaria del aparato", () => {
  assert.equal(dayNumber("2026-12-24"), "24");
  assert.equal(dayNumber("2026-01-05"), "5");
  assert.equal(dayName("2026-12-24"), "jueves 24");
  assert.equal(dayName("2026-12-30"), "miércoles 30");
  assert.equal(dayName("no es fecha"), "no es fecha");
  assert.equal(dayLetter("no es fecha"), "");
});

test("la racha en singular y plural", () => {
  assert.equal(daysLabel(0), "0 días");
  assert.equal(daysLabel(1), "1 día");
  assert.equal(daysLabel(7), "7 días");
});

test("el tiempo que queda de la semana", () => {
  assert.equal(formatTimeLeft(302400), "3 d 12 h");
  assert.equal(formatTimeLeft(5 * 3600 + 10 * 60), "5 h 10 min");
  assert.equal(formatTimeLeft(12 * 60), "12 min");
  assert.equal(formatTimeLeft(20), "1 min");
  assert.equal(formatTimeLeft(0), "Terminó");
  assert.equal(formatTimeLeft(-5), "Terminó");
});

test("los días que se pueden cubrir: solo los perdidos y solo si quedan escudos", () => {
  assert.deepEqual(coverableDays({ days: WEEK, shields: 1 }).map((d) => d.day), ["2026-12-26"]);
  assert.deepEqual(coverableDays({ days: WEEK, shields: 0 }), []);
});

test("los días que cuentan son los completados y los cubiertos", () => {
  assert.equal(doneCount(WEEK), 2);
});

test("el nombre de cada estado para quien usa lector de pantalla", () => {
  assert.equal(statusLabel("completed"), "completado");
  assert.equal(statusLabel("covered"), "cubierto con un escudo");
  assert.equal(statusLabel("future"), "todavía no llega");
});

test("los errores conocidos se muestran tal cual y el resto se resume", () => {
  assert.equal(weeklyErrorText("Ese día ya está cubierto."), "Ese día ya está cubierto.");
  assert.equal(weeklyErrorText("No tienes escudos."), "No tienes escudos.");
  assert.equal(weeklyErrorText("permission denied for function use_shield"), "No se pudo completar. Intenta de nuevo.");
  assert.equal(weeklyErrorText(null), "No se pudo completar. Intenta de nuevo.");
});
