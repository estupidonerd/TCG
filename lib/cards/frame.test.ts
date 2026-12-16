import assert from "node:assert/strict";
import test from "node:test";
import {
  FRAME_MODES,
  indexSetFrames,
  resolveCardFrame,
  resolveIconColor,
  setFrameFor,
  type CardFrame,
  type GenreFrame,
  type SetFrame,
} from "./frame.ts";

const MARCO = "https://ejemplo.test/marco.webp";
const PROPIO = "https://ejemplo.test/propio.png";
const COLOR_SET = "#8100cc";
const COLOR_GENERO = "#FF3333";
const template = { marco_url: MARCO };

const generico: CardFrame = { kind: "generic", url: MARCO, color: null };
const conColor = (color: string): CardFrame => ({ kind: "generic", url: MARCO, color });

test("sin nada configurado, el marco es el genérico sin recolorear", () => {
  assert.deepEqual(resolveCardFrame(template, null, null), generico);
  assert.deepEqual(resolveCardFrame(template, undefined, undefined), generico);
  assert.deepEqual(
    resolveCardFrame(
      template,
      { frame_recolor: false, frame_color_hex: null },
      { frame_mode: "generic", frame_color_hex: null, frame_url: null, icon_color_hex: null },
    ),
    generico,
  );
});

test("filas leídas antes de la migración (sin las columnas nuevas) dan el marco de siempre", () => {
  assert.deepEqual(resolveCardFrame(template, {}, {}), generico);
});

// Todas las combinaciones: modo de la expansión x casilla del género x color del género x color de la
// expansión x imagen de la expansión.
const modos = [...FRAME_MODES, undefined];
const casillas = [false, true];
const coloresGenero = [null, "", "rojo", "#81c", COLOR_GENERO];
const coloresSet = [null, "", "morado", "8100cc", COLOR_SET];
const imagenes = [null, "", PROPIO];

function esperado(genre: GenreFrame, set: Partial<SetFrame>, marco: string | null): CardFrame {
  if (set.frame_mode === "none") return { kind: "none" };
  if (set.frame_mode === "own" && set.frame_url === PROPIO) return { kind: "own", url: PROPIO };
  if (!marco) return { kind: "none" };
  if (set.frame_mode === "color" && set.frame_color_hex === COLOR_SET) return conColor(COLOR_SET);
  if (genre.frame_recolor && genre.frame_color_hex === COLOR_GENERO) return conColor(COLOR_GENERO);
  return generico;
}

for (const modo of modos) {
  test(`modo ${modo ?? "ausente"}: todas las combinaciones de género y datos faltantes`, () => {
    let n = 0;
    for (const frame_recolor of casillas)
      for (const colorGenero of coloresGenero)
        for (const colorSet of coloresSet)
          for (const frame_url of imagenes)
            for (const marco of [MARCO, null]) {
              const genre: GenreFrame = { frame_recolor, frame_color_hex: colorGenero };
              const set: Partial<SetFrame> = { frame_mode: modo, frame_color_hex: colorSet, frame_url };
              assert.deepEqual(
                resolveCardFrame({ marco_url: marco }, genre, set),
                esperado(genre, set, marco),
                JSON.stringify({ genre, set, marco }),
              );
              n++;
            }
    assert.equal(n, 300);
  });
}

test("'none' gana sobre todo, incluido un género recoloreado", () => {
  assert.deepEqual(
    resolveCardFrame(
      template,
      { frame_recolor: true, frame_color_hex: COLOR_GENERO },
      { frame_mode: "none", frame_color_hex: COLOR_SET, frame_url: PROPIO },
    ),
    { kind: "none" },
  );
});

test("la imagen propia no se recolorea y no depende de que exista el marco genérico", () => {
  const set: SetFrame = { frame_mode: "own", frame_color_hex: COLOR_SET, frame_url: PROPIO, icon_color_hex: null };
  assert.deepEqual(resolveCardFrame(template, { frame_recolor: true, frame_color_hex: COLOR_GENERO }, set), {
    kind: "own",
    url: PROPIO,
  });
  assert.deepEqual(resolveCardFrame(null, null, set), { kind: "own", url: PROPIO });
});

test("'own' sin imagen y 'color' sin color caen a 'generic', con el color del género si lo tiene", () => {
  const genre = { frame_recolor: true, frame_color_hex: COLOR_GENERO };
  assert.deepEqual(resolveCardFrame(template, genre, { frame_mode: "own", frame_url: null }), conColor(COLOR_GENERO));
  assert.deepEqual(resolveCardFrame(template, genre, { frame_mode: "color", frame_color_hex: null }), conColor(COLOR_GENERO));
  assert.deepEqual(resolveCardFrame(template, null, { frame_mode: "color", frame_color_hex: null }), generico);
});

test("el color de la expansión gana sobre el del género", () => {
  assert.deepEqual(
    resolveCardFrame(
      template,
      { frame_recolor: true, frame_color_hex: COLOR_GENERO },
      { frame_mode: "color", frame_color_hex: COLOR_SET },
    ),
    conColor(COLOR_SET),
  );
});

test("un color guardado en el género no se usa con la casilla apagada", () => {
  assert.deepEqual(resolveCardFrame(template, { frame_recolor: false, frame_color_hex: COLOR_GENERO }, null), generico);
});

test("el mapa de expansiones solo guarda las que se salen del marco de siempre", () => {
  const frames = indexSetFrames([
    { id: "a", name: "Principal", frame_mode: "generic", frame_color_hex: COLOR_SET },
    { id: "b", frame_mode: "color", frame_color_hex: COLOR_SET },
    { id: "c", frame_mode: "own", frame_url: PROPIO, icon_color_hex: "#000021" },
    { id: "d", frame_mode: "none" },
    { id: "e" },
    { id: "f", frame_mode: "otro" },
    { frame_mode: "color" },
  ]);
  assert.deepEqual(frames, {
    b: { frame_mode: "color", frame_color_hex: COLOR_SET, frame_url: null, icon_color_hex: null },
    c: { frame_mode: "own", frame_color_hex: null, frame_url: PROPIO, icon_color_hex: "#000021" },
    d: { frame_mode: "none", frame_color_hex: null, frame_url: null, icon_color_hex: null },
  });
  assert.equal(setFrameFor(frames, "a"), null);
  assert.equal(setFrameFor(frames, null), null);
  assert.equal(setFrameFor(frames, "d")?.frame_mode, "none");
});

test("una respuesta vacía o fallida da un mapa vacío", () => {
  assert.deepEqual(indexSetFrames(null), {});
  assert.deepEqual(indexSetFrames(undefined), {});
  assert.deepEqual(indexSetFrames({ error: "x" }), {});
});

const genero = { color_hex: COLOR_GENERO };

test("íconos: sin expansión, o sin color de íconos, van con el color del género", () => {
  assert.equal(resolveIconColor(genero, null), COLOR_GENERO);
  assert.equal(resolveIconColor(genero, {}), COLOR_GENERO);
  for (const frame_mode of FRAME_MODES) {
    assert.equal(resolveIconColor(genero, { frame_mode, icon_color_hex: null }), COLOR_GENERO, frame_mode);
  }
});

test("íconos: el color de la expansión gana en 'color', 'own' y 'none', y no en 'generic'", () => {
  const icon_color_hex = "#000021";
  assert.equal(resolveIconColor(genero, { frame_mode: "color", icon_color_hex }), icon_color_hex);
  assert.equal(resolveIconColor(genero, { frame_mode: "own", icon_color_hex }), icon_color_hex);
  assert.equal(resolveIconColor(genero, { frame_mode: "generic", icon_color_hex }), COLOR_GENERO);
  assert.equal(resolveIconColor(genero, { frame_mode: "none", icon_color_hex }), icon_color_hex);
});

test("íconos: un color con formato inválido se ignora", () => {
  for (const icon_color_hex of ["", "negro", "#fff", "000021"]) {
    assert.equal(resolveIconColor(genero, { frame_mode: "color", icon_color_hex }), COLOR_GENERO, icon_color_hex);
  }
});

test("íconos: una carta sin género usa el color de la expansión si lo hay, y si no, ninguno", () => {
  assert.equal(resolveIconColor(null, { frame_mode: "own", icon_color_hex: "#000021" }), "#000021");
  assert.equal(resolveIconColor(null, { frame_mode: "own" }), null);
  assert.equal(resolveIconColor({ color_hex: null }, null), null);
});

test("íconos: mientras no se sabe la expansión no se dibujan, para que no parpadeen con otro color", () => {
  assert.equal(resolveIconColor(genero, { frame_mode: "none", pending: true }), null);
});
