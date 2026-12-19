import { test } from "node:test";
import assert from "node:assert/strict";
import { cosmeticFilesError, dimensionsError, fileError, formatMb, mimeError, sizeError } from "./validate.ts";

test("formatos: el cover no admite JPG; el mat y el dorso sí", () => {
  assert.equal(mimeError("cover", "image/png"), null);
  assert.equal(mimeError("cover", "image/webp"), null);
  assert.match(mimeError("cover", "image/jpeg") ?? "", /PNG o WebP/);
  assert.equal(mimeError("mat", "image/jpeg"), null);
  assert.equal(mimeError("back", "image/jpeg"), null);
  assert.match(mimeError("mat", "image/gif") ?? "", /PNG, WebP o JPG/);
});

test("peso: hasta 3 MB", () => {
  assert.equal(sizeError(3 * 1024 * 1024), null);
  assert.match(sizeError(3 * 1024 * 1024 + 1) ?? "", /máximo es 3,0 MB/);
  assert.equal(formatMb(1572864), "1,5 MB");
});

test("medidas exactas de cada archivo", () => {
  assert.equal(dimensionsError("cover", 1000, 1400), null);
  assert.equal(dimensionsError("mat", 512, 512), null);
  assert.equal(dimensionsError("back", 1000, 1400), null);
  assert.match(dimensionsError("cover", 1200, 1600) ?? "", /mide 1200 × 1600 px y tiene que medir exactamente 1000 × 1400 px/);
  assert.match(dimensionsError("mat", 256, 256) ?? "", /512 × 512/);
  assert.match(dimensionsError("back", 1000, 1500) ?? "", /1000 × 1400/);
});

test("fileError dice primero el formato, luego el peso y por último las medidas", () => {
  const ok = { mime: "image/png", bytes: 1000, width: 1000, height: 1400 };
  assert.equal(fileError("cover", ok), null);
  assert.match(fileError("cover", { ...ok, mime: "image/jpeg" }) ?? "", /PNG o WebP/);
  assert.match(fileError("cover", { ...ok, bytes: 4 * 1024 * 1024 }) ?? "", /pesa/);
  assert.match(fileError("cover", { ...ok, width: 10 }) ?? "", /mide 10 × 1400/);
});

test("una skin necesita cover o mat; un dorso, su archivo", () => {
  assert.equal(cosmeticFilesError("skin", { cover: true, mat: false, back: false }), null);
  assert.equal(cosmeticFilesError("skin", { cover: false, mat: true, back: false }), null);
  assert.equal(cosmeticFilesError("skin", { cover: false, mat: false, back: false }), "Una skin necesita al menos el cover o el mat.");
  assert.equal(cosmeticFilesError("back", { cover: false, mat: false, back: true }), null);
  assert.equal(cosmeticFilesError("back", { cover: false, mat: false, back: false }), "Un dorso necesita su archivo.");
});
