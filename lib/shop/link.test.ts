import test from "node:test";
import assert from "node:assert/strict";
import { adminShopLinkError, charCount, readShopLink, validateShopLink } from "./link.ts";

test("cuenta caracteres, no bytes", () => {
  assert.equal(charCount("Apóyanos"), 8);
  assert.equal(charCount("✨🎉"), 2);
  assert.equal(charCount(""), 0);
});

test("un botón válido se recorta y se acepta", () => {
  const r = validateShopLink("  Apóyanos  ", "  https://ejemplo.test/apoyo?x=1#y ");
  assert.deepEqual(r, { ok: true, value: { label: "Apóyanos", url: "https://ejemplo.test/apoyo?x=1#y" } });
});

test("los límites del texto: 1 a 24 caracteres (con tildes y emojis)", () => {
  assert.equal(validateShopLink("A", "https://a.b").ok, true);
  assert.equal(validateShopLink("Texto de veinticuatro ca", "https://a.b").ok, true);
  assert.equal(validateShopLink("Texto de veinticinco carac", "https://a.b").ok, false);
  assert.equal(validateShopLink("Apóyanos en Patreon ✨🎉", "https://a.b").ok, true);
  assert.equal(validateShopLink("   ", "https://a.b").ok, false);
});

test("la dirección: https://, sin espacios, con dominio y hasta 500 caracteres", () => {
  assert.equal(validateShopLink("Apoyo", "http://a.b").ok, false);
  assert.equal(validateShopLink("Apoyo", "HTTPS://a.b").ok, false);
  assert.equal(validateShopLink("Apoyo", "https://").ok, false);
  assert.equal(validateShopLink("Apoyo", "https://a b").ok, false);
  assert.equal(validateShopLink("Apoyo", "ftp://a.b").ok, false);
  assert.equal(validateShopLink("Apoyo", "javascript:alert(1)").ok, false);
  assert.equal(validateShopLink("Apoyo", "https://" + "a".repeat(492)).ok, true);
  assert.equal(validateShopLink("Apoyo", "https://" + "a".repeat(493)).ok, false);
  assert.equal(validateShopLink("Apoyo", "https://:8080").ok, false);
});

test("los dos campos van juntos y los mensajes tutean", () => {
  const solo = validateShopLink("Apoyo", "");
  assert.equal(solo.ok, false);
  assert.equal(validateShopLink("", "https://a.b").ok, false);
  const nada = validateShopLink("", "");
  assert.equal(nada.ok, false);
  const todos = [solo, nada, validateShopLink("x".repeat(25), "https://a.b"), validateShopLink("Apoyo", "http://a.b")]
    .map((r) => (r.ok ? "" : r.error))
    .join(" ");
  assert.match(todos, /Escribe/);
  assert.doesNotMatch(todos, /\b(escribí|tenés|usá|poné|hacé)\b/i);
});

test("lo que se lee de la base: solo se muestra un botón completo y válido", () => {
  assert.equal(readShopLink(null), null);
  assert.equal(readShopLink({ shop_link_label: null, shop_link_url: null }), null);
  assert.equal(readShopLink({ shop_link_label: "Apoyo", shop_link_url: null }), null);
  assert.equal(readShopLink({ shop_link_label: null, shop_link_url: "https://a.b" }), null);
  assert.equal(readShopLink({ shop_link_label: "Apoyo", shop_link_url: "http://a.b" }), null);
  assert.deepEqual(readShopLink({ shop_link_label: "Apoyo", shop_link_url: "https://a.b" }), { label: "Apoyo", url: "https://a.b" });
});

test("el error de la restricción de la base se explica", () => {
  assert.match(adminShopLinkError('violates check constraint "game_settings_shop_link_valid"'), /1 a 24/);
  assert.equal(adminShopLinkError("boom"), "No se pudo guardar. Intenta de nuevo.");
});
