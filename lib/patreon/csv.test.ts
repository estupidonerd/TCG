import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { parseAmount, parseCsv, readPatreonCsv, type TierMap } from "./csv.ts";

// La semilla de la migración.
const MAP: TierMap = [
  { tier_name: "iniciado", game_tier: "iniciado" },
  { tier_name: "old super", game_tier: "iniciado" },
  { tier_name: "old mega", game_tier: "iniciado" },
  { tier_name: "mega estúpido", game_tier: "iniciado" },
  { tier_name: "acólito", game_tier: "acolito" },
  { tier_name: "heraldo", game_tier: "heraldo" },
  { tier_name: "free", game_tier: "gratis" },
];
const CUTS = { acolito: 5, heraldo: 9 };
const HEADER = "Name,Email,Discord,Patron Status,Free Member,Free Trial,Pledge Amount,Tier,Last Charge Status,Currency";

const read = (text: string) => {
  const r = readPatreonCsv(text, MAP, CUTS);
  assert.ok(r.ok, r.ok ? "" : r.error);
  return r;
};
const tiers = (text: string) => Object.fromEntries(read(text).members.map((m) => [m.email.split("@")[0], m.tier ?? m.reason]));

test("BOM, comillas con comas y saltos de línea, y filas vacías", () => {
  assert.deepEqual(parseCsv('﻿a,b\r\n"1,5","dos ""x""\nlíneas"\r\n\r\n,\r\n'), [
    ["a", "b"],
    ["1,5", 'dos "x"\nlíneas'],
  ]);
});

test("montos: punto, coma decimal, miles y vacío", () => {
  assert.equal(parseAmount("5.00"), 5);
  assert.equal(parseAmount("$5.05"), 5.05);
  assert.equal(parseAmount("5,05"), 5.05);
  assert.equal(parseAmount("1,234.50"), 1234.5);
  assert.equal(parseAmount(""), null);
});

test("el archivo de prueba inicial se clasifica como manda cada regla", () => {
  const text = readFileSync("supabase/pruebas/patreon_csv/1-inicial.csv", "utf8");
  assert.equal(text.charCodeAt(0), 0xfeff);
  assert.deepEqual(tiers(text), {
    "paga.acolito": "acolito",
    gratis: "gratis",
    "prueba.gratis": "gratis",
    apple: "iniciado", // manda el nombre, aunque el monto (5,05) daría Acólito
    oldsuper: "iniciado",
    heraldo: "heraldo",
    euros: "moneda_distinta",
    raro: "heraldo", // nombre desconocido: manda el monto
    sinmonto: "tier_desconocido",
    exgratis: "gratis",
  });
  const r = read(text);
  assert.equal(r.noEmail, 1);
  assert.equal(r.discarded, 3); // rechazado, fraude y anterior
  assert.equal(r.formerFree, 1);
  assert.equal(r.rows, 14);
});

test("no sale nada de direcciones ni teléfonos", () => {
  const out = JSON.stringify(read(readFileSync("supabase/pruebas/patreon_csv/1-inicial.csv", "utf8")));
  assert.ok(!out.includes("Calle Inventada"));
  assert.ok(!out.includes("+00 000"));
});

test("el segundo archivo sube a uno, agrega otro y ya no trae al Heraldo", () => {
  const t = tiers(readFileSync("supabase/pruebas/patreon_csv/2-cambios.csv", "utf8"));
  assert.equal(t["paga.acolito"], "heraldo");
  assert.equal(t.pendiente, "iniciado");
  assert.equal(t.heraldo, undefined);
});

test("correo repetido: gana el nivel más alto", () => {
  const text = `${HEADER}\nA,x@example.invalid,,Former patron,Yes,No,0,Free,,USD\nA,X@example.invalid,,Active patron,No,No,10,Heraldo,Paid,USD`;
  assert.deepEqual(tiers(text), { x: "heraldo" });
});

test("columna faltante, archivo vacío y demasiadas filas se rechazan", () => {
  const missing = readPatreonCsv("Name,Email\na,b", MAP, CUTS);
  assert.ok(!missing.ok && missing.error.includes("Discord") && missing.error.includes("Currency"));
  assert.ok(!readPatreonCsv("", MAP, CUTS).ok);
  assert.ok(!readPatreonCsv(HEADER, MAP, CUTS).ok);
  const big = `${HEADER}\n${"a,a@example.invalid,,Active patron,No,No,5,Acólito,Paid,USD\n".repeat(5001)}`;
  const r = readPatreonCsv(big, MAP, CUTS);
  assert.ok(!r.ok && r.error.includes("5000"));
});

test("anteriores que hoy son gratis: solo si de verdad quedan como gratis", () => {
  const rows = [
    "A,a@example.invalid,,Former patron,Yes,No,0,Free,,USD",
    "B,b@example.invalid,,Former patron,No,No,0,,,USD",
    "C,c@example.invalid,,Former patron,No,No,5,Acólito,,USD", // anterior que no es gratis: no se guarda
    "D,d@example.invalid,,Former patron,Yes,No,0,Free,,USD",
    "D,d@example.invalid,,Active patron,No,No,10,Heraldo,Paid,USD", // hoy paga: no cuenta
    "E,,,Former patron,Yes,No,0,Free,,USD", // sin correo: no se puede emparejar
  ];
  const r = read(`${HEADER}\n${rows.join("\n")}`);
  assert.equal(r.formerFree, 2);
});
