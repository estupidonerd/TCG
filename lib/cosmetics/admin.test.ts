import { test } from "node:test";
import assert from "node:assert/strict";
import { adminCosmeticError, deleteConfirmText, extraChoiceWarning, extraOptionLabel, filesLeftError, finalUrl, parseCosmeticForm, replacedUrls } from "./admin.ts";

const form = (entries: Record<string, string>) => {
  const f = new FormData();
  for (const [k, v] of Object.entries(entries)) f.set(k, v);
  return f;
};

test("el formulario de un cosmético en venta", () => {
  const r = parseCosmeticForm(form({ kind: "skin", name: " Skin uno ", price: "450", global_stock: "9", per_user_limit: "2", per_user_period: "week", active: "on" }));
  assert.ok(r.ok);
  assert.deepEqual(r.value, { id: null, kind: "skin", name: "Skin uno", description: null, active: true, price: 450, globalStock: 9, perUserLimit: 2, perUserPeriod: "week" });
});

test("sin precio es solo premio; sin límite no hay período", () => {
  const r = parseCosmeticForm(form({ kind: "back", name: "Dorso", price: "", per_user_period: "day" }));
  assert.ok(r.ok);
  assert.equal(r.value.price, null);
  assert.equal(r.value.perUserLimit, null);
  assert.equal(r.value.perUserPeriod, null);
  assert.equal(r.value.active, false);
});

test("un límite sin período se toma «en total»", () => {
  const r = parseCosmeticForm(form({ kind: "back", name: "D", per_user_limit: "1" }));
  assert.ok(r.ok);
  assert.equal(r.value.perUserPeriod, "forever");
});

test("lo inválido se rechaza con un texto claro", () => {
  const err = (e: Record<string, string>) => {
    const r = parseCosmeticForm(form(e));
    return r.ok ? "ok" : r.error;
  };
  assert.match(err({ kind: "marco", name: "x" }), /skin o dorso/);
  assert.match(err({ kind: "skin", name: "  " }), /nombre es obligatorio/);
  assert.match(err({ kind: "skin", name: "x", price: "0" }), /El precio/);
  assert.match(err({ kind: "skin", name: "x", price: "1.5" }), /El precio/);
  assert.match(err({ kind: "skin", name: "x", global_stock: "-1" }), /El stock/);
  assert.match(err({ kind: "skin", name: "x", per_user_limit: "0" }), /límite/);
  assert.match(err({ kind: "skin", name: "x", per_user_limit: "1", per_user_period: "siempre" }), /período/);
  assert.match(err({ kind: "skin", name: "x", id: "no-es-uuid" }), /no es válido/);
  assert.match(err({ kind: "skin", name: "x".repeat(81) }), /80 letras/);
});

test("qué archivo queda: el nuevo, ninguno si se quita, o el de siempre", () => {
  assert.equal(finalUrl("viejo", { newUrl: "nuevo", remove: false }), "nuevo");
  assert.equal(finalUrl("viejo", { newUrl: null, remove: true }), null);
  assert.equal(finalUrl("viejo", { newUrl: null, remove: false }), "viejo");
  assert.equal(finalUrl(null, { newUrl: null, remove: false }), null);
});

test("los archivos viejos que sobran tras el cambio", () => {
  assert.deepEqual(replacedUrls(["a", "b", null], ["a", "c", null]), ["b"]);
  assert.deepEqual(replacedUrls(["a"], ["a"]), []);
  assert.deepEqual(replacedUrls([null], [null]), []);
});

test("una skin no puede quedarse sin cover ni mat; un dorso, sin archivo", () => {
  assert.equal(filesLeftError("skin", { cover: "c", mat: null, back: null }), null);
  assert.equal(filesLeftError("skin", { cover: null, mat: null, back: null }), "Una skin necesita al menos el cover o el mat.");
  assert.equal(filesLeftError("back", { cover: null, mat: null, back: null }), "Un dorso necesita su archivo.");
  assert.equal(filesLeftError("back", { cover: null, mat: null, back: "b" }), null);
});

test("los mensajes de la base se muestran tal cual, y el resto con un prefijo", () => {
  assert.equal(adminCosmeticError("Un dorso necesita su archivo."), "Un dorso necesita su archivo.");
  assert.equal(adminCosmeticError("El stock no puede ser menor que lo ya vendido (3)."), "El stock no puede ser menor que lo ya vendido (3).");
  assert.equal(adminCosmeticError("boom"), "No se pudo guardar: boom");
  assert.equal(adminCosmeticError(null), "No se pudo guardar. Intenta de nuevo.");
});

test("la confirmación de borrar dice cuántos jugadores lo tienen", () => {
  assert.match(deleteConfirmText("Skin", 0, false), /Nadie lo tiene todavía\./);
  assert.match(deleteConfirmText("Skin", 1, false), /Lo tiene 1 jugador y se le quitará\./);
  assert.match(deleteConfirmText("Skin", 12, false), /Lo tienen 12 jugadores y se les quitará\./);
  assert.match(deleteConfirmText("Skin", 2, true), /ya tiene compras: se queda apagado/);
  assert.match(deleteConfirmText("Skin", 2, false), /no se puede deshacer/);
  assert.doesNotMatch(deleteConfirmText("Skin", 2, false), /compras/);
});

test("las opciones del selector de extras: nombre, apagado y en venta", () => {
  assert.equal(extraOptionLabel({ name: "Skin", active: true, item: null }), "Skin");
  assert.equal(extraOptionLabel({ name: "Skin", active: false, item: null }), "Skin (apagado)");
  assert.equal(extraOptionLabel({ name: "Dorso", active: true, item: { price: 200 } }), "Dorso (en venta)");
  assert.equal(extraOptionLabel({ name: "Dorso", active: false, item: { price: 200 } }), "Dorso (apagado, en venta)");
});

test("elegir un cosmético apagado avisa; uno activo o ninguno, no", () => {
  assert.equal(extraChoiceWarning(null), null);
  assert.equal(extraChoiceWarning({ name: "S", active: true }), null);
  assert.match(extraChoiceWarning({ name: "S", active: false }) ?? "", /«S» está apagado: no se entregará/);
});
