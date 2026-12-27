import test from "node:test";
import assert from "node:assert/strict";
import { DEFAULT_PARAMS, leftoverLine, packsLine, parseParams, shouldShowRewardPopup, type PlayerReward } from "./reward.ts";

const premio = (cards_before: number, packs_granted: number, leftover_cards: number): PlayerReward => ({
  cards_before,
  packs_granted,
  leftover_cards,
  cards_per_pack: 6,
  coins_granted: 100,
  had_legendary: false,
});

test("los parámetros por defecto y lo que no se acepta", () => {
  assert.deepEqual(parseParams(DEFAULT_PARAMS), { cardsPerPack: 6, perLeftover: 10, base: 100, baseLegendary: 300 });
  assert.deepEqual(parseParams({ cardsPerPack: "8", perLeftover: "0", base: "0", baseLegendary: "5" }), {
    cardsPerPack: 8,
    perLeftover: 0,
    base: 0,
    baseLegendary: 5,
  });
  for (const bad of [{ cardsPerPack: 0 }, { cardsPerPack: 1.5 }, { perLeftover: -1 }, { base: "" }, { baseLegendary: "x" }]) {
    assert.equal(parseParams({ ...DEFAULT_PARAMS, ...bad }), null, JSON.stringify(bad));
  }
});

test("el popup solo sale en Abierto, desde el 7 de enero de 2027 y sin haberlo visto", () => {
  const ok = { accessMode: "open" as const, now: "2027-01-07T00:00:00-05:00", seen: false };
  assert.equal(shouldShowRewardPopup(ok), true);
  assert.equal(shouldShowRewardPopup({ ...ok, now: "2027-01-06T23:59:59-05:00" }), false);
  assert.equal(shouldShowRewardPopup({ ...ok, accessMode: "closed" }), false);
  assert.equal(shouldShowRewardPopup({ ...ok, accessMode: "notice" }), false);
  assert.equal(shouldShowRewardPopup({ ...ok, seen: true }), false);
  assert.equal(shouldShowRewardPopup({ ...ok, seen: null }), false);
  assert.equal(shouldShowRewardPopup({ ...ok, now: null }), false);
});

test("las líneas condicionales", () => {
  assert.equal(packsLine(premio(31, 5, 1)), "Tus 31 cartas de la beta se convirtieron en 5 sobres BetaRewards, uno por cada 6. Los abres en tu Buzón.");
  assert.equal(packsLine(premio(6, 1, 0)), "Tus 6 cartas de la beta se convirtieron en 1 sobre BetaRewards, uno por cada 6. Lo abres en tu Buzón.");
  assert.equal(packsLine(premio(5, 0, 5)), null);
  assert.equal(leftoverLine(premio(31, 5, 1)), "La carta que no alcanzó para otro sobre te la pagamos en monedas.");
  assert.equal(leftoverLine(premio(5, 0, 5)), "Las 5 cartas que no alcanzaron para otro sobre te las pagamos en monedas.");
  assert.equal(leftoverLine(premio(36, 6, 0)), null);
});
