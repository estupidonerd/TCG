import test from "node:test";
import assert from "node:assert/strict";
import { THEME_CHOICES, THEME_SCRIPT, parseThemeChoice, resolveTheme } from "./theme.ts";

test("de fábrica es Automático y solo se aceptan los tres valores", () => {
  assert.deepEqual([null, undefined, "", "azul", "auto", "light", "dark"].map(parseThemeChoice), [
    "auto",
    "auto",
    "auto",
    "auto",
    "auto",
    "light",
    "dark",
  ]);
});

test("Automático sigue al dispositivo, lo elegido manda y /admin siempre es claro", () => {
  assert.equal(resolveTheme("auto", true, "/coleccion"), "dark");
  assert.equal(resolveTheme("auto", false, "/coleccion"), "light");
  assert.equal(resolveTheme("light", true, "/coleccion"), "light");
  assert.equal(resolveTheme("dark", false, "/coleccion"), "dark");
  assert.equal(resolveTheme("dark", true, "/admin"), "light");
  assert.equal(resolveTheme("dark", true, "/admin/cards"), "light");
  assert.equal(resolveTheme("dark", true, "/administrar"), "dark");
});

// Corre el script del <head> con un navegador de mentira.
function runScript({ stored, prefersDark, pathname, broken = false }: { stored: string | null; prefersDark: boolean; pathname: string; broken?: boolean }) {
  const attrs: Record<string, string> = {};
  const localStorage = {
    getItem: () => {
      if (broken) throw new Error("sin almacenamiento");
      return stored;
    },
  };
  const window = { matchMedia: () => ({ matches: prefersDark }) };
  const document = {
    documentElement: { setAttribute: (k: string, v: string) => (attrs[k] = v) },
    querySelector: () => null,
  };
  new Function("localStorage", "window", "document", "location", THEME_SCRIPT)(localStorage, window, document, { pathname });
  return attrs["data-theme"];
}

test("el script del <head> decide lo mismo que resolveTheme", () => {
  for (const choice of THEME_CHOICES) {
    for (const prefersDark of [false, true]) {
      for (const pathname of ["/coleccion", "/admin", "/admin/sets", "/imprimir", "/"]) {
        assert.equal(runScript({ stored: choice, prefersDark, pathname }), resolveTheme(choice, prefersDark, pathname), `${choice} ${prefersDark} ${pathname}`);
      }
    }
  }
});

test("si no se puede leer lo guardado, se comporta como Automático", () => {
  assert.equal(runScript({ stored: "light", prefersDark: true, pathname: "/coleccion", broken: true }), "dark");
});
