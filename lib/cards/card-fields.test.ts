import assert from "node:assert/strict";
import test from "node:test";
import {
  cardInputFromFormData,
  parseCardFields,
  validateCardFields,
  type CardFieldsInput,
} from "./card-fields.ts";
import { newRow, rowToFormData } from "./bulk-rows.ts";

const SET = "11111111-1111-4111-8111-111111111111";
const GENRE = "22222222-2222-4222-8222-222222222222";
const TRAIT = "33333333-3333-4333-8333-333333333333";

const valid = (over: Partial<CardFieldsInput> = {}): CardFieldsInput => ({
  name: "  Mi carta  ",
  slug: "",
  set_id: SET,
  description: "",
  rarity: "rara",
  artist: " Ana ",
  is_active: true,
  is_fandom: false,
  released_at: "2026-12-01",
  sort_order: "3",
  genre_id: GENRE,
  trait_id: TRAIT,
  power: "7",
  score: "7.8",
  use_card_name_as_display: true,
  display_line_1: "",
  display_line_2: "",
  display_line_3: "",
  chapter_info: "",
  apply_art_template: true,
  name_shadow_intensity: "50",
  name_font_size: "10",
  name_line_height: "110",
  variant_of: "",
  is_secret: false,
  ...over,
});

const errorsOf = (over: Partial<CardFieldsInput>) => {
  const r = validateCardFields(valid(over));
  return r.ok ? [] : r.errors;
};

test("una carta válida da los valores listos para guardar", () => {
  const r = validateCardFields(valid());
  assert.ok(r.ok);
  assert.equal(r.values.name, "Mi carta");
  assert.equal(r.values.slug, "mi-carta");
  assert.equal(r.values.artist, "Ana");
  assert.equal(r.values.description, null);
  assert.equal(r.values.score, 7.8);
  assert.equal(r.values.power, 7);
  assert.equal(r.values.sort_order, 3);
  assert.equal(r.values.released_at, "2026-12-01");
  assert.equal(r.values.variant_of, null);
});

test("los obligatorios faltantes dan su error, con el mensaje de siempre", () => {
  const r = validateCardFields(valid({ name: "", set_id: "", rarity: "", genre_id: "", trait_id: "", power: "" }));
  assert.ok(!r.ok);
  assert.deepEqual(
    r.errors.map((e) => [e.field, e.message]),
    [
      ["name", "El nombre es obligatorio."],
      ["set_id", "Elige una expansión."],
      ["rarity", "Rareza inválida."],
      ["genre_id", "Elige un Género."],
      ["trait_id", "Elige un Rasgo."],
      ["power", "Poder tiene que ser un entero entre 0 y 10."],
    ],
  );
});

test("poder: entero de 0 a 10, y vacío ya no cuenta como 0", () => {
  for (const ok of ["0", "10", "5"]) assert.deepEqual(errorsOf({ power: ok }), []);
  for (const mal of ["", "  ", "-1", "11", "2.5", "abc"]) {
    assert.equal(errorsOf({ power: mal })[0]?.field, "power", mal);
  }
});

test("puntaje: vacío o de 0 a 10", () => {
  for (const ok of ["", "0", "10", "9.9"]) assert.deepEqual(errorsOf({ score: ok }), []);
  for (const mal of ["-0.1", "10.1", "x"]) assert.equal(errorsOf({ score: mal })[0]?.field, "score", mal);
});

test("capítulo, sombra, tamaño e interlineado", () => {
  assert.deepEqual(errorsOf({ chapter_info: "a".repeat(90) }), []);
  assert.equal(errorsOf({ chapter_info: "a".repeat(91) })[0]?.field, "chapter_info");
  assert.equal(errorsOf({ name_shadow_intensity: "101" })[0]?.field, "name_shadow_intensity");
  assert.equal(errorsOf({ name_shadow_intensity: "-1" })[0]?.field, "name_shadow_intensity");
  assert.equal(errorsOf({ name_font_size: "0" })[0]?.field, "name_font_size");
  assert.equal(errorsOf({ name_line_height: "abc" })[0]?.field, "name_line_height");
});

test("orden vacío es 0, y un orden que no es número se rechaza", () => {
  const r = validateCardFields(valid({ sort_order: "" }));
  assert.ok(r.ok);
  assert.equal(r.values.sort_order, 0);
  assert.equal(errorsOf({ sort_order: "x" })[0]?.field, "sort_order");
});

test("slug vacío: un nombre sin letras ni números se rechaza", () => {
  const e = errorsOf({ name: "¿¿??", slug: "" });
  assert.deepEqual(e.map((x) => x.field), ["slug"]);
  // Con slug escrito a mano sí pasa; con nombre normal el slug sale del nombre.
  assert.deepEqual(errorsOf({ name: "¿¿??", slug: "mi-slug" }), []);
  assert.deepEqual(errorsOf({ name: "Carta 1", slug: "***" }).map((x) => x.field), ["slug"]);
});

test("parseCardFields lanza el primer error, con los mismos mensajes", () => {
  const fd = new FormData();
  fd.set("name", "");
  assert.throws(() => parseCardFields(fd), /El nombre es obligatorio\./);
  const fd2 = cardInputFromFormData(fd);
  assert.equal(fd2.sort_order, "0");
  assert.equal(fd2.name_shadow_intensity, "50");
});

test("una fila de la tabla y un formulario con los mismos valores dan exactamente lo mismo", () => {
  // Lo que arma el formulario de una carta (casillas como "on" solo si están marcadas).
  const form = new FormData();
  const campos: Record<string, string> = {
    name: "Mi carta", slug: "mi-carta", set_id: SET, description: "Lore", rarity: "epica", artist: "Ana",
    released_at: "2026-12-01", sort_order: "4", genre_id: GENRE, trait_id: TRAIT, power: "6", score: "",
    display_line_1: "", display_line_2: "", display_line_3: "", chapter_info: "Cap 1",
    name_shadow_intensity: "50", name_font_size: "10", name_line_height: "110", variant_of: "",
  };
  for (const [k, v] of Object.entries(campos)) form.set(k, v);
  form.set("is_active", "on");
  form.set("use_card_name_as_display", "on");
  form.set("apply_art_template", "on");

  const file = new File([new Uint8Array(4)], "a.png", { type: "image/png" });
  const row = {
    ...newRow({ key: "k", n: 1, cardId: "44444444-4444-4444-8444-444444444444", file }),
    name: "Mi carta", slug: "mi-carta", set_id: SET, description: "Lore", rarity: "epica", artist: "Ana",
    released_at: "2026-12-01", sort_order: "4", genre_id: GENRE, trait_id: TRAIT, power: "6", score: "",
    chapter_info: "Cap 1",
  };
  const fromRow = rowToFormData(row);
  assert.deepEqual(parseCardFields(fromRow), parseCardFields(form));
  // La imagen y el id viajan aparte; nunca hay archivo de impresión.
  assert.equal(fromRow.get("card_id"), row.cardId);
  assert.equal((fromRow.get("image_front") as File).name, "a.png");
  assert.equal(fromRow.get("print_front"), null);
  // Activa por defecto y sin casillas marcadas de más.
  assert.equal(parseCardFields(fromRow).is_active, true);
  assert.equal(parseCardFields(fromRow).is_fandom, false);
  assert.equal(parseCardFields(fromRow).is_secret, false);
});
