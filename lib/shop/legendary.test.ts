import test from "node:test";
import assert from "node:assert/strict";
import { adminLegendaryError, countdownText, dayLabel, legendaryButton, legendaryErrorText, ownedCopiesNote, progressPercent } from "./legendary.ts";

test("la cuenta regresiva", () => {
  assert.equal(countdownText(28 * 86400), "28 días, 0 h");
  assert.equal(countdownText(86400 + 3 * 3600 + 59), "1 día, 3 h");
  assert.equal(countdownText(5 * 3600 + 20 * 60), "5 h 20 min");
  assert.equal(countdownText(14 * 60 + 5), "14 min");
  assert.equal(countdownText(40), "40 s");
  assert.equal(countdownText(-5), "0 s");
});

test("la barra de lo que lleva el jugador", () => {
  assert.equal(progressPercent(0, 2000), 0);
  assert.equal(progressPercent(1000, 2000), 50);
  assert.equal(progressPercent(1999, 2000), 99);
  assert.equal(progressPercent(5000, 2000), 100);
  assert.equal(progressPercent(10, 0), 100);
  assert.equal(progressPercent(-5, 2000), 0);
});

test("el botón según el estado", () => {
  assert.deepEqual(legendaryButton("ok"), { label: "Comprar", disabled: false });
  assert.deepEqual(legendaryButton("saldo_insuficiente"), { label: "Saldo insuficiente", disabled: true });
  assert.deepEqual(legendaryButton("ya_la_compraste"), { label: "Ya la has comprado en este ciclo", disabled: true });
  assert.equal(legendaryButton("sin_legendaria").disabled, true);
});

test("las fechas del ciclo se leen sin cambiar de día", () => {
  assert.equal(dayLabel("2027-01-07"), "jue 7 ene 2027");
  assert.equal(dayLabel("2027-02-03"), "mié 3 feb 2027");
  assert.equal(dayLabel("2026-12-10"), "jue 10 dic 2026");
  assert.equal(dayLabel("raro"), "raro");
});

test("el aviso de quien ya tiene copias de la carta (no bloquea)", () => {
  assert.equal(ownedCopiesNote(0), null);
  assert.match(ownedCopiesNote(1) ?? "", /Ya tienes 1 copia.*tendrás otra/);
  assert.match(ownedCopiesNote(3) ?? "", /Ya tienes 3 copias.*una más/);
});

test("los errores de la legendaria", () => {
  assert.match(legendaryErrorText("ya_la_compraste") ?? "", /no se te cobró/);
  assert.equal(legendaryErrorText("boom"), null);
  assert.match(adminLegendaryError("Este ciclo ya tiene compras: no se puede cambiar la carta."), /ya tiene compras/);
  assert.equal(adminLegendaryError("boom"), "No se pudo guardar. Intenta de nuevo.");
});

test("los errores del sobre de la compra (2.26) se muestran tal cual", () => {
  assert.equal(adminLegendaryError("La piel del sobre no es válida."), "La piel del sobre no es válida.");
  assert.match(adminLegendaryError("La imagen del sobre tiene que ser un archivo subido a la carpeta de sobres de la legendaria."), /carpeta de sobres/);
  assert.equal(adminLegendaryError("Esa no es la legendaria de un ciclo."), "Esa no es la legendaria de un ciclo.");
});
