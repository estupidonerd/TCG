import test from "node:test";
import assert from "node:assert/strict";
import { adminShopError, colombiaLocalToIso, isoToColombiaLocal, parseShopItemForm, parseWeights } from "./admin.ts";

const UUID = "11111111-2222-3333-4444-555555555555";
function form(entries: Record<string, string | string[]>): FormData {
  const fd = new FormData();
  for (const [k, v] of Object.entries(entries)) for (const x of Array.isArray(v) ? v : [v]) fd.append(k, x);
  return fd;
}

test("fechas: hora de Colombia (UTC-5) de ida y vuelta", () => {
  assert.equal(colombiaLocalToIso("2027-01-07T00:00"), "2027-01-07T05:00:00.000Z");
  assert.equal(isoToColombiaLocal("2027-01-07T05:00:00.000Z"), "2027-01-07T00:00");
  assert.equal(colombiaLocalToIso("ayer"), null);
  assert.equal(isoToColombiaLocal(null), "");
});

test("pesos de la carta misteriosa", () => {
  assert.deepEqual(parseWeights({ comun: "94", rara: "5", epica: "1" }), { ok: true, value: { comun: 94, rara: 5, epica: 1, legendaria: 0 } });
  assert.deepEqual(parseWeights({ comun: "", rara: "5,5", epica: "" }), { ok: true, value: { comun: 0, rara: 5.5, epica: 0, legendaria: 0 } });
  assert.deepEqual(parseWeights({ comun: "90", rara: "", epica: "", legendaria: "0,5" }), { ok: true, value: { comun: 90, rara: 0, epica: 0, legendaria: 0.5 } });
  assert.equal(parseWeights({ comun: "0", rara: "0", epica: "0", legendaria: "0" }).ok, false);
  assert.equal(parseWeights({ comun: "0", rara: "0", epica: "0" }).ok, false);
  assert.equal(parseWeights({ comun: "-1", rara: "1", epica: "0" }).ok, false);
});

test("un escudo válido", () => {
  const r = parseShopItemForm(form({ kind: "shield", title: " Escudo ", price: "30", quantity: "2", active: "on", per_user_limit: "1", per_user_period: "week" }));
  assert.equal(r.ok, true);
  if (r.ok) {
    assert.equal(r.value.title, "Escudo");
    assert.equal(r.value.quantity, 2);
    assert.equal(r.value.active, true);
    assert.equal(r.value.perUserLimit, 1);
    assert.equal(r.value.perUserPeriod, "week");
    assert.equal(r.value.refId, null);
    assert.equal(r.value.config, null);
  }
});

test("un sobre necesita su tipo de sobre; un artículo sin período no guarda límite", () => {
  assert.equal(parseShopItemForm(form({ kind: "pack", title: "S", price: "5" })).ok, false);
  const ok = parseShopItemForm(form({ kind: "pack", title: "S", price: "5", ref_id: UUID }));
  assert.equal(ok.ok, true);
  assert.equal(parseShopItemForm(form({ kind: "shield", title: "S", price: "5", per_user_limit: "1" })).ok, false);
  const sinLimite = parseShopItemForm(form({ kind: "shield", title: "S", price: "5", per_user_period: "day" }));
  assert.equal(sinLimite.ok && sinLimite.value.perUserPeriod, null);
});

test("la temporada no es una opción del formulario", () => {
  const r = parseShopItemForm(form({ kind: "shield", title: "S", price: "5", per_user_limit: "1", per_user_period: "season" }));
  assert.equal(r.ok, false);
});

test("la carta misteriosa trae sus pesos y expansiones", () => {
  const r = parseShopItemForm(form({ kind: "random_card", title: "M", price: "9", w_comun: "90", w_rara: "9", w_epica: "1", w_legendaria: "0,1", set_ids: [UUID] }));
  assert.equal(r.ok, true);
  if (r.ok) assert.deepEqual(r.value.config, { weights: { comun: 90, rara: 9, epica: 1, legendaria: 0.1 }, set_ids: [UUID] });
  assert.equal(parseShopItemForm(form({ kind: "random_card", title: "M", price: "9", w_comun: "0" })).ok, false);
  assert.equal(parseShopItemForm(form({ kind: "random_card", title: "M", price: "9", w_comun: "1", set_ids: ["x"] })).ok, false);
});

test("validaciones: precio, título, fechas y tipo", () => {
  assert.equal(parseShopItemForm(form({ kind: "shield", title: "S", price: "0" })).ok, false);
  assert.equal(parseShopItemForm(form({ kind: "shield", title: "S", price: "1,5" })).ok, false);
  assert.equal(parseShopItemForm(form({ kind: "shield", title: "  ", price: "5" })).ok, false);
  assert.equal(parseShopItemForm(form({ kind: "legendary", title: "S", price: "5" })).ok, false);
  assert.equal(parseShopItemForm(form({ kind: "shield", title: "S", price: "5", starts_at: "2027-01-02T00:00", ends_at: "2027-01-01T00:00" })).ok, false);
  const fechas = parseShopItemForm(form({ kind: "shield", title: "S", price: "5", starts_at: "2027-01-01T00:00", ends_at: "2027-01-02T00:00" }));
  assert.equal(fechas.ok && fechas.value.startsAt, "2027-01-01T05:00:00.000Z");
});

test("errores de la base para el admin", () => {
  assert.equal(adminShopError("Disponible cuando existan las temporadas"), "Disponible cuando existan las temporadas");
  assert.match(adminShopError("La cantidad por compra va de 1 a 2 (el máximo que cabe en el inventario)."), /va de 1 a 2/);
  assert.match(adminShopError("El stock no puede ser menor que lo ya vendido (3)."), /\(3\)/);
  assert.equal(adminShopError("boom"), "No se pudo guardar. Intenta de nuevo.");
});
