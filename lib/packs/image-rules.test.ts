import { test } from "node:test";
import assert from "node:assert/strict";
import { PACK_IMAGE_MAX_BYTES, packImageExt, packImageFileError } from "./image-rules.ts";

test("la extensión sale del formato", () => {
  assert.equal(packImageExt("image/png"), "png");
  assert.equal(packImageExt("image/webp"), "webp");
  assert.equal(packImageExt("image/jpeg"), "jpg");
});

test("acepta PNG, JPG y WebP de hasta 8 MB", () => {
  assert.equal(packImageFileError({ type: "image/png", size: 1000 }), null);
  assert.equal(packImageFileError({ type: "image/jpeg", size: PACK_IMAGE_MAX_BYTES }), null);
  assert.equal(packImageFileError({ type: "image/webp", size: 10 }), null);
});

test("rechaza otros formatos y lo que pesa de más, con los textos de /admin/sobres", () => {
  assert.match(packImageFileError({ type: "image/gif", size: 10 }) ?? "", /Formato de imagen no soportado: image\/gif/);
  assert.match(packImageFileError({ type: "", size: 10 }) ?? "", /desconocido/);
  assert.match(packImageFileError({ type: "image/png", size: PACK_IMAGE_MAX_BYTES + 1 }) ?? "", /máximo permitido \(8MB\)/);
});

import { nextPackImage, resolvePackImage } from "./image-rules.ts";

test("la cadena del sobre: imagen propia, luego la base de los ajustes, luego el degradado", () => {
  assert.deepEqual(resolvePackImage("https://x/ciclo.webp", "https://x/base.webp"), { url: "https://x/ciclo.webp", source: "own" });
  assert.deepEqual(resolvePackImage(null, "https://x/base.webp"), { url: "https://x/base.webp", source: "base" });
  assert.deepEqual(resolvePackImage("", "https://x/base.webp"), { url: "https://x/base.webp", source: "base" });
  assert.deepEqual(resolvePackImage(null, null), { url: null, source: "gradient" });
  assert.deepEqual(resolvePackImage(undefined, "  "), { url: null, source: "gradient" });
});

test("si una imagen no carga se pasa a la siguiente: propia, base y degradado", () => {
  const propia = "https://x/tipo.webp";
  const base = "https://x/base.webp";
  assert.deepEqual(nextPackImage(propia, base, new Set()), { url: propia, source: "own" });
  assert.deepEqual(nextPackImage(propia, base, new Set([propia])), { url: base, source: "base" });
  assert.deepEqual(nextPackImage(propia, base, new Set([propia, base])), { url: null, source: "gradient" });
  assert.deepEqual(nextPackImage(null, base, new Set([base])), { url: null, source: "gradient" });
  // Los sobres que la base de datos ya resolvió con la imagen base: si esa falla, no se intenta dos veces.
  assert.deepEqual(nextPackImage(base, base, new Set([base])), { url: null, source: "gradient" });
});
