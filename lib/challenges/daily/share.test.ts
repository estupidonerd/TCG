import assert from "node:assert/strict";
import { test } from "node:test";
import { buildShareText, formatDay, shareSquares } from "./share.ts";
import { dailyErrorCode, dailyErrorText } from "./types.ts";

test("cuadritos: verde si acertó, rojo si falló o se acabó el tiempo, en orden de posición", () => {
  const answered = [
    { position: 3, is_correct: true },
    { position: 1, is_correct: true },
    { position: 2, is_correct: false },
  ];
  assert.equal(shareSquares(answered, 3), "🟩🟥🟩");
});

test("una pregunta sin resolver cuenta como fallada y siempre salen tantos cuadritos como preguntas", () => {
  assert.equal(shareSquares([{ position: 1, is_correct: true }], 3), "🟩🟥🟥");
  assert.equal(shareSquares([], 5), "🟥🟥🟥🟥🟥");
});

test("el día se escribe en español sin correrse por la zona horaria", () => {
  assert.equal(formatDay("2026-12-10"), "10 de diciembre de 2026");
  assert.equal(formatDay("2026-01-01"), "1 de enero de 2026");
  assert.equal(formatDay("no es un día"), "no es un día");
});

test("el texto de compartir no lleva ninguna pregunta ni respuesta", () => {
  const text = buildShareText({
    day: "2026-12-10",
    answered: [
      { position: 1, is_correct: true },
      { position: 2, is_correct: true },
      { position: 3, is_correct: false },
    ],
    total: 3,
    url: "https://ejemplo.test/retos/diario",
  });
  assert.equal(text, "Estúpido Nerd TCG · Reto diario\n10 de diciembre de 2026 · 2/3\n🟩🟩🟥\nhttps://ejemplo.test/retos/diario");
});

test("los errores de la base se traducen a texto y los desconocidos no filtran nada", () => {
  assert.equal(dailyErrorCode("P0001: tiempo_no_vencido"), "tiempo_no_vencido");
  assert.equal(dailyErrorCode("connection reset"), null);
  assert.match(dailyErrorText("pregunta_no_actual"), /ya no es la actual/);
  assert.match(dailyErrorText("algo raro con detalles internos"), /Revisa tu conexión/);
  assert.ok(!dailyErrorText(undefined).includes("undefined"));
});
