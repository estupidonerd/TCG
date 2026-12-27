import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { parseGenreFrame } from "../cards/frame-admin.ts";
import { genreFields, traitFields } from "./catalog-fields.ts";

const ID = "5b1c1a52-9a7e-4d3a-8f55-0b3f5f9c1111";

test("los nombres de campo de géneros y rasgos son los de siempre", () => {
  assert.deepEqual(genreFields(ID), {
    icon: `icon_${ID}`,
    color: `color_${ID}`,
    frameRecolor: `frame_recolor_${ID}`,
    frameColor: `frame_color_${ID}`,
  });
  assert.deepEqual(traitFields(ID), { icon: `icon_${ID}` });
});

// Lo que arma el formulario de un género: el color del ícono y el ícono siempre viajan; el marco, según la casilla.
function genreForm(opts: { recolor: boolean; frameColor?: string; icon?: File; color?: string }) {
  const f = genreFields(ID);
  const fd = new FormData();
  fd.set(f.icon, opts.icon ?? new File([], ""));
  fd.set(f.color, opts.color ?? "#8100cc");
  if (opts.recolor) {
    fd.set(f.frameRecolor, "on");
    fd.set(f.frameColor, opts.frameColor ?? "#ff3333");
  }
  return fd;
}

test("con la casilla del marco desmarcada no existe frame_color_<id> y el género deja de recolorear", () => {
  const fd = genreForm({ recolor: false });
  assert.equal(fd.has(genreFields(ID).frameColor), false);
  assert.equal(fd.has(genreFields(ID).frameRecolor), false);
  const r = parseGenreFrame(fd, ID, "Acción");
  assert.deepEqual(r, { ok: true, value: { frame_recolor: false } });
});

test("con la casilla marcada viaja frame_color_<id> y se guarda ese color", () => {
  const fd = genreForm({ recolor: true, frameColor: "#00d664" });
  assert.equal(fd.get(genreFields(ID).frameRecolor), "on");
  const r = parseGenreFrame(fd, ID, "Acción");
  assert.deepEqual(r, { ok: true, value: { frame_recolor: true, frame_color_hex: "#00d664" } });
});

test("con la casilla marcada y un color inválido el servidor lo rechaza con el nombre del género", () => {
  const r = parseGenreFrame(genreForm({ recolor: true, frameColor: "rojo" }), ID, "Acción");
  assert.equal(r.ok, false);
});

test("con o sin ícono nuevo el campo icon_<id> viaja: vacío (tamaño 0) sin ícono, el archivo con él", () => {
  const sin = genreForm({ recolor: false });
  const sinIcono = sin.get(genreFields(ID).icon) as File;
  assert.equal(sinIcono.size, 0);
  const con = genreForm({ recolor: false, icon: new File([new Uint8Array(3)], "a.png", { type: "image/png" }) });
  assert.equal((con.get(genreFields(ID).icon) as File).size, 3);
});

// updateGenres y updateTraits leen los campos con estos nombres: se comprueba en el propio código del servidor.
test("updateGenres y updateTraits leen los mismos nombres de campo", () => {
  const src = readFileSync(new URL("../../app/admin/sitio/ajustes/actions.ts", import.meta.url), "utf8");
  const genres = src.slice(src.indexOf("export async function updateGenres"), src.indexOf("export async function updateTraits"));
  const traits = src.slice(src.indexOf("export async function updateTraits"), src.indexOf("function parsePercent"));
  assert.ok(genres.includes("formData.get(`color_${id}`)"), "updateGenres lee color_<id>");
  assert.ok(genres.includes("formData.get(`icon_${id}`)"), "updateGenres lee icon_<id>");
  assert.ok(genres.includes("parseGenreFrame(formData, genre.id"), "updateGenres usa parseGenreFrame");
  assert.ok(traits.includes("formData.get(`icon_${id}`)"), "updateTraits lee icon_<id>");
  const frame = readFileSync(new URL("../cards/frame-admin.ts", import.meta.url), "utf8");
  assert.ok(frame.includes("`frame_recolor_${id}`") && frame.includes("`frame_color_${id}`"));
});
