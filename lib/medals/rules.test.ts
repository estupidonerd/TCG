import { test } from "node:test";
import assert from "node:assert/strict";
import { RULE_TYPES, paramsFromFields, ruleDef, describeRule, fieldValuesFromRule, ruleEvaluation, ruleFromFields, validateRule } from "./rules.ts";

const A = "11111111-1111-4111-8111-111111111111";
const B = "22222222-2222-4222-8222-222222222222";

test("el registro trae los tres tipos de 1.3 y los diez de historial", () => {
  assert.deepEqual(RULE_TYPES, ["card_count", "time_window", "specific_cards", "forge_successes", "forge_failures", "streak_best", "season_rank", "packs_opened", "trade_partners", "gift_recipients", "coins_earned", "shop_purchases", "daily_completed"]);
});

test("cuándo se revisa cada tipo", () => {
  assert.equal(ruleEvaluation({ type: "card_count", threshold: 25 }), "collection");
  assert.equal(ruleEvaluation({ type: "specific_cards", card_ids: [A] }), "collection");
  assert.equal(ruleEvaluation({ type: "time_window", start: null, end: null }), "on_demand");
  assert.equal(ruleEvaluation({ type: "inventado" }), null);
  assert.equal(ruleEvaluation(null), null);
});

test("card_count: arma la regla y rechaza lo que no es un entero en rango", () => {
  assert.deepEqual(ruleFromFields("card_count", { threshold: "25" }), { ok: true, rule: { type: "card_count", threshold: 25 } });
  for (const bad of ["", "0", "-3", "2.5", "abc", "100001"]) {
    assert.equal(ruleFromFields("card_count", { threshold: bad }).ok, false, bad);
  }
});

test("time_window: los dos extremos son opcionales y el día tiene que existir", () => {
  assert.deepEqual(ruleFromFields("time_window", { start: "2026-10-22", end: "2026-11-30" }), {
    ok: true,
    rule: { type: "time_window", start: "2026-10-22", end: "2026-11-30" },
  });
  assert.deepEqual(ruleFromFields("time_window", { start: "", end: "2026-11-30" }), {
    ok: true,
    rule: { type: "time_window", start: null, end: "2026-11-30" },
  });
  assert.deepEqual(ruleFromFields("time_window", {}), { ok: true, rule: { type: "time_window", start: null, end: null } });
  assert.equal(ruleFromFields("time_window", { start: "2026-02-30" }).ok, false);
  assert.equal(ruleFromFields("time_window", { start: "22/10/2026" }).ok, false);
  const reversed = ruleFromFields("time_window", { start: "2026-12-01", end: "2026-11-30" });
  assert.equal(reversed.ok, false);
  if (!reversed.ok) assert.match(reversed.error, /inicio/i);
});

test("specific_cards: pide al menos una carta, valida los ids y quita repetidas", () => {
  assert.deepEqual(ruleFromFields("specific_cards", { card_ids: [A, B, A.toUpperCase()] }), {
    ok: true,
    rule: { type: "specific_cards", card_ids: [A, B] },
  });
  assert.equal(ruleFromFields("specific_cards", { card_ids: [] }).ok, false);
  assert.equal(ruleFromFields("specific_cards", {}).ok, false);
  assert.equal(ruleFromFields("specific_cards", { card_ids: ["no-es-uuid"] }).ok, false);
  const tooMany = Array.from({ length: 201 }, (_, i) => `00000000-0000-4000-8000-${String(i).padStart(12, "0")}`);
  assert.equal(ruleFromFields("specific_cards", { card_ids: tooMany }).ok, false);
});

test("un tipo que no está en el registro se rechaza", () => {
  assert.equal(ruleFromFields("tipo_que_no_existe", { threshold: "3" }).ok, false);
  assert.equal(validateRule({ type: "tipo_que_no_existe" }), "Ese tipo de regla no existe.");
});

test("validateRule acepta las reglas bien formadas (las de la semilla) y rechaza las rotas", () => {
  assert.equal(validateRule({ type: "card_count", threshold: 25 }), null);
  assert.equal(validateRule({ type: "time_window", start: "2026-10-22", end: "2026-11-30" }), null);
  assert.equal(validateRule({ type: "specific_cards", card_ids: [A] }), null);
  assert.notEqual(validateRule({ type: "card_count" }), null);
  assert.notEqual(validateRule({ type: "specific_cards", card_ids: [] }), null);
  assert.notEqual(validateRule(null), null);
  assert.notEqual(validateRule([]), null);
});

test("describeRule resume cada regla en una frase", () => {
  assert.equal(describeRule({ type: "card_count", threshold: 50 }), "50 cartas distintas");
  assert.equal(describeRule({ type: "time_window", start: "2026-10-22", end: "2026-11-30" }), "Se registró entre el 22/10/2026 y el 30/11/2026");
  assert.equal(describeRule({ type: "time_window", start: null, end: "2026-11-30" }), "Se registró hasta el 30/11/2026");
  assert.equal(describeRule({ type: "time_window", start: "2026-10-22", end: null }), "Se registró desde el 22/10/2026");
  assert.equal(describeRule({ type: "specific_cards", card_ids: [A] }), "Tener 1 carta específica");
  assert.equal(describeRule({ type: "specific_cards", card_ids: [A, B] }), "Tener 2 cartas específicas");
  assert.equal(describeRule({ type: "inventado" }), "Regla desconocida");
  assert.equal(describeRule(null), "");
});

test("los valores del formulario salen de la regla guardada y vuelven a armar la misma regla", () => {
  for (const rule of [
    { type: "card_count", threshold: 100 },
    { type: "time_window", start: "2026-10-22", end: null },
    { type: "specific_cards", card_ids: [A, B] },
  ]) {
    const values = fieldValuesFromRule(rule);
    assert.deepEqual(ruleFromFields(rule.type, values), { ok: true, rule });
  }
});

test("reglas de historial (1.3.B): tipos, campo por nivel y rareza opcional", () => {
  const history = ["forge_successes", "forge_failures", "streak_best", "season_rank", "packs_opened", "trade_partners", "gift_recipients", "coins_earned", "shop_purchases", "daily_completed"];
  for (const type of history) {
    const def = ruleDef(type);
    assert.equal(def?.evaluation, "history", type);
    assert.equal(def?.levelField, type === "season_rank" ? "rank" : "threshold", type);
    assert.ok(describeRule({ type, threshold: 3, rank: 3 }).includes("3"), type);
  }
  assert.deepEqual(paramsFromFields("card_count", { rarity: "legendaria" }), { ok: true, params: { rarity: "legendaria" } });
  assert.deepEqual(paramsFromFields("card_count", { rarity: "" }), { ok: true, params: {} });
  assert.equal(paramsFromFields("card_count", { rarity: "mitica" }).ok, false);
  assert.equal(describeRule({ type: "card_count", threshold: 10, rarity: "legendaria" }), "10 cartas legendarias distintas");
  assert.equal(describeRule({ type: "season_rank", rank: 1 }), "Ganar una temporada");
});
