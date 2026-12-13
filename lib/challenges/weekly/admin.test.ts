import test from "node:test";
import assert from "node:assert/strict";
import { adminWeeklyError, chosenByLabel, parseCardId, parseWeekStart, parseWeeklyBonus } from "./admin.ts";

test("el bono: entero de 0 a 10000", () => {
  assert.deepEqual(parseWeeklyBonus(150), { ok: true, bonus: 150 });
  assert.deepEqual(parseWeeklyBonus(0), { ok: true, bonus: 0 });
  assert.deepEqual(parseWeeklyBonus(10000), { ok: true, bonus: 10000 });
  assert.equal(parseWeeklyBonus(-1).ok, false);
  assert.equal(parseWeeklyBonus(10001).ok, false);
  assert.equal(parseWeeklyBonus(1.5).ok, false);
  assert.equal(parseWeeklyBonus(Number.NaN).ok, false);
  assert.equal(parseWeeklyBonus("150").ok, false);
});

test("la semana tiene que ser un jueves de verdad", () => {
  assert.equal(parseWeekStart("2026-12-24"), "2026-12-24"); // jueves
  assert.equal(parseWeekStart("2026-12-23"), null); // miércoles
  assert.equal(parseWeekStart("2026-12-27"), null); // domingo
  assert.equal(parseWeekStart("2026-02-30"), null); // no existe
  assert.equal(parseWeekStart("24/12/2026"), null);
  assert.equal(parseWeekStart(20261224), null);
});

test("la carta: un id válido, o null para elegir al azar", () => {
  assert.deepEqual(parseCardId(null), { ok: true, cardId: null });
  assert.deepEqual(parseCardId("3f2b8f0e-1c5a-4a52-9d6e-0a1b2c3d4e5f"), { ok: true, cardId: "3f2b8f0e-1c5a-4a52-9d6e-0a1b2c3d4e5f" });
  assert.deepEqual(parseCardId("no-es-un-id"), { ok: false });
  assert.deepEqual(parseCardId(undefined), { ok: false });
  assert.deepEqual(parseCardId(5), { ok: false });
});

test("los errores conocidos se muestran tal cual y el resto se resume", () => {
  assert.equal(
    adminWeeklyError("Esa semana ya tiene entregas: no se puede cambiar su carta."),
    "Esa semana ya tiene entregas: no se puede cambiar su carta.",
  );
  assert.equal(adminWeeklyError("Una variante no puede ser la carta de la semana."), "Una variante no puede ser la carta de la semana.");
  assert.equal(adminWeeklyError("permission denied"), "No se pudo completar. Intenta de nuevo.");
  assert.equal(adminWeeklyError(undefined), "No se pudo completar. Intenta de nuevo.");
});

test("quién eligió la carta, en palabras", () => {
  assert.equal(chosenByLabel("admin", false), "La elegiste tú");
  assert.equal(chosenByLabel("auto", false), "Automática (al azar)");
  assert.equal(chosenByLabel(null, false), "Sin elegir: se elegirá sola");
  assert.equal(chosenByLabel(null, true), "Sin carta posible");
});
