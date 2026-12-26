import test from "node:test";
import assert from "node:assert/strict";
import {
  BANNER_CONTENT_LINE_DEFAULT,
  BANNER_RECOMMENDED_SIZE,
  contentLineCqw,
  contentLinePx,
  formatContentLine,
  imageEndLine,
  parseContentLine,
  visibleContentLine,
} from "./types.ts";

test("la altura de la línea es N / 16 del ancho", () => {
  assert.equal(contentLineCqw(4), 25);
  assert.equal(contentLineCqw(2), 12.5);
  assert.equal(contentLineCqw(8), 50);
  assert.equal(contentLineCqw(4.25), 26.5625);
  assert.equal(contentLinePx(4), 480);
  assert.equal(contentLinePx(1), 120);
  assert.equal(contentLinePx(10), 1200);
});

test("por defecto es 4, la línea de siempre (el 25 % del ancho, 1920 × 480)", () => {
  assert.equal(BANNER_CONTENT_LINE_DEFAULT, 4);
  assert.equal(`${contentLineCqw(BANNER_CONTENT_LINE_DEFAULT)}cqw`, "25cqw");
  assert.equal(BANNER_RECOMMENDED_SIZE, "1920 × 480");
});

test("solo se aceptan números entre 1 y 10", () => {
  for (const [value, expected] of [[1, 1], [10, 10], ["4", 4], ["7.75", 7.75]] as const) {
    assert.equal(parseContentLine(value), expected);
  }
  for (const value of [0, 0.75, 10.25, -4, Number.NaN, Infinity, "", " ", "abc", "4,5", null, undefined, true, []]) {
    assert.equal(parseContentLine(value), null, String(value));
  }
});

test("cada imagen usa su propia línea", () => {
  const banner = { alt_image_url: "b.webp", show_alt: false, content_line: 2, alt_content_line: 8 };
  assert.equal(visibleContentLine(banner), 2);
  assert.equal(visibleContentLine({ ...banner, show_alt: true }), 8);
  // Encendida pero sin imagen especial: se ve la normal, con la suya.
  assert.equal(visibleContentLine({ ...banner, show_alt: true, alt_image_url: null }), 2);
  // Si el dato faltara o no sirviera, la de siempre.
  assert.equal(visibleContentLine({ ...banner, content_line: undefined as unknown as number }), 4);
  assert.equal(visibleContentLine({ ...banner, content_line: 20 }), 4);
});

test("en qué línea termina una imagen y cómo se escribe", () => {
  assert.equal(imageEndLine({ width: 1920, height: 480 }), 4);
  assert.equal(imageEndLine({ width: 1920, height: 1080 }), 9);
  assert.equal(formatContentLine(imageEndLine({ width: 1920, height: 500 })), "4,17");
  assert.equal(formatContentLine(4), "4");
  assert.equal(formatContentLine(4.25), "4,25");
});
