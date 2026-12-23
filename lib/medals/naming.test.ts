import { describe, it } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { namesAfterDelete, previewNames, type DraftLevel, type NamingTitle } from "./naming.ts";
import { checkMark } from "./mark-rules.ts";
import { imageInfo } from "./image-info.ts";
import { fixedFields, paramsFromFields, ruleDef } from "./rules.ts";

const titles: NamingTitle[] = [
  { id: "base", name: "Sin título", is_base: true },
  { id: "gran", name: "Gran", is_base: false },
  { id: "exp", name: "Experto", is_base: false },
];
const level = (value: number | null, starts: string | null = null, manual = ""): DraftLevel => ({ key: String(value), value, starts_title_id: starts, manual_name: manual });
const names = (levels: DraftLevel[]) => previewNames("Forjador", true, levels, titles).map((l) => l.name);

// Los mismos casos que prueba_medallas_familias.sql: la vista previa dice lo que la base va a guardar.
describe("previewNames", () => {
  const levels = [level(1), level(10), level(20), level(100, "gran"), level(150), level(200, "exp")];

  it("numera por grupo y antepone el título", () => {
    assert.deepEqual(names(levels), ["Forjador", "Forjador II", "Forjador III", "Gran Forjador", "Gran Forjador II", "Experto Forjador"]);
  });

  it("insertar un nivel en 15 corre los números, aunque se agregue al final del formulario", () => {
    assert.deepEqual(names([...levels, level(15)]), [
      "Forjador", "Forjador II", "Forjador III", "Forjador IV", "Gran Forjador", "Gran Forjador II", "Experto Forjador",
    ]);
  });

  it("un nombre manual cambia solo el texto", () => {
    assert.deepEqual(names([level(1), level(10, null, "Aprendiz"), level(20)]), ["Forjador", "Aprendiz", "Forjador III"]);
  });

  it("un nivel sin valor va al final", () => {
    assert.deepEqual(previewNames("Forjador", true, [level(null), level(5)], titles).map((l) => l.key), ["5", "null"]);
  });
});

const header = (bytes: number[], length = 64) => {
  const b = new Uint8Array(length);
  b.set(bytes);
  return b;
};
const ascii = (s: string) => Array.from(s, (c) => c.charCodeAt(0));
const png = (width: number, height: number, colorType: number) =>
  header([0x89, ...ascii("PNG"), 13, 10, 26, 10, 0, 0, 0, 13, ...ascii("IHDR"), 0, 0, width >> 8, width & 255, 0, 0, height >> 8, height & 255, 8, colorType]);

describe("marcas", () => {
  it("las cuatro de fábrica cumplen las reglas", () => {
    for (const name of ["gran", "experto", "maestro", "estupido"]) {
      const result = checkMark(new Uint8Array(readFileSync(`public/marcas-titulos/${name}.webp`)));
      assert.equal(result.ok, true, name);
    }
    assert.deepEqual(imageInfo(new Uint8Array(readFileSync("public/marcas-titulos/gran.webp"))), { type: "image/webp", width: 256, height: 256, hasAlpha: true });
  });

  it("lee las medidas del archivo y rechaza lo que se pasa", () => {
    assert.equal(checkMark(png(1024, 512, 6)).ok, true);
    assert.equal(checkMark(png(1025, 100, 6)).ok, false);
    assert.equal(checkMark(png(100, 513, 6)).ok, false);
  });

  it("rechaza sin transparencia, un SVG, otra imagen y un archivo de más de 200 KB", () => {
    assert.equal(checkMark(png(100, 100, 2)).ok, false);
    assert.equal(checkMark(header(ascii('<svg xmlns="http://www.w3.org/2000/svg">'))).ok, false);
    assert.equal(checkMark(header([0xff, 0xd8, 0xff, 0xe0])).ok, false);
    const big = new Uint8Array(200 * 1024 + 1);
    big.set(png(10, 10, 6));
    assert.equal(checkMark(big).ok, false);
  });
});

describe("parámetros fijos de una familia", () => {
  it("el campo del nivel no es un parámetro fijo", () => {
    assert.deepEqual(fixedFields(ruleDef("card_count")!).map((f) => f.key), ["rarity"]);
    assert.deepEqual(paramsFromFields("card_count", {}), { ok: true, params: {} });
  });

  it("las fechas sí, y se validan", () => {
    assert.deepEqual(paramsFromFields("time_window", { start: "2026-10-22", end: "" }), { ok: true, params: { start: "2026-10-22", end: null } });
    assert.equal(paramsFromFields("time_window", { start: "2026-12-01", end: "2026-11-01" }).ok, false);
  });
});

it("borrar un nivel: números que se corren y título que pasa al siguiente", () => {
  const nivel = (key: string, value: number, starts: string | null, name: string) => ({ key, value, starts_title_id: starts, manual_name: "", name });
  const levels = [
    nivel("a", 1, null, "Forjador"),
    nivel("b", 10, null, "Forjador II"),
    nivel("c", 20, null, "Forjador III"),
    nivel("d", 100, "g", "Gran Forjador"),
    nivel("e", 150, null, "Gran Forjador II"),
    nivel("f", 200, "x", "Experto Forjador"),
  ];
  const titles = [
    { id: "base", name: "Sin título", is_base: true },
    { id: "g", name: "Gran", is_base: false },
    { id: "x", name: "Experto", is_base: false },
  ];
  const cambios = (key: string) => namesAfterDelete("Forjador", levels, key, titles).map((c) => `${c.before} > ${c.after}`);

  assert.deepEqual(cambios("b"), ["Forjador III > Forjador II"]);
  assert.deepEqual(cambios("d"), ["Gran Forjador II > Gran Forjador"]);
  // El siguiente ya empieza otro título: no hereda el que se borra.
  assert.deepEqual(cambios("e"), []);
  assert.deepEqual(namesAfterDelete("Forjador", levels.slice(3), "e", titles), []);
  assert.deepEqual(cambios("f"), []);
  assert.deepEqual(cambios("no-esta"), []);
});
