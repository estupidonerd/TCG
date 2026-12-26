import assert from "node:assert/strict";
import { test } from "node:test";
import { SETTINGS_SECTIONS, visibleSections } from "./sections.ts";
import { removeBlocked, restoreBlocked } from "./blocked.ts";

test("hoy se ven «Tu cuenta», «Usuarios bloqueados», «Apariencia» y «Personalizar», en ese orden (la cuenta primero)", () => {
  assert.deepEqual(visibleSections(), ["cuenta", "bloqueados", "apariencia", "personalizar"]);
});

test("las cuatro están encendidas (Personalizar la oculta la página si no hay cosméticos)", () => {
  assert.deepEqual(SETTINGS_SECTIONS.map((s) => s.id), ["cuenta", "bloqueados", "apariencia", "personalizar"]);
  assert.deepEqual(SETTINGS_SECTIONS.filter((s) => !s.enabled), []);
});

test("una sección apagada no sale", () => {
  const apagada = SETTINGS_SECTIONS.map((s) => (s.id === "apariencia" ? { ...s, enabled: false } : s));
  assert.deepEqual(visibleSections(apagada), ["cuenta", "bloqueados", "personalizar"]);
});

test("quitar un bloqueado deja a los demás tal cual", () => {
  const lista = [{ blockedId: "a" }, { blockedId: "b" }, { blockedId: "c" }];
  assert.deepEqual(removeBlocked(lista, "b").map((e) => e.blockedId), ["a", "c"]);
  assert.equal(removeBlocked(lista, "z").length, 3);
  assert.equal(lista.length, 3, "no modifica la lista original");
});

test("si el borrado falla, la entrada vuelve a su mismo lugar y no se duplica", () => {
  const lista = [{ blockedId: "a" }, { blockedId: "b" }, { blockedId: "c" }];
  const sin = removeBlocked(lista, "b");
  const de_vuelta = restoreBlocked(sin, { blockedId: "b" }, 1);
  assert.deepEqual(de_vuelta.map((e) => e.blockedId), ["a", "b", "c"]);
  assert.deepEqual(restoreBlocked(de_vuelta, { blockedId: "b" }, 0).map((e) => e.blockedId), ["a", "b", "c"]);
  assert.deepEqual(restoreBlocked([], { blockedId: "x" }, 5).map((e) => e.blockedId), ["x"]);
});
