import assert from "node:assert/strict";
import test from "node:test";
import {
  parseCollectionProgress,
  ringAriaLabel,
  ringFraction,
  ringIsComplete,
  ringLabel,
  toggleRingFilter,
} from "./progress.ts";

const ok = { set_id: "s1", slug: "principal", name: "Principal", have: 2, total: 5 };

test("lee la respuesta de la base", () => {
  assert.deepEqual(parseCollectionProgress([ok]), [ok]);
});

test("descarta lo que no tiene la forma esperada y nunca falla", () => {
  assert.deepEqual(parseCollectionProgress(null), []);
  assert.deepEqual(parseCollectionProgress({ a: 1 }), []);
  assert.deepEqual(parseCollectionProgress([null, 3, { ...ok, have: "2" }, { ...ok, total: 0 }, { ...ok, name: 1 }, ok]), [ok]);
});

test("el llenado va de 0 a 1 y nunca pasa de 1", () => {
  assert.equal(ringFraction(2, 5), 0.4);
  assert.equal(ringFraction(0, 5), 0);
  assert.equal(ringFraction(5, 5), 1);
  assert.equal(ringFraction(7, 5), 1);
  assert.equal(ringFraction(3, 0), 0);
});

test("el texto del centro es «tengo/total»", () => {
  assert.equal(ringLabel(ok), "2/5");
  assert.equal(ringLabel({ have: 3, total: 6 }), "3/6");
});

test("el anillo se completa al llegar al total", () => {
  assert.equal(ringIsComplete({ have: 4, total: 5 }), false);
  assert.equal(ringIsComplete({ have: 5, total: 5 }), true);
  assert.equal(ringIsComplete({ have: 0, total: 0 }), false);
});

test("tocar un anillo filtra y tocarlo de nuevo quita el filtro", () => {
  assert.equal(toggleRingFilter("", "s1"), "s1");
  assert.equal(toggleRingFilter("s1", "s1"), "");
  assert.equal(toggleRingFilter("s2", "s1"), "s1");
});

test("la etiqueta para lectores de pantalla lleva el nombre del grupo", () => {
  assert.equal(ringAriaLabel(ok), "Principal: 2 de 5 cartas");
});
