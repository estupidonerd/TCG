import test from "node:test";
import assert from "node:assert/strict";
import { decideAccess, isLegalPath } from "./decide.ts";
import type { AccessState } from "./constants.ts";

const cerrado = { access_mode: "closed", session_epoch: 3 } as AccessState;
const jugador = { state: cerrado, hasUser: true, isAdmin: false, epochCookie: "3" };

test("las páginas legales se abren cerrado, sin sesión y con la sesión forzada a cerrar", () => {
  for (const pathname of ["/privacidad", "/terminos"]) {
    assert.equal(decideAccess({ ...jugador, pathname }), "allow");
    assert.equal(decideAccess({ ...jugador, pathname, hasUser: false }), "allow");
    assert.equal(decideAccess({ ...jugador, pathname, epochCookie: "0" }), "allow");
  }
});

test("lo demás sigue igual", () => {
  assert.equal(decideAccess({ ...jugador, pathname: "/coleccion" }), "blocked");
  assert.equal(decideAccess({ ...jugador, pathname: "/coleccion", epochCookie: "0" }), "logout");
  assert.equal(isLegalPath("/terminos-viejos"), false);
});
