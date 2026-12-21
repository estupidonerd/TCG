import assert from "node:assert/strict";
import test from "node:test";
import { isSecretCard, visibleInCollection } from "./secret.ts";

test("una carta normal no es secreta", () => {
  assert.equal(isSecretCard({ variant_of: null, is_secret: false }), false);
  assert.equal(isSecretCard({ variant_of: null }), false);
  assert.equal(isSecretCard({}), false);
});

test("una variante es secreta aunque no esté marcada", () => {
  assert.equal(isSecretCard({ variant_of: "base", is_secret: false }), true);
  assert.equal(isSecretCard({ variant_of: "base" }), true);
});

test("una carta marcada is_secret es secreta", () => {
  assert.equal(isSecretCard({ variant_of: null, is_secret: true }), true);
});

const cards = [
  { id: "n1", variant_of: null, is_secret: false, quantity: 0 },
  { id: "n2", variant_of: null, is_secret: false, quantity: 2 },
  { id: "marcada-sin", variant_of: null, is_secret: true, quantity: 0 },
  { id: "marcada-con", variant_of: null, is_secret: true, quantity: 1 },
  { id: "var-sin", variant_of: "n1", is_secret: false, quantity: 0 },
  { id: "var-con", variant_of: "n1", is_secret: false, quantity: 3 },
];

test("la Colección solo trae las secretas que el jugador ya tiene", () => {
  const ids = visibleInCollection(cards).map((c) => c.id);
  assert.deepEqual(ids, ["n1", "n2", "marcada-con", "var-con"]);
});

test("las normales siempre se mandan, las tenga o no el jugador", () => {
  assert.ok(visibleInCollection(cards).some((c) => c.id === "n1" && c.quantity === 0));
});

test("marcar o desmarcar no cambia lo que el jugador ya tiene", () => {
  const antes = visibleInCollection(cards.map((c) => ({ ...c, is_secret: false })));
  const despues = visibleInCollection(cards);
  const conseguidas = (list: typeof cards) => list.filter((c) => c.quantity > 0).map((c) => c.id);
  assert.deepEqual(conseguidas(despues), conseguidas(antes));
});

test("una carta de medalla (is_medal_reward) es secreta y la Colección solo la trae si el jugador la tiene", () => {
  assert.equal(isSecretCard({ variant_of: null, is_secret: false, is_medal_reward: true }), true);
  assert.equal(isSecretCard({ is_medal_reward: true }), true);
  assert.equal(isSecretCard({ variant_of: null, is_secret: false, is_medal_reward: false }), false);
  const ids = visibleInCollection([
    { id: "m-sin", is_medal_reward: true, quantity: 0 },
    { id: "m-con", is_medal_reward: true, quantity: 1 },
    { id: "normal", is_medal_reward: false, quantity: 0 },
  ]).map((c) => c.id);
  assert.deepEqual(ids, ["m-con", "normal"]);
});
