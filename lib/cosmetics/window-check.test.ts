import { test } from "node:test";
import assert from "node:assert/strict";
import { COVER } from "./standards.ts";
import { artSamplePoints, centerIsTransparent, opaqueShare } from "./window-check.ts";

test("los puntos de muestra caen todos dentro de la zona central de la ilustración", () => {
  const points = artSamplePoints();
  assert.ok(points.length >= 200);
  const a = COVER.art;
  for (const p of points) {
    assert.ok(p.x >= a.x && p.x <= a.x + a.width, `x ${p.x}`);
    assert.ok(p.y >= a.y && p.y <= a.y + a.height, `y ${p.y}`);
  }
});

test("un centro transparente es válido; uno opaco no", () => {
  const n = artSamplePoints().length;
  assert.equal(centerIsTransparent(new Array(n).fill(0)), true);
  assert.equal(centerIsTransparent(new Array(n).fill(255)), false);
});

test("hasta el 5 % de puntos opacos se tolera; más, no", () => {
  const alphas = new Array(100).fill(0);
  for (let i = 0; i < 5; i++) alphas[i] = 255;
  assert.equal(centerIsTransparent(alphas), true);
  alphas[5] = 255;
  assert.equal(centerIsTransparent(alphas), false);
  assert.equal(opaqueShare([]), 0);
  assert.equal(opaqueShare([0, 15, 16, 255]), 0.5);
});
