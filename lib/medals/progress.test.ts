import { describe, it } from "node:test";
import assert from "node:assert/strict";
import { defaultVisibility, isVisibility, progressOf, splitPending } from "./progress.ts";
import type { PendingMedal } from "./types.ts";

describe("visibilidad de una familia", () => {
  it("por defecto: con regla visible, manual oculta", () => {
    assert.equal(defaultVisibility("card_count"), "visible");
    assert.equal(defaultVisibility(""), "oculta");
    assert.equal(defaultVisibility(null), "oculta");
  });

  it("solo admite los tres modos", () => {
    assert.ok(isVisibility("secreta"));
    assert.ok(!isVisibility("otra"));
  });
});

describe("progreso", () => {
  it("escribe la cifra sobre la meta", () => {
    assert.deepEqual(progressOf(37, 50), { now: 37, max: 50, percent: 74, text: "37 de 50" });
    assert.equal(progressOf(0, 3)?.text, "0 de 3");
  });

  it("la barra no pasa de la meta aunque la cifra sí", () => {
    const p = progressOf(60, 50);
    assert.equal(p?.now, 50);
    assert.equal(p?.percent, 100);
  });

  it("sin contador no hay barra", () => {
    assert.equal(progressOf(null, null), null);
    assert.equal(progressOf(3, null), null);
    assert.equal(progressOf(null, 5), null);
  });
});

describe("lo que falta", () => {
  const pending = (family_name: string) => ({ family_name, name: family_name }) as PendingMedal;

  it("separa el siguiente nivel de lo que ya tiene de las familias sin nada ganado", () => {
    const { next, missing } = splitPending([pending("Destructor"), pending("Racha")], [{ family_name: "Destructor" }]);
    assert.deepEqual([...next.keys()], ["Destructor"]);
    assert.deepEqual(missing.map((m) => m.family_name), ["Racha"]);
  });

  it("una medalla sin familia no empareja nada", () => {
    const { next, missing } = splitPending([pending("Racha")], [{ family_name: null }]);
    assert.equal(next.size, 0);
    assert.equal(missing.length, 1);
  });
});
