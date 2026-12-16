import assert from "node:assert/strict";
import test from "node:test";
import { FRAME_MAX_BYTES, parseGenreFrame, parseSetFrame } from "./frame-admin.ts";

function form(fields: Record<string, string | File>): FormData {
  const fd = new FormData();
  for (const [key, value] of Object.entries(fields)) fd.set(key, value);
  return fd;
}
const png = (size = 10) => new File([new Uint8Array(size)], "marco.png", { type: "image/png" });

test("género: con la casilla apagada no se toca el color guardado", () => {
  assert.deepEqual(parseGenreFrame(form({}), "g1", "Terror"), { ok: true, value: { frame_recolor: false } });
});

test("género: con la casilla encendida el color es obligatorio y con formato #rrggbb", () => {
  for (const color of ["", "rojo", "#81c", "8100cc"]) {
    const result = parseGenreFrame(form({ frame_recolor_g1: "on", frame_color_g1: color }), "g1", "Terror");
    assert.equal(result.ok, false, color);
  }
  assert.deepEqual(parseGenreFrame(form({ frame_recolor_g1: "on", frame_color_g1: "#8100cc" }), "g1", "Terror"), {
    ok: true,
    value: { frame_recolor: true, frame_color_hex: "#8100cc" },
  });
});

test("expansión: genérico y sin marco no tocan el color del marco ni la imagen guardados", () => {
  assert.deepEqual(parseSetFrame(form({ frame_mode: "generic" }), "https://x.test/m.png"), {
    ok: true,
    value: { update: { frame_mode: "generic" }, file: null },
  });
  assert.deepEqual(parseSetFrame(form({ frame_mode: "none" }), "https://x.test/m.png"), {
    ok: true,
    value: { update: { frame_mode: "none", icon_color_hex: null }, file: null },
  });
});

test("expansión: un formulario sin modo es 'generic' y un modo inventado se rechaza", () => {
  assert.deepEqual(parseSetFrame(form({}), null), { ok: true, value: { update: { frame_mode: "generic" }, file: null } });
  assert.equal(parseSetFrame(form({ frame_mode: "dorado" }), null).ok, false);
});

test("expansión: 'color' exige un color válido", () => {
  assert.equal(parseSetFrame(form({ frame_mode: "color" }), null).ok, false);
  assert.equal(parseSetFrame(form({ frame_mode: "color", frame_color_hex: "morado" }), null).ok, false);
  assert.deepEqual(parseSetFrame(form({ frame_mode: "color", frame_color_hex: "#F2D80A" }), null), {
    ok: true,
    value: { update: { frame_mode: "color", frame_color_hex: "#F2D80A", icon_color_hex: null }, file: null },
  });
});

test("expansión: 'own' exige imagen, nueva o ya guardada", () => {
  assert.equal(parseSetFrame(form({ frame_mode: "own" }), null).ok, false);
  assert.deepEqual(parseSetFrame(form({ frame_mode: "own" }), "https://x.test/m.png"), {
    ok: true,
    value: { update: { frame_mode: "own", icon_color_hex: null }, file: null },
  });
  const file = png();
  assert.deepEqual(parseSetFrame(form({ frame_mode: "own", frame_file: file }), null), {
    ok: true,
    value: { update: { frame_mode: "own", icon_color_hex: null }, file },
  });
});

test("expansión: un input de archivo vacío no cuenta como imagen", () => {
  assert.equal(parseSetFrame(form({ frame_mode: "own", frame_file: png(0) }), null).ok, false);
});

test("expansión: 'own' solo acepta PNG o WebP y hasta 8 MB", () => {
  const jpg = new File([new Uint8Array(10)], "marco.jpg", { type: "image/jpeg" });
  assert.equal(parseSetFrame(form({ frame_mode: "own", frame_file: jpg }), null).ok, false);
  assert.equal(parseSetFrame(form({ frame_mode: "own", frame_file: png(FRAME_MAX_BYTES + 1) }), null).ok, false);
});

test("expansión: quitar la imagen y quedarse en 'own' se rechaza; en otro modo la borra", () => {
  assert.equal(parseSetFrame(form({ frame_mode: "own", frame_remove: "on" }), "https://x.test/m.png").ok, false);
  assert.deepEqual(parseSetFrame(form({ frame_mode: "none", frame_remove: "on" }), "https://x.test/m.png"), {
    ok: true,
    value: { update: { frame_mode: "none", frame_url: null, icon_color_hex: null }, file: null },
  });
});

test("expansión: color de íconos en 'color', 'own' y 'none'", () => {
  const icons = { icon_color_custom: "on", icon_color_hex: "#000021" };
  assert.deepEqual(parseSetFrame(form({ frame_mode: "none", ...icons }), null), {
    ok: true,
    value: { update: { frame_mode: "none", icon_color_hex: "#000021" }, file: null },
  });
  assert.deepEqual(parseSetFrame(form({ frame_mode: "color", frame_color_hex: "#F2D80A", ...icons }), null), {
    ok: true,
    value: { update: { frame_mode: "color", frame_color_hex: "#F2D80A", icon_color_hex: "#000021" }, file: null },
  });
  assert.deepEqual(parseSetFrame(form({ frame_mode: "own", ...icons }), "https://x.test/m.png"), {
    ok: true,
    value: { update: { frame_mode: "own", icon_color_hex: "#000021" }, file: null },
  });
});

test("expansión: con la casilla de íconos encendida el color es obligatorio", () => {
  for (const color of ["", "negro", "#fff"]) {
    const result = parseSetFrame(form({ frame_mode: "color", frame_color_hex: "#F2D80A", icon_color_custom: "on", icon_color_hex: color }), null);
    assert.equal(result.ok, false, color);
  }
});

test("expansión: en 'generic' el color de íconos guardado no se toca", () => {
  assert.deepEqual(parseSetFrame(form({ frame_mode: "generic", icon_color_custom: "on", icon_color_hex: "#000021" }), null), {
    ok: true,
    value: { update: { frame_mode: "generic" }, file: null },
  });
});
