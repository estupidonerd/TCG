import test from "node:test";
import assert from "node:assert/strict";
import { availableFilters, buyButton, confirmText, filterItems, leftText, limitText, quantityText, shopErrorText } from "./format.ts";
import type { ShopItem } from "./types.ts";

const item = (over: Partial<ShopItem>): ShopItem => ({
  id: "x", kind: "shield", title: "Escudo", description: null, image_url: null, skin: null, price: 10, quantity: 1,
  per_user_limit: null, per_user_period: null, status: "ok", stock_left: null, user_left: null, ...over,
});

test("el botón según el estado", () => {
  assert.deepEqual(buyButton(item({})), { label: "Comprar", disabled: false });
  assert.deepEqual(buyButton(item({ status: "agotado" })), { label: "Agotado", disabled: true });
  assert.deepEqual(buyButton(item({ status: "limite_alcanzado" })), { label: "Límite alcanzado", disabled: true });
  assert.deepEqual(buyButton(item({ status: "inventario_lleno" })), { label: "Inventario lleno", disabled: true });
  assert.deepEqual(buyButton(item({ status: "saldo_insuficiente" })), { label: "Saldo insuficiente", disabled: true });
  assert.deepEqual(buyButton(item({ status: "ya_lo_tienes" })), { label: "Ya lo tienes", disabled: true });
});

test("las skins y los dorsos son artículos normales: entran en el filtro «Extras» y no tienen cantidad", () => {
  assert.deepEqual(availableFilters([item({ kind: "skin" })]), ["extras"]);
  assert.deepEqual(availableFilters([item({ kind: "back" }), item({ kind: "pack" })]), ["pack", "extras"]);
  const items = [item({ id: "a", kind: "pack" }), item({ id: "b", kind: "skin" }), item({ id: "c", kind: "back" }), item({ id: "d", kind: "shield" })];
  assert.deepEqual(filterItems(items, "extras").map((i) => i.id), ["b", "c", "d"]);
  assert.deepEqual(filterItems(items, "pack").map((i) => i.id), ["a"]);
  assert.equal(quantityText(item({ kind: "skin", quantity: 1 })), null);
});

test("los errores de comprar un cosmético", () => {
  assert.equal(shopErrorText("ya_lo_tienes"), "Ya lo tienes: no se te cobró nada.");
  assert.equal(shopErrorText("Los cosméticos están apagados por ahora."), "Los cosméticos están apagados por ahora.");
});

test("el texto del límite y de lo que queda", () => {
  assert.equal(limitText({ per_user_limit: null, per_user_period: null }), null);
  assert.equal(limitText({ per_user_limit: 1, per_user_period: "day" }), "Límite: 1 por día");
  assert.equal(limitText({ per_user_limit: 2, per_user_period: "cycle" }), "Límite: 2 por ciclo");
  assert.equal(leftText(item({ stock_left: 1 })), "Queda 1 en la tienda");
  assert.equal(leftText(item({ stock_left: 5, user_left: 2 })), "Quedan 5 en la tienda · Te quedan 2 por comprar");
  assert.equal(leftText(item({ stock_left: 0, status: "agotado" })), null);
  assert.equal(leftText(item({ user_left: 0, status: "limite_alcanzado" })), null);
  assert.equal(leftText(item({})), null);
});

test("la cantidad por compra solo se muestra en escudos y objetos de forja", () => {
  assert.equal(quantityText({ kind: "shield", quantity: 2 }), "x2");
  assert.equal(quantityText({ kind: "forge_item", quantity: 1 }), null);
  assert.equal(quantityText({ kind: "forge_item", quantity: 3 }), "x3");
  assert.equal(quantityText({ kind: "pack", quantity: 1 }), null);
});

test("los filtros salen en orden y solo con los tipos que hay", () => {
  const items = [
    item({ id: "a", kind: "forge_item" }),
    item({ id: "b", kind: "pack" }),
    item({ id: "c", kind: "shield" }),
    item({ id: "d", kind: "random_card" }),
  ];
  assert.deepEqual(availableFilters(items), ["pack", "random_card", "extras"]);
  assert.deepEqual(availableFilters([]), []);
  assert.deepEqual(availableFilters([item({ kind: "shield" })]), ["extras"]);
  assert.deepEqual(filterItems(items, "all").map((i) => i.id), ["a", "b", "c", "d"]);
  assert.deepEqual(filterItems(items, "pack").map((i) => i.id), ["b"]);
  assert.deepEqual(filterItems(items, "random_card").map((i) => i.id), ["d"]);
  assert.deepEqual(filterItems(items, "extras").map((i) => i.id), ["a", "c"]);
});

test("los errores de la base se traducen y nunca se filtra un error técnico", () => {
  assert.match(shopErrorText("agotado"), /Se agotó/);
  assert.match(shopErrorText("limite_alcanzado"), /límite/);
  assert.match(shopErrorText("inventario_lleno"), /no se te cobró/);
  assert.match(shopErrorText("saldo_insuficiente"), /monedas/);
  assert.match(shopErrorText("ya_la_compraste"), /Ya la has comprado en este ciclo/);
  assert.equal(shopErrorText("Esa carta no está disponible."), "Esa carta no está disponible.");
  assert.equal(shopErrorText("Ese artículo no está disponible."), "Ese artículo no está disponible.");
  assert.equal(shopErrorText("Disponible cuando existan las temporadas"), "Disponible cuando existan las temporadas");
  assert.equal(shopErrorText('duplicate key value violates unique constraint "x"'), "No se pudo completar la compra. Intenta de nuevo.");
  assert.equal(shopErrorText(null), "No se pudo completar la compra. Intenta de nuevo.");
});

test("el texto de confirmación es corto y trae el título y el precio", () => {
  assert.equal(confirmText({ title: "Sobre" }, "50"), "Vas a comprar Sobre por 50 monedas.");
});

test("ningún texto de la tienda usa voseo", () => {
  const all = [shopErrorText("agotado"), shopErrorText("limite_alcanzado"), shopErrorText("inventario_lleno"), shopErrorText("saldo_insuficiente")].join(" ");
  assert.doesNotMatch(all, /\b(tenés|querés|podés|hacé|andá|vos)\b/i);
});
