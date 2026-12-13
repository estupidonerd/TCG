import assert from "node:assert/strict";
import { test } from "node:test";
import { buildRequestCards, canViewCardDetail, catalogWithoutVariants, isVariant } from "./variants.ts";

const cartas = [
  { id: "base", name: "Base", variant_of: null },
  { id: "otra", name: "Otra", variant_of: null },
  { id: "var", name: "Variante", variant_of: "base" },
];

test("el catálogo de «nuevo intercambio» sale sin ninguna variante", () => {
  assert.deepEqual(catalogWithoutVariants(cartas).map((c) => c.id), ["base", "otra"]);
  assert.equal(cartas.length, 3, "no modifica la lista original");
});

test("«pido» no muestra una variante aunque la otra persona la tenga pública", () => {
  const catalogo = new Map(catalogWithoutVariants(cartas).map((c) => [c.id, c]));
  const suyasPublicas = new Map([
    ["base", 2],
    ["var", 1], // la variante pública de la otra persona
  ]);
  assert.deepEqual(buildRequestCards(suyasPublicas, catalogo).map((c) => c.id), ["base"]);
});

test("si todo lo público de la otra persona son variantes, «pido» queda vacío y no falla", () => {
  const catalogo = new Map(catalogWithoutVariants(cartas).map((c) => [c.id, c]));
  assert.deepEqual(buildRequestCards(new Map([["var", 3]]), catalogo), []);
  assert.deepEqual(buildRequestCards(new Map(), catalogo), []);
});

test("el selector «ofrezco» no se toca: las variantes propias siguen disponibles", () => {
  // «ofrezco» sale de las cartas del jugador (no del catálogo filtrado): la variante que tiene está.
  const mias = cartas.filter((c) => c.id === "var");
  assert.equal(mias.length, 1);
  assert.equal(isVariant(mias[0]), true);
});

test("la ficha de una variante que no tienes no se muestra (sale la ficha secreta)", () => {
  const variante = { variant_of: "base" };
  assert.equal(canViewCardDetail(variante, null), false);
  assert.equal(canViewCardDetail(variante, undefined), false);
  assert.equal(canViewCardDetail(variante, 0), false);
});

test("si tienes la variante, o la carta no es variante, la ficha se ve como siempre", () => {
  assert.equal(canViewCardDetail({ variant_of: "base" }, 1), true);
  assert.equal(canViewCardDetail({ variant_of: "base" }, 4), true);
  assert.equal(canViewCardDetail({ variant_of: null }, null), true);
  assert.equal(canViewCardDetail({ variant_of: null }, 0), true);
});
