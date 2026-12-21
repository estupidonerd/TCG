import test from "node:test";
import assert from "node:assert/strict";
import { numText, parseForgeItemForm, parseForgeSettings, parseSimulation, percentText, variantRuleText, forgeRulesLines } from "./admin.ts";

const BUENOS = {
  minCards: 3,
  maxCards: 6,
  keepCopies: 1,
  failFloor: 10,
  odds: {
    weights: { fail: 50, variant: 30, rare: 15, epic: 5 },
    per_copy: {
      rare_card: { rare: 3, epic: 1 },
      epic_card: { rare: 5, epic: 2 },
      variant_no_other: { rare: 6, epic: 2 },
    },
    per_extra_card: { rare: 1, epic: 0.5 },
    caps: { rare: 40, epic: 15 },
    levels: { rare: { medias: 20, altas: 30 }, epic: { medias: 7, altas: 11 } },
  },
  consolation: { comun: 1, rara: 3, epica: 8, legendaria: 0 },
};
const clon = () => JSON.parse(JSON.stringify(BUENOS));

test("los ajustes por defecto son válidos", () => {
  const r = parseForgeSettings(BUENOS);
  assert.equal(r.ok, true);
  if (r.ok) {
    assert.equal(r.value.odds.per_copy.variant_no_other.rare, 6);
    assert.equal(r.value.consolation.epica, 8);
  }
});

test("los ajustes inválidos se rechazan con su mensaje", () => {
  const mal1 = clon(); mal1.minCards = 7;
  assert.equal(parseForgeSettings(mal1).ok, false);
  const mal2 = clon(); mal2.maxCards = 21;
  assert.equal(parseForgeSettings(mal2).ok, false);
  const mal3 = clon(); mal3.keepCopies = 11;
  assert.equal(parseForgeSettings(mal3).ok, false);
  const mal4 = clon(); mal4.odds.weights.fail = -1;
  assert.equal(parseForgeSettings(mal4).ok, false);
  const mal5 = clon(); mal5.odds.levels.rare.medias = 99;
  assert.equal(parseForgeSettings(mal5).ok, false);
  const mal6 = clon(); mal6.odds.caps.rare = Number.NaN;
  assert.equal(parseForgeSettings(mal6).ok, false);
  const mal7 = clon(); mal7.consolation.rara = 2.5;
  assert.equal(parseForgeSettings(mal7).ok, false);
  const mal8 = clon(); mal8.consolation.comun = -1;
  assert.equal(parseForgeSettings(mal8).ok, false);
  assert.equal(parseForgeSettings(null).ok, false);
  assert.equal(parseForgeSettings({}).ok, false);
});

const ID = "3f2b8f0e-1c5a-4a52-9d6e-0a1b2c3d4e5f";

test("el simulador: cartas válidas y cantidad de simulaciones", () => {
  assert.equal(parseSimulation([{ card_id: ID, quantity: 3 }], 1000).ok, true);
  assert.equal(parseSimulation([], 1000).ok, false);
  assert.equal(parseSimulation([{ card_id: "x", quantity: 3 }], 1000).ok, false);
  assert.equal(parseSimulation([{ card_id: ID, quantity: 0 }], 1000).ok, false);
  assert.equal(parseSimulation([{ card_id: ID, quantity: 3 }], 0).ok, false);
  assert.equal(parseSimulation([{ card_id: ID, quantity: 3 }], 20001).ok, false);
  assert.equal(parseSimulation([{ card_id: ID, quantity: 3 }], 1.5).ok, false);
  const muchas = Array.from({ length: 21 }, () => ({ card_id: ID, quantity: 1 }));
  assert.equal(parseSimulation(muchas, 100).ok, false);
});

test("números y porcentajes con coma decimal", () => {
  assert.equal(numText(6), "6");
  assert.equal(numText(6.5), "6,5");
  assert.equal(numText(0.5), "0,5");
  assert.equal(percentText(0.3), "30 %");
  assert.equal(percentText(0.0714), "7,1 %");
  assert.equal(percentText(0), "0 %");
  assert.equal(percentText(1), "100 %");
});

test("la regla de la variante sale escrita con los números vigentes", () => {
  assert.equal(
    variantRuleText(BUENOS.odds),
    "Cada copia de variante puesta suma 6 a rara y 2 a épica, solo si no hay otra variante posible en la mezcla.",
  );
  const cambiados = clon(); cambiados.odds.per_copy.variant_no_other = { rare: 4.5, epic: 1 };
  assert.match(variantRuleText(cambiados.odds), /suma 4,5 a rara y 1 a épica/);
  const lineas = forgeRulesLines(BUENOS);
  assert.ok(lineas.some((l) => l.includes("solo si no hay otra variante posible en la mezcla")));
  assert.ok(lineas.some((l) => l.includes("por encima de 3")));
});

test("el piso del fallo va de 0 a 100", () => {
  for (const [value, ok] of [[0, true], [10, true], [100, true], [-1, false], [101, false], [Number.NaN, false]] as const) {
    const v = clon();
    v.failFloor = value;
    assert.equal(parseForgeSettings(v).ok, ok, String(value));
  }
});

const formulario = (campos: Record<string, string>) => {
  const f = new FormData();
  for (const [k, v] of Object.entries(campos)) f.set(k, v);
  return f;
};

test("objetos de forja: segura, boost y legendaria leen solo lo suyo", () => {
  const segura = parseForgeItemForm(formulario({ name: "Seguro", mode: "safe", multiplier: "3", max_quantity: "", active: "on" }));
  assert.deepEqual(segura, {
    ok: true,
    value: { id: null, name: "Seguro", mode: "safe", target: null, multiplier: null, points: null, maxQuantity: null, active: true },
  });
  const boost = parseForgeItemForm(formulario({ name: "Rara x2", mode: "boost", target: "rare", multiplier: "2,5", points: "4" }));
  assert.equal(boost.ok, true);
  if (boost.ok) assert.deepEqual([boost.value.multiplier, boost.value.points, boost.value.active], [2.5, null, false]);
  const leg = parseForgeItemForm(formulario({ name: "Leg", mode: "boost", target: "legendary", points: "2", multiplier: "9" }));
  assert.equal(leg.ok, true);
  if (leg.ok) assert.deepEqual([leg.value.multiplier, leg.value.points], [null, 2]);
});

test("objetos de forja: el multiplicador acepta decimales, con coma o con punto", () => {
  for (const [texto, valor] of [["1,25", 1.25], ["1.25", 1.25], ["1,5", 1.5], ["2", 2]] as const) {
    const r = parseForgeItemForm(formulario({ name: "a", mode: "boost", target: "rare", multiplier: texto }));
    assert.equal(r.ok, true, texto);
    if (r.ok) assert.equal(r.value.multiplier, valor);
  }
});

test("objetos de forja: los valores inválidos se rechazan", () => {
  const malos: Record<string, string>[] = [
    { name: "", mode: "safe" },
    { name: "x".repeat(61), mode: "safe" },
    { name: "a", mode: "otro" },
    { name: "a", mode: "boost", target: "comun", multiplier: "2" },
    { name: "a", mode: "boost", target: "rare", multiplier: "1" },
    { name: "a", mode: "boost", target: "rare", multiplier: "" },
    { name: "a", mode: "boost", target: "legendary", points: "0" },
    { name: "a", mode: "boost", target: "legendary", points: "101" },
    { name: "a", mode: "safe", max_quantity: "0" },
  ];
  for (const campos of malos) assert.equal(parseForgeItemForm(formulario(campos)).ok, false, JSON.stringify(campos));
});
