import assert from "node:assert/strict";
import test from "node:test";
import {
  BULK_MAX_FILES,
  applyBaseCard,
  applyToAll,
  copyFromPrevious,
  findSlugProblems,
  newRow,
  numberFrom,
  selectFiles,
  sortFilesNatural,
  suggestVariantSlug,
  validateRow,
  type BulkRow,
} from "./bulk-rows.ts";
import type { BaseCardOption } from "../supabase/types.ts";

const png = (name = "a.png", size = 10) => new File([new Uint8Array(size)], name, { type: "image/png" });
const mk = (n: number, over: Partial<BulkRow> = {}): BulkRow => ({
  ...newRow({ key: `k${n}`, n, cardId: `id-${n}`, file: png(`f${n}.png`) }),
  ...over,
});
const complete = (n: number, over: Partial<BulkRow> = {}) =>
  mk(n, { name: `Carta ${n}`, set_id: "s", rarity: "comun", genre_id: "g", trait_id: "t", power: "3", ...over });

test("una fila nueva arranca activa y con lo obligatorio vacío", () => {
  const r = mk(1);
  assert.equal(r.is_active, true);
  assert.deepEqual([r.set_id, r.rarity, r.genre_id, r.trait_id, r.power], ["", "", "", "", ""]);
  const errors = validateRow(r);
  for (const f of ["name", "set_id", "rarity", "genre_id", "trait_id", "power"] as const) {
    assert.ok(errors[f], f);
  }
});

test("una fila completa no tiene errores; el puntaje y el artista son opcionales", () => {
  assert.deepEqual(validateRow(complete(1)), {});
});

test("variante sin carta base se marca; con carta base no", () => {
  assert.equal(validateRow(complete(1, { is_variant: true }))?.variant_of, "Elige la carta base de la variante.");
  assert.deepEqual(validateRow(complete(1, { is_variant: true, variant_of: "base" })), {});
});

test("la imagen: formato y tamaño", () => {
  const gif = { ...complete(1), file: new File([new Uint8Array(1)], "x.gif", { type: "image/gif" }) };
  assert.match(validateRow(gif).image ?? "", /Formato de imagen no soportado/);
  const grande = { ...complete(1), file: new File([new Uint8Array(8 * 1024 * 1024 + 1)], "x.png", { type: "image/png" }) };
  assert.match(validateRow(grande).image ?? "", /8MB/);
  const justo = { ...complete(1), file: new File([new Uint8Array(8 * 1024 * 1024)], "x.png", { type: "image/png" }) };
  assert.equal(validateRow(justo).image, undefined);
});

test("slugs repetidos dentro de la tanda: se marcan todas las filas del grupo", () => {
  const rows = [complete(1, { name: "Luz" }), complete(2, { name: "Sombra" }), complete(3, { name: "luz" })];
  const p = findSlugProblems(rows, new Set());
  assert.equal(p.get("k1"), "Slug repetido en la tanda (filas 1, 3).");
  assert.equal(p.get("k3"), "Slug repetido en la tanda (filas 1, 3).");
  assert.equal(p.has("k2"), false);
});

test("el slug escrito manda sobre el del nombre", () => {
  const rows = [complete(1, { name: "Luz", slug: "a" }), complete(2, { name: "Luz", slug: "b" })];
  assert.equal(findSlugProblems(rows, new Set()).size, 0);
  const rows2 = [complete(1, { name: "Luz", slug: "x" }), complete(2, { name: "Otra", slug: "X" })];
  assert.equal(findSlugProblems(rows2, new Set()).size, 2);
});

test("slug que ya existe en el catálogo", () => {
  const p = findSlugProblems([complete(1, { name: "Luz" }), complete(2, { name: "Sombra" })], new Set(["sombra"]));
  assert.equal(p.get("k2"), "Ese slug ya existe en el catálogo.");
  assert.equal(p.has("k1"), false);
});

test("filas sin nombre ni slug no se marcan como repetidas entre sí", () => {
  assert.equal(findSlugProblems([mk(1), mk(2)], new Set()).size, 0);
});

test("sugerencia de slug de una variante: -variante, -variante-2, -variante-3", () => {
  assert.equal(suggestVariantSlug("Luz", new Set()), "luz-variante");
  assert.equal(suggestVariantSlug("Luz", new Set(["luz-variante"])), "luz-variante-2");
  assert.equal(suggestVariantSlug("Luz", new Set(["luz-variante", "luz-variante-2"])), "luz-variante-3");
  assert.equal(suggestVariantSlug("¿?", new Set()), "");
});

const base: BaseCardOption = {
  id: "base-1", name: "Luz", description: "Lore", chapter_info: "Cap 2", genre_id: "g1", trait_id: "t1",
  power: 5, score: 7.5, set_id: "s1", sort_order: 9, released_at: "2026-11-30T00:00:00+00:00",
};

test("elegir carta base prellena como el formulario y no toca la rareza ni la imagen", () => {
  const row = mk(1, { rarity: "epica", is_variant: true });
  const r = applyBaseCard(row, base, new Set(["luz-variante"]));
  assert.equal(r.variant_of, "base-1");
  assert.equal(r.name, "Luz");
  assert.equal(r.description, "Lore");
  assert.equal(r.chapter_info, "Cap 2");
  assert.deepEqual([r.genre_id, r.trait_id, r.set_id], ["g1", "t1", "s1"]);
  assert.deepEqual([r.power, r.score, r.sort_order, r.released_at], ["5", "7.5", "9", "2026-11-30"]);
  assert.equal(r.rarity, "epica");
  assert.equal(r.file, row.file);
  assert.equal(r.slug, "luz-variante-2");
});

test("si el slug se escribió a mano, elegir la base no lo pisa", () => {
  const r = applyBaseCard(mk(1, { slug: "mio", slugTouched: true }), base, new Set());
  assert.equal(r.slug, "mio");
});

test("base con datos vacíos deja campos vacíos", () => {
  const r = applyBaseCard(mk(1), { ...base, description: null, chapter_info: null, genre_id: null, trait_id: null, power: null, score: null, released_at: null }, new Set());
  assert.deepEqual([r.description, r.chapter_info, r.genre_id, r.trait_id, r.power, r.score, r.released_at], ["", "", "", "", "", "", ""]);
});

test("aplicar a todas pone el valor en todas las filas y limpia sus errores", () => {
  const rows = [mk(1, { error: "x" }), mk(2)];
  const out = applyToAll(rows, "rarity", "rara");
  assert.deepEqual(out.map((r) => r.rarity), ["rara", "rara"]);
  assert.deepEqual(out.map((r) => r.error), [null, null]);
  assert.deepEqual(applyToAll(rows, "is_active", false).map((r) => r.is_active), [false, false]);
});

test("numerar desde N", () => {
  assert.deepEqual(numberFrom([mk(1), mk(2), mk(3)], 10).map((r) => r.sort_order), ["10", "11", "12"]);
});

test("copiar de la fila anterior: todo menos imagen, nombre, slug e id", () => {
  const rows = [
    complete(1, { artist: "Ana", rarity: "rara", is_fandom: true, is_variant: true, variant_of: "base" }),
    mk(2, { name: "Mi nombre", slug: "mi-slug", slugTouched: true }),
  ];
  const out = copyFromPrevious(rows, 1);
  const copy = out[1];
  assert.equal(copy.artist, "Ana");
  assert.equal(copy.rarity, "rara");
  assert.equal(copy.is_fandom, true);
  assert.equal(copy.variant_of, "base");
  assert.equal(copy.name, "Mi nombre");
  assert.equal(copy.slug, "mi-slug");
  assert.equal(copy.cardId, "id-2");
  assert.equal(copy.key, "k2");
  assert.equal(copy.file, rows[1].file);
  assert.equal(out[0], rows[0]);
  // La primera fila no copia de nadie.
  assert.equal(copyFromPrevious(rows, 0), rows);
});

test("orden natural por nombre de archivo", () => {
  const names = ["carta 10.png", "carta 2.png", "Carta 1.png"];
  assert.deepEqual(sortFilesNatural(names.map((name) => ({ name }))).map((f) => f.name), ["Carta 1.png", "carta 2.png", "carta 10.png"]);
});

test("más de 50 archivos: se conservan los primeros 50 y se cuenta el resto", () => {
  const files = Array.from({ length: 60 }, (_, i) => png(`c${String(i + 1).padStart(2, "0")}.png`));
  const sel = selectFiles(files, 0);
  assert.equal(sel.accepted.length, BULK_MAX_FILES);
  assert.equal(sel.overflow, 10);
  assert.equal(sel.accepted[0].name, "c01.png");
  assert.equal(sel.accepted[49].name, "c50.png");
});

test("el límite de 50 cuenta las filas que ya hay", () => {
  const sel = selectFiles([png("a.png"), png("b.png"), png("c.png")], 48);
  assert.equal(sel.accepted.length, 2);
  assert.equal(sel.overflow, 1);
  assert.equal(selectFiles([png("a.png")], 50).accepted.length, 0);
});

test("los archivos que no son PNG, JPEG ni WebP se avisan y no entran", () => {
  const gif = new File([new Uint8Array(1)], "x.gif", { type: "image/gif" });
  const pdf = new File([new Uint8Array(1)], "x.pdf", { type: "application/pdf" });
  const sel = selectFiles([png("a.png"), gif, pdf], 0);
  assert.deepEqual(sel.wrongType, ["x.gif", "x.pdf"]);
  assert.equal(sel.accepted.length, 1);
  assert.equal(sel.overflow, 0);
});
