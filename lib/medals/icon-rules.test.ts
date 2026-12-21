import { test } from "node:test";
import assert from "node:assert/strict";
import { MEDAL_ICON_MAX_BYTES, medalIconExt, medalIconFileError } from "./icon-rules.ts";

test("la extensión sale del formato", () => {
  assert.equal(medalIconExt("image/png"), "png");
  assert.equal(medalIconExt("image/webp"), "webp");
  assert.equal(medalIconExt("image/jpeg"), "jpg");
});

test("acepta PNG, JPG y WebP de hasta 3 MB", () => {
  assert.equal(medalIconFileError({ type: "image/png", size: 1000 }), null);
  assert.equal(medalIconFileError({ type: "image/jpeg", size: MEDAL_ICON_MAX_BYTES }), null);
  assert.equal(medalIconFileError({ type: "image/webp", size: 1 }), null);
});

test("rechaza otros formatos y archivos pesados", () => {
  assert.match(medalIconFileError({ type: "image/gif", size: 10 }) ?? "", /Formato/);
  assert.match(medalIconFileError({ type: "image/svg+xml", size: 10 }) ?? "", /Formato/);
  assert.match(medalIconFileError({ type: "", size: 10 }) ?? "", /desconocido/);
  assert.match(medalIconFileError({ type: "image/png", size: MEDAL_ICON_MAX_BYTES + 1 }) ?? "", /3 MB/);
});
