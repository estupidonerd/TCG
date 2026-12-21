import { test } from "node:test";
import assert from "node:assert/strict";
import { adminMedalError } from "./admin.ts";

test("los mensajes conocidos de la base se muestran tal cual", () => {
  assert.equal(adminMedalError("Ese jugador ya tiene esa medalla."), "Ese jugador ya tiene esa medalla.");
  assert.equal(adminMedalError("error: Esa medalla está desactivada. (P0001)"), "Esa medalla está desactivada.");
  assert.equal(adminMedalError("La regla de la medalla no es válida."), "La regla de la medalla no es válida.");
});

test("lo desconocido sale como un mensaje genérico", () => {
  assert.equal(adminMedalError("duplicate key value violates unique constraint"), "No se pudo guardar. Intenta de nuevo.");
  assert.equal(adminMedalError(null), "No se pudo guardar. Intenta de nuevo.");
  assert.equal(adminMedalError("x", "No se pudo."), "No se pudo.");
});
