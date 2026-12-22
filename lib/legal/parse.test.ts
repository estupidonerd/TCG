import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { LEGAL_END, LEGAL_START, parseInline, parseLegalDocs } from "./parse.ts";

const archivo = [
  "Línea de arriba que no se publica",
  LEGAL_START,
  "",
  "# Política de privacidad y tratamiento de datos",
  "*Última actualización: [COMPLETAR: fecha]*",
  "## 1. Quién",
  "Escríbenos a ayuda@ejemplo.com o ve a sic.gov.co.",
  "- **Uno:** a",
  "- dos",
  "Después de la lista.",
  "---",
  "# Términos de uso",
  "## 10. Tus datos",
  "Está en la Política de privacidad.",
  LEGAL_END,
  "Línea de abajo que tampoco se publica.",
].join("\n");

test("solo se publica lo que está entre las marcas, en dos documentos", () => {
  const { privacidad, terminos } = parseLegalDocs(archivo);
  const todo = JSON.stringify([privacidad, terminos]);
  assert.ok(!todo.includes("se publica"));
  assert.deepEqual(privacidad.map((b) => b.type), ["h1", "p", "h2", "p", "ul", "p"]);
  assert.deepEqual(terminos.map((b) => b.type), ["h1", "h2", "p"]);
});

test("sin marcas o sin los dos títulos, falla", () => {
  assert.throws(() => parseLegalDocs("# Política de privacidad"), /faltan las marcas/);
  assert.throws(() => parseLegalDocs(`${LEGAL_START}\n# Política de privacidad\n${LEGAL_END}`), /dos títulos/);
});

test("negrita, cursiva, enlaces y marcadores", () => {
  assert.deepEqual(parseInline("**Ojo.** Ya"), [
    { type: "strong", children: [{ type: "text", text: "Ojo." }] },
    { type: "text", text: " Ya" },
  ]);
  assert.deepEqual(parseInline("a ayuda@estupidonerd.com."), [
    { type: "text", text: "a " },
    { type: "link", href: "mailto:ayuda@estupidonerd.com", text: "ayuda@estupidonerd.com" },
    { type: "text", text: "." },
  ]);
  assert.deepEqual(parseInline("Región: [COMPLETAR]."), [{ type: "text", text: "Región: [COMPLETAR]." }]);
  assert.deepEqual(parseInline("(aepd.es)")[1], { type: "link", href: "https://aepd.es", text: "aepd.es" });
});

test("la política solo se enlaza desde los términos", () => {
  assert.equal(parseInline("Política de privacidad").length, 1);
  assert.deepEqual(parseInline("Política de privacidad")[0], { type: "text", text: "Política de privacidad" });
  assert.deepEqual(parseInline("Política de privacidad", true)[0], { type: "link", href: "/privacidad", text: "Política de privacidad" });
});

// El archivo de verdad: que se pueda publicar, y que no tenga nada fuera de las marcas (el repositorio es público).
test("docs/paginas-legales.md solo tiene lo que se publica", () => {
  const file = readFileSync("docs/paginas-legales.md", "utf8");
  assert.ok(file.startsWith(LEGAL_START), "hay algo antes de la marca de inicio");
  assert.ok(file.trimEnd().endsWith(LEGAL_END), "hay algo después de la marca de fin");
  const { privacidad, terminos } = parseLegalDocs(file);
  const todo = JSON.stringify([privacidad, terminos]);
  assert.ok(privacidad.filter((b) => b.type === "h2").length >= 14);
  assert.ok(terminos.filter((b) => b.type === "h2").length >= 12);
  assert.ok(!todo.includes("**"), "quedó una negrita sin interpretar");
});
