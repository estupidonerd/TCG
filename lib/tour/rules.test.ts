import { test } from "node:test";
import assert from "node:assert/strict";
import { isNewAccount, shouldShowTour } from "./rules.ts";
import { TOUR_STEPS } from "./texts.ts";

test("cuenta nueva: creada después del cierre de la beta, en hora de Colombia", () => {
  assert.equal(isNewAccount("2026-12-01T04:59:59.999+00:00"), false); // el último instante de la beta
  assert.equal(isNewAccount("2026-12-01T05:00:00.000+00:00"), true);
  assert.equal(isNewAccount("2027-01-07T12:00:00+00:00"), true);
  assert.equal(isNewAccount("2026-10-22T12:00:00+00:00"), false);
  assert.equal(isNewAccount(null), false);
});

test("sale solo en «Abierto», a una cuenta nueva que no lo ha visto", () => {
  const nueva = { accessMode: "open" as const, createdAt: "2027-01-07T12:00:00Z", seen: false };
  assert.equal(shouldShowTour(nueva), true);
  assert.equal(shouldShowTour({ ...nueva, accessMode: "notice" }), false);
  assert.equal(shouldShowTour({ ...nueva, accessMode: "closed" }), false);
  assert.equal(shouldShowTour({ ...nueva, seen: true }), false);
  assert.equal(shouldShowTour({ ...nueva, seen: null }), false); // no se pudo saber
  assert.equal(shouldShowTour({ ...nueva, createdAt: "2026-11-01T12:00:00Z" }), false);
});

test("son cinco pantallas y ningún texto lleva rayas largas", () => {
  assert.equal(TOUR_STEPS.length, 5);
  assert.equal(TOUR_STEPS[3].title, "Forja y Tienda");
  assert.match(TOUR_STEPS[3].text, /^Lleva tus repetidas a la forja y/);
  assert.match(TOUR_STEPS[4].text, /desde Ayuda\.$/);
  for (const s of TOUR_STEPS) assert.ok(!`${s.title} ${s.text}`.includes("—"));
});
