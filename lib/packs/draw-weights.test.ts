import { test } from "node:test";
import assert from "node:assert/strict";
import { parseDrawWeights } from "./draw-weights.ts";

test("acepta los valores por defecto y los bordes", () => {
  assert.deepEqual(parseDrawWeights(0.2, 3), { ok: true, weights: { variant: 0.2, weekly: 3 } });
  assert.deepEqual(parseDrawWeights(0, 1), { ok: true, weights: { variant: 0, weekly: 1 } });
  assert.deepEqual(parseDrawWeights(1, 10), { ok: true, weights: { variant: 1, weekly: 10 } });
});

test("acepta texto, también con coma decimal", () => {
  assert.deepEqual(parseDrawWeights("0,2", " 3 "), { ok: true, weights: { variant: 0.2, weekly: 3 } });
  assert.deepEqual(parseDrawWeights("0.25", "2.5"), { ok: true, weights: { variant: 0.25, weekly: 2.5 } });
});

test("rechaza el peso de las variantes fuera de 0 a 1", () => {
  for (const bad of [-0.01, 1.01, 5]) {
    const result = parseDrawWeights(bad, 3);
    assert.equal(result.ok, false);
    if (!result.ok) assert.match(result.error, /variantes/);
  }
});

test("rechaza el multiplicador fuera de 1 a 10", () => {
  for (const bad of [0, 0.99, 10.01, 100]) {
    const result = parseDrawWeights(0.2, bad);
    assert.equal(result.ok, false);
    if (!result.ok) assert.match(result.error, /carta de la semana/);
  }
});

test("rechaza vacío, texto y valores que no son números", () => {
  for (const bad of ["", "   ", "abc", null, undefined, Number.NaN, Number.POSITIVE_INFINITY, {}]) {
    assert.equal(parseDrawWeights(bad, 3).ok, false);
    assert.equal(parseDrawWeights(0.2, bad).ok, false);
  }
});
