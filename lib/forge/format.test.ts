import test from "node:test";
import assert from "node:assert/strict";
import {
  addCopy,
  cardsLabel,
  forgeButton,
  forgeErrorText,
  freeCopies,
  itemEffectText,
  outcomeMessage,
  levelLabel,
  levelSteps,
  pruneSelection,
  removeCopy,
  selectionToInputs,
  selectionTotal,
  type Selection,
} from "./format.ts";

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

test("el botón: no hay límite de forjas, solo cuentan las cartas puestas", () => {
  const listo = forgeButton(true, 3, 3, 6);
  assert.deepEqual([listo.label, listo.disabled, listo.hint], ["Forjar", false, null]);
  assert.equal(forgeButton(true, 6, 3, 6).disabled, false);
});

test("el botón se apaga si faltan o sobran cartas, con su ayuda", () => {
  const poco = forgeButton(true, 2, 3, 6);
  assert.equal(poco.disabled, true);
  assert.equal(poco.hint, "Elige entre 3 y 6 cartas.");
  assert.equal(forgeButton(true, 7, 3, 6).disabled, true);
  assert.equal(forgeButton(false, 3, 3, 6).disabled, true);
});

test("lo que hace cada objeto, en una línea", () => {
  assert.equal(itemEffectText({ mode: "safe", target: null, multiplier: null, points: null }), "La forja no puede fallar");
  assert.equal(itemEffectText({ mode: "boost", target: "rare", multiplier: 2, points: null }), "x2 la posibilidad de rara");
  assert.equal(itemEffectText({ mode: "boost", target: "epic", multiplier: 3, points: null }), "x3 la posibilidad de épica");
  assert.equal(itemEffectText({ mode: "boost", target: "variant", multiplier: 1.5, points: null }), "x1,5 la posibilidad de variante");
  assert.equal(itemEffectText({ mode: "boost", target: "rare", multiplier: 1.25, points: null }), "x1,25 la posibilidad de rara");
  assert.equal(
    itemEffectText({ mode: "boost", target: "legendary", multiplier: null, points: 2 }),
    "Posibilidad de legendaria (+2 puntos)",
  );
});

test("el mensaje de la apertura según lo que salió", () => {
  assert.equal(outcomeMessage("common"), "La forja te dio una carta común");
  assert.equal(outcomeMessage("legendary"), "¡La forja dio una legendaria!");
  assert.equal(outcomeMessage("variant"), "¡La forja dio una variante!");
  assert.equal(outcomeMessage("rare"), "¡La forja funcionó!");
});

test("los errores conocidos se muestran tal cual y el resto se resume", () => {
  assert.equal(
    forgeErrorText("objeto_no_usable:sin_variante"),
    "Ninguna de las cartas puestas tiene una variante disponible. No se gastó nada.",
  );
  assert.equal(forgeErrorText("item_insuficiente"), "Ya no tienes ese objeto.");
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
