import assert from "node:assert/strict";
import { test } from "node:test";
import { DAILY_KINDS, addDays, adminDailyError, parseDailySettings, parseDay, readWeights } from "./admin.ts";

const weights = Object.fromEntries(DAILY_KINDS.map((k) => [k.kind, 5]));
const valid = { questionCount: 3, coinsPerCorrect: 10, perfectBonus: 20, secondsPerQuestion: 15, secondsExtraLong: 5, weights };

test("ajustes válidos pasan tal cual", () => {
  const result = parseDailySettings(valid);
  assert.ok(result.ok);
  assert.equal(Object.keys(result.settings.weights).length, 14);
});

test("0 segundos (sin límite) y peso 0 son válidos", () => {
  assert.ok(parseDailySettings({ ...valid, secondsPerQuestion: 0, weights: { ...weights, true_false: 0 } }).ok);
});

test("fuera de rango o no enteros se rechazan con su texto", () => {
  for (const patch of [
    { questionCount: 0 },
    { questionCount: 6 },
    { questionCount: 2.5 },
    { coinsPerCorrect: -1 },
    { perfectBonus: 10001 },
    { secondsPerQuestion: 301 },
    { secondsExtraLong: 121 },
    { secondsPerQuestion: "15" },
  ]) {
    const result = parseDailySettings({ ...valid, ...patch });
    assert.equal(result.ok, false, JSON.stringify(patch));
  }
  const bad = parseDailySettings({ ...valid, weights: { ...weights, who_said: 11 } });
  assert.ok(!bad.ok && bad.error.includes("¿Quién dijo la frase?"));
});

test("todos los pesos en 0 se rechazan (no habría reto)", () => {
  const result = parseDailySettings({ ...valid, weights: Object.fromEntries(DAILY_KINDS.map((k) => [k.kind, 0])) });
  assert.ok(!result.ok && result.error.includes("peso mayor que 0"));
});

test("un peso que falta se rechaza y uno de más se ignora", () => {
  const { true_false, ...sinUno } = weights;
  void true_false;
  assert.equal(parseDailySettings({ ...valid, weights: sinUno }).ok, false);
  const conExtra = parseDailySettings({ ...valid, weights: { ...weights, inventado: 9 } });
  assert.ok(conExtra.ok && !("inventado" in conExtra.settings.weights));
});

test("leer pesos de la base: lo que falta o viene mal queda en 5", () => {
  const read = readWeights({ true_false: 0, who_said: 11, hosts_agree: "7" });
  assert.equal(read.true_false, 0);
  assert.equal(read.who_said, 5);
  assert.equal(read.hosts_agree, 5);
  assert.equal(readWeights(null).genre_two, 5);
});

test("días: validar y sumar sin correrse", () => {
  assert.equal(parseDay("2026-12-10"), "2026-12-10");
  assert.equal(parseDay("2026-02-30"), null);
  assert.equal(parseDay("hoy"), null);
  assert.equal(addDays("2026-12-31", 1), "2027-01-01");
  assert.equal(addDays("2026-03-01", -1), "2026-02-28");
});

test("errores del admin traducidos", () => {
  assert.match(adminDailyError("ronda_ya_empezada"), /empezaron/);
  assert.match(adminDailyError("dia_no_permitido"), /30 días/);
  assert.match(adminDailyError("boom"), /Intenta de nuevo/);
});
