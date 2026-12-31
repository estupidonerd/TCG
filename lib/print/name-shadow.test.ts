import { test } from "node:test";
import assert from "node:assert/strict";
import { printNameShadow } from "./name-shadow.ts";

test("sin intensidad no hay sombra", () => {
  assert.equal(printNameShadow(0), "none");
});

test("ninguna capa difumina y la intensidad escala todas", () => {
  const layers = (alpha: number) => printNameShadow(alpha).split(/, (?=-?[\d.]+cqw)/);
  assert.equal(layers(1).length, 24);
  assert.ok(layers(1).every((layer) => / 0 rgba\(/.test(layer)));
  const opacity = (layer: string) => Number(layer.match(/,([\d.]+)\)$/)![1]);
  assert.ok(Math.abs(opacity(layers(0.5)[0]) - opacity(layers(1)[0]) / 2) < 0.002);
});
