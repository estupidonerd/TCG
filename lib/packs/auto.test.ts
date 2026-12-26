import test from "node:test";
import assert from "node:assert/strict";
import { hasReadyPack, nearestNextText, nextPackText, readyPacksText, type PackSchedule, readPackOffer } from "./auto.ts";

const con = (stored_count: number) => ({ stored_count }) as PackSchedule;

test("hay sobres listos solo si alguna programación tiene guardados", () => {
  assert.equal(hasReadyPack(null), false);
  assert.equal(hasReadyPack([]), false);
  assert.equal(hasReadyPack([con(0), con(0)]), false);
  assert.equal(hasReadyPack([con(0), con(2)]), true);
});

test("singular y plural", () => {
  assert.equal(readyPacksText(1), "Tienes 1 sobre listo");
  assert.equal(readyPacksText(3), "Tienes 3 sobres listos");
});

test("las mensuales dicen la fecha del juego, sin correrla a otra zona", () => {
  assert.equal(
    nextPackText({ cadence: "monthly", next_due_day: "2027-01-15", days_left: 24 }),
    "Tu próximo sobre llega el 15 de enero",
  );
  assert.equal(
    nextPackText({ cadence: "monthly", next_due_day: "2027-03-01", days_left: 1 }),
    "Tu próximo sobre llega el 1 de marzo",
  );
});

test("las de cada N días dicen cuánto falta", () => {
  const cada = (days_left: number) => nextPackText({ cadence: "every_days", next_due_day: "2027-01-01", days_left });
  assert.equal(cada(0), "Tu próximo sobre llega hoy");
  assert.equal(cada(1), "Tu próximo sobre llega mañana");
  assert.equal(cada(7), "Tu próximo sobre llega en 7 días");
});

test("sin fecha (pausada) no dice nada", () => {
  assert.equal(nextPackText({ cadence: "monthly", next_due_day: null, days_left: null }), null);
});

const semanal = (stored_count: number, next_due_at: string | null = "2026-12-29T15:00:00+00:00") =>
  ({ stored_count, cadence: "every_days", next_due_at, next_due_day: next_due_at && "2026-12-29", days_left: next_due_at && 7 }) as PackSchedule;
const mensual = (stored_count: number, next_due_at = "2027-01-15T05:00:00+00:00") =>
  ({ stored_count, cadence: "monthly", next_due_at, next_due_day: next_due_at.slice(0, 10), days_left: 24 }) as PackSchedule;

test("una sola línea con la fecha más cercana, según la cadencia de esa", () => {
  assert.equal(nearestNextText([mensual(0), semanal(0)]), "Tu próximo sobre llega en 7 días");
  assert.equal(
    nearestNextText([semanal(0), mensual(0, "2026-12-25T05:00:00+00:00")]),
    "Tu próximo sobre llega el 25 de diciembre",
  );
});

test("la línea mira todas las programaciones, tengan o no sobres listos", () => {
  assert.equal(nearestNextText([semanal(2), mensual(0)]), "Tu próximo sobre llega en 7 días");
  assert.equal(nearestNextText([mensual(1), semanal(2)]), "Tu próximo sobre llega en 7 días");
  assert.equal(nearestNextText([]), null);
});

test("una pausada no cuenta para la línea", () => {
  assert.equal(nearestNextText([semanal(0, null), mensual(0)]), "Tu próximo sobre llega el 15 de enero");
  assert.equal(nearestNextText([semanal(0, null)]), null);
});

test("una oferta de «Elegir 1 de 3» solo trae el id y el aspecto del sobre", () => {
  const offer = { id: "o1", pack_image_url: null, skin: "dorado" };
  assert.deepEqual(readPackOffer({ offer }), offer);
  // Sin oferta, el sobre se abre como siempre.
  for (const data of [{ offer: null }, {}, null, undefined, { offer: {} }]) assert.equal(readPackOffer(data), null);
});
