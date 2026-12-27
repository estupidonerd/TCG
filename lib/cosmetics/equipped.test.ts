import { test } from "node:test";
import assert from "node:assert/strict";
import { equippedFrom, hasAnythingToPersonalize, isMatExcluded } from "./equipped.ts";
import type { MyCosmetics, PlayerCosmetic } from "./types.ts";

const skin: PlayerCosmetic = { id: "s", kind: "skin", name: "S", description: null, cover_url: "c.png", mat_url: "m.png", back_url: null, preview_url: null };
const back: PlayerCosmetic = { id: "b", kind: "back", name: "B", description: null, cover_url: null, mat_url: null, back_url: "b.png", preview_url: null };
const my = (over: Partial<MyCosmetics>): MyCosmetics => ({
  enabled: true,
  owned: [],
  equipped: { skin: null, back: null },
  has_skin: false,
  has_back: false,
  ...over,
});

test("sin datos o apagado, todo es Base", () => {
  const none = { coverUrl: null, matUrl: null, backUrl: null };
  assert.deepEqual(equippedFrom(null), none);
  assert.deepEqual(equippedFrom(undefined), none);
  assert.deepEqual(equippedFrom(my({ enabled: false, equipped: { skin, back } })), none);
});

test("lo equipado: el cover y el mat de la skin, y el dorso", () => {
  assert.deepEqual(equippedFrom(my({ equipped: { skin, back } })), { coverUrl: "c.png", matUrl: "m.png", backUrl: "b.png" });
  assert.deepEqual(equippedFrom(my({ equipped: { skin, back: null } })), { coverUrl: "c.png", matUrl: "m.png", backUrl: null });
  assert.deepEqual(equippedFrom(my({ equipped: { skin: null, back } })), { coverUrl: null, matUrl: null, backUrl: "b.png" });
});

test("una skin sin mat no deja ningún mat; una sin cover, ningún cover", () => {
  assert.equal(equippedFrom(my({ equipped: { skin: { ...skin, mat_url: null }, back: null } })).matUrl, null);
  assert.equal(equippedFrom(my({ equipped: { skin: { ...skin, cover_url: null }, back: null } })).coverUrl, null);
});

test("el mat no va en /admin ni en /imprimir (ni en sus subrutas)", () => {
  for (const p of ["/admin", "/admin/cards", "/admin/retos/tienda", "/imprimir", "/imprimir/postal"]) assert.equal(isMatExcluded(p), true, p);
  for (const p of ["/", "/coleccion", "/ajustes", "/mercado/tienda", "/administrador", "/imprimirx"]) assert.equal(isMatExcluded(p), false, p);
  assert.equal(isMatExcluded(null), false);
});

test("«Personalizar» solo sale si hay algo que elegir y los cosméticos están encendidos", () => {
  assert.equal(hasAnythingToPersonalize(null), false);
  assert.equal(hasAnythingToPersonalize(my({})), false);
  assert.equal(hasAnythingToPersonalize(my({ has_skin: true })), true);
  assert.equal(hasAnythingToPersonalize(my({ has_back: true })), true);
  assert.equal(hasAnythingToPersonalize(my({ enabled: false, has_back: true })), false);
});
