import { test } from "node:test";
import assert from "node:assert/strict";
import { BACK, COSMETIC_MAX_BYTES, COVER, FILE_HINTS, FILE_SIZE, MAT } from "./standards.ts";

test("el cover: 1000 x 1400 px, igual que la carta y que el dorso", () => {
  assert.equal(COVER.width, 1000);
  assert.equal(COVER.height, 1400);
  assert.equal(COVER.width / COVER.height, 5 / 7);
  assert.equal(COVER.width, BACK.width);
  assert.equal(COVER.height, BACK.height);
});

test("la zona central transparente es el rectángulo de 70 % x 70 %, centrado (15 % de margen por lado)", () => {
  const a = COVER.art;
  assert.deepEqual(a, { x: 150, y: 210, width: 700, height: 980 });
  assert.equal(a.width / COVER.width, 0.7);
  assert.equal(a.height / COVER.height, 0.7);
  assert.equal(a.x, COVER.width - a.x - a.width);
  assert.equal(a.y, COVER.height - a.y - a.height);
});

test("mat 512 x 512, dorso 1000 x 1400 (5:7) y 3 MB por archivo", () => {
  assert.equal(MAT.size, 512);
  assert.equal(MAT.displaySize, 256);
  assert.equal(BACK.width / BACK.height, 5 / 7);
  assert.deepEqual(FILE_SIZE.cover, { width: 1000, height: 1400 });
  assert.deepEqual(FILE_SIZE.mat, { width: 512, height: 512 });
  assert.deepEqual(FILE_SIZE.back, { width: 1000, height: 1400 });
  assert.equal(COSMETIC_MAX_BYTES, 3145728);
});

test("la ayuda del cover dice las medidas y que es una capa sobre la carta", () => {
  assert.match(FILE_HINTS.cover, /1000 × 1400/);
  assert.match(FILE_HINTS.cover, /ENCIMA de la carta/);
  assert.match(FILE_HINTS.cover, /x 150–850, y 210–1190/);
});
