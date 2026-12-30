import { describe, it } from "node:test";
import assert from "node:assert/strict";
import { hasTransparency } from "./transparency.ts";

describe("transparencia del ícono", () => {
  it("todo opaco: no tiene", () => {
    assert.equal(hasTransparency([0, 0, 0, 255, 200, 10, 10, 255]), false);
    assert.equal(hasTransparency([0, 0, 0, 252]), false);
  });

  it("con un punto transparente o a medias: tiene", () => {
    assert.equal(hasTransparency([0, 0, 0, 255, 0, 0, 0, 0]), true);
    assert.equal(hasTransparency([0, 0, 0, 128]), true);
  });

  it("el color no cuenta, solo la opacidad", () => {
    assert.equal(hasTransparency([0, 0, 0, 255, 0, 0, 0, 255]), false);
  });
});
