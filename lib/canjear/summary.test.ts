import test from "node:test";
import assert from "node:assert/strict";
import { copiesOwned, summaryLine, summaryTitle } from "./summary.ts";

const carta = (card_id: string, rarity: "comun" | "rara" | "epica" | "legendaria", is_new: boolean, quantity: number) => ({
  card_id,
  rarity,
  is_new,
  quantity,
});

test("el título, en singular y plural", () => {
  assert.equal(summaryTitle(1), "Obtuviste 1 carta");
  assert.equal(summaryTitle(5), "Obtuviste 5 cartas");
});

test("la línea cuenta nuevas, repetidas y cada rareza, sin ceros", () => {
  assert.equal(
    summaryLine([carta("a", "comun", true, 1), carta("b", "comun", false, 3), carta("c", "rara", true, 1), carta("d", "epica", false, 2)]),
    "2 nuevas · 2 repetidas · 2 comunes · 1 rara · 1 épica",
  );
  assert.equal(summaryLine([carta("a", "legendaria", true, 1)]), "1 nueva · 1 legendaria");
  assert.equal(summaryLine([carta("a", "comun", false, 2)]), "1 repetida · 1 común");
});

test("si una carta sale dos veces, las copias son las del final", () => {
  const cards = [carta("a", "comun", true, 1), carta("a", "comun", false, 2), carta("b", "rara", false, 4)];
  assert.equal(copiesOwned(cards, "a"), 2);
  assert.equal(copiesOwned(cards, "b"), 4);
  assert.equal(copiesOwned(cards, "z"), 0);
});
