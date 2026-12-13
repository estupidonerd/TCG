import test from "node:test";
import assert from "node:assert/strict";
import {
  BLOCKED_TEXT,
  addCopy,
  cardsLabel,
  forgeButton,
  forgeErrorText,
  freeCopies,
  levelLabel,
  levelSteps,
  pruneSelection,
  removeCopy,
  selectionToInputs,
  selectionTotal,
  type Selection,
} from "./format.ts";
import type { ForgePreview } from "./types.ts";

const carta = (card_id: string, available: number) => ({ card_id, available });

test("poner copias: sin pasar de lo que sobra ni del máximo", () => {
  let sel: Selection = new Map();
  sel = addCopy(sel, carta("a", 2), 3);
  sel = addCopy(sel, carta("a", 2), 3);
  assert.equal(sel.get("a"), 2);
  // La tercera copia de «a» no cabe (solo sobran 2): la selección no cambia.
  assert.equal(addCopy(sel, carta("a", 2), 3), sel);
  sel = addCopy(sel, carta("b", 5), 3);
  assert.equal(selectionTotal(sel), 3);
  // El máximo (3) ya se alcanzó.
  assert.equal(addCopy(sel, carta("b", 5), 3), sel);
});

test("quitar copias: la última saca la carta de la selección", () => {
  let sel: Selection = new Map([["a", 2]]);
  sel = removeCopy(sel, "a");
  assert.equal(sel.get("a"), 1);
  sel = removeCopy(sel, "a");
  assert.equal(sel.has("a"), false);
  const igual = removeCopy(sel, "a");
  assert.equal(igual, sel);
});

test("las copias libres y la lista que se manda a la base", () => {
  const sel: Selection = new Map([["a", 2], ["b", 1]]);
  assert.equal(freeCopies(sel, carta("a", 3)), 1);
  assert.equal(freeCopies(sel, carta("c", 4)), 4);
  assert.equal(freeCopies(sel, carta("b", 1)), 0);
  assert.deepEqual(selectionToInputs(sel), [
    { card_id: "a", quantity: 2 },
    { card_id: "b", quantity: 1 },
  ]);
});

test("si la lista de cartas cambia, la selección se ajusta a lo que hay", () => {
  const sel: Selection = new Map([["a", 3], ["b", 1], ["z", 2]]);
  const ajustada = pruneSelection(sel, [carta("a", 2), carta("b", 0)]);
  assert.deepEqual(Array.from(ajustada.entries()), [["a", 2]]);
});

test("niveles del medidor", () => {
  assert.equal(levelLabel("bajas"), "Bajas");
  assert.equal(levelLabel("medias"), "Medias");
  assert.equal(levelLabel("altas"), "Altas");
  assert.equal(levelSteps("bajas"), 1);
  assert.equal(levelSteps("medias"), 2);
  assert.equal(levelSteps("altas"), 3);
});

const preview = (over: Partial<ForgePreview>): ForgePreview => ({
  has_variant: false,
  rare_level: "bajas",
  epic_level: "bajas",
  free_available: true,
  tokens: 0,
  total: 3,
  min: 3,
  max: 6,
  can_forge: true,
  ...over,
});

test("el botón: gratis, con ficha o bloqueado, según los textos pedidos", () => {
  const gratis = forgeButton(preview({}), 3, 3, 6);
  assert.deepEqual([gratis.kind, gratis.label, gratis.disabled], ["forge", "Forjar", false]);
  const extra = forgeButton(preview({ free_available: false, tokens: 2 }), 4, 3, 6);
  assert.deepEqual([extra.kind, extra.label, extra.disabled], ["extra", "Usar forja extra (tienes 2)", false]);
  const bloqueado = forgeButton(preview({ free_available: false, tokens: 0 }), 4, 3, 6);
  assert.deepEqual([bloqueado.kind, bloqueado.label, bloqueado.disabled], ["blocked", BLOCKED_TEXT, true]);
  assert.equal(BLOCKED_TEXT, "Ya forjaste hoy. Vuelve mañana o consigue una forja extra en la tienda.");
});

test("el botón se apaga si faltan o sobran cartas, con su ayuda", () => {
  const poco = forgeButton(preview({}), 2, 3, 6);
  assert.equal(poco.disabled, true);
  assert.equal(poco.hint, "Elige entre 3 y 6 cartas.");
  const mucho = forgeButton(preview({}), 7, 3, 6);
  assert.equal(mucho.disabled, true);
  const sinPreview = forgeButton(null, 3, 3, 6);
  assert.equal(sinPreview.disabled, true);
});

test("los errores conocidos se muestran tal cual y el resto se resume", () => {
  assert.equal(forgeErrorText("sin_forja_disponible"), BLOCKED_TEXT);
  assert.equal(forgeErrorText("Elige entre 3 y 6 cartas para forjar."), "Elige entre 3 y 6 cartas para forjar.");
  assert.equal(
    forgeErrorText('No puedes usar 2 copias de "Ryu": solo puedes usar hasta 1.'),
    'No puedes usar 2 copias de "Ryu": solo puedes usar hasta 1.',
  );
  assert.equal(forgeErrorText("Las cartas legendarias no se pueden forjar."), "Las cartas legendarias no se pueden forjar.");
  assert.equal(forgeErrorText("permission denied for function forge_cards"), "No se pudo completar. Intenta de nuevo.");
  assert.equal(forgeErrorText(undefined), "No se pudo completar. Intenta de nuevo.");
});

test("cartas en singular y plural", () => {
  assert.equal(cardsLabel(1), "1 carta");
  assert.equal(cardsLabel(4), "4 cartas");
});
