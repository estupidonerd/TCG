import { test } from "node:test";
import assert from "node:assert/strict";
import { equipErrorText, isDirty, previewOf, selectionFrom, thumbOf } from "./personalize.ts";
import type { PlayerCosmetic } from "./types.ts";

const c = (over: Partial<PlayerCosmetic>): PlayerCosmetic => ({
  id: "x", kind: "skin", name: "X", description: null, cover_url: null, mat_url: null, back_url: null, preview_url: null, ...over,
});
const conTodo = c({ id: "s1", cover_url: "c1.png", mat_url: "m1.png" });
const soCover = c({ id: "s2", cover_url: "c2.png" });
const soMat = c({ id: "s3", mat_url: "m3.png" });
const dorso = c({ id: "b1", kind: "back", back_url: "b1.png" });
const owned = [conTodo, soCover, soMat, dorso];

test("la selección sale de lo equipado; Base es null", () => {
  assert.deepEqual(selectionFrom({ equipped: { skin: conTodo, back: dorso } }), { skinId: "s1", backId: "b1" });
  assert.deepEqual(selectionFrom({ equipped: { skin: null, back: null } }), { skinId: null, backId: null });
});

test("hay algo por guardar solo si cambió alguna ranura", () => {
  assert.equal(isDirty({ skinId: "s1", backId: null }, { skinId: "s1", backId: null }), false);
  assert.equal(isDirty({ skinId: "s1", backId: null }, { skinId: "s2", backId: null }), true);
  assert.equal(isDirty({ skinId: null, backId: "b1" }, { skinId: null, backId: null }), true);
});

test("la vista previa: una skin sin mat quita el mat anterior, y una sin cover quita el cover", () => {
  assert.deepEqual(previewOf({ skinId: "s1", backId: "b1" }, owned), { coverUrl: "c1.png", matUrl: "m1.png", backUrl: "b1.png" });
  assert.deepEqual(previewOf({ skinId: "s2", backId: null }, owned), { coverUrl: "c2.png", matUrl: null, backUrl: null });
  assert.deepEqual(previewOf({ skinId: "s3", backId: null }, owned), { coverUrl: null, matUrl: "m3.png", backUrl: null });
});

test("Base quita todo, y un id que no es de ese tipo no se usa", () => {
  assert.deepEqual(previewOf({ skinId: null, backId: null }, owned), { coverUrl: null, matUrl: null, backUrl: null });
  assert.deepEqual(previewOf({ skinId: "b1", backId: "s1" }, owned), { coverUrl: null, matUrl: null, backUrl: null });
});

test("la imagen chica prefiere la vista previa y cae al archivo", () => {
  assert.equal(thumbOf(c({ preview_url: "p.png", cover_url: "c.png" })), "p.png");
  assert.equal(thumbOf(c({ back_url: "b.png", kind: "back" })), "b.png");
  assert.equal(thumbOf(c({ mat_url: "m.png" })), "m.png");
  assert.equal(thumbOf(c({})), null);
});

test("los errores de la base que se muestran tal cual, y el resto con un texto general", () => {
  assert.equal(equipErrorText("No tienes esa skin."), "No tienes esa skin.");
  assert.equal(equipErrorText("Los cosméticos están apagados por ahora."), "Los cosméticos están apagados por ahora.");
  assert.equal(equipErrorText("boom"), "No se pudo guardar. Intenta de nuevo.");
  assert.equal(equipErrorText(null), "No se pudo guardar. Intenta de nuevo.");
});
