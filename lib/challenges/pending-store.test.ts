import test from "node:test";
import assert from "node:assert/strict";
import { createPendingStore, isDailyPending } from "./pending-store.ts";

// Una consulta de mentira que cuenta cuántas veces la llaman y responde cuando se le dice.
function consulta() {
  let llamadas = 0;
  const pendientes: ((v: boolean) => void)[] = [];
  const check = () => {
    llamadas += 1;
    return new Promise<boolean>((resolve) => pendientes.push(resolve));
  };
  return { check, responder: (v: boolean) => pendientes.shift()?.(v), total: () => llamadas };
}

test("el reto de hoy está pendiente sin empezar o a medias", () => {
  assert.equal(isDailyPending("not_started"), true);
  assert.equal(isDailyPending("in_progress"), true);
  assert.equal(isDailyPending("completed"), false);
  assert.equal(isDailyPending("no_round"), false);
  assert.equal(isDailyPending(undefined), false);
});

test("el menú y la subpestaña comparten una sola consulta", async () => {
  const store = createPendingStore();
  const q = consulta();
  let avisos = 0;
  store.subscribe("daily", () => (avisos += 1));
  const menu = store.refresh("daily", "u1", q.check, 1000, 0);
  const pestana = store.refresh("daily", "u1", q.check, 1000, 0);
  q.responder(true);
  await Promise.all([menu, pestana]);
  assert.equal(q.total(), 1);
  assert.equal(store.get("daily"), true);
  assert.equal(avisos, 1);
});

test("un dato reciente se reutiliza y uno viejo se vuelve a pedir", async () => {
  const store = createPendingStore();
  const q = consulta();
  const primera = store.refresh("weekly", "u1", q.check, 1000, 0);
  q.responder(true);
  await primera;
  await store.refresh("weekly", "u1", q.check, 1000, 999);
  assert.equal(q.total(), 1);
  const otra = store.refresh("weekly", "u1", q.check, 1000, 1000);
  q.responder(false);
  await otra;
  assert.equal(q.total(), 2);
  assert.equal(store.get("weekly"), false);
});

test("el diario y la semana no se mezclan", async () => {
  const store = createPendingStore();
  const q = consulta();
  const a = store.refresh("daily", "u1", q.check, 1000, 0);
  q.responder(true);
  await a;
  assert.equal(store.get("daily"), true);
  assert.equal(store.get("weekly"), false);
});

test("un aviso de la pantalla gana a una consulta que todavía viajaba", async () => {
  const store = createPendingStore();
  const q = consulta();
  const vieja = store.refresh("daily", "u1", q.check, 1000, 0);
  store.set("daily", false, 5);
  q.responder(true);
  await vieja;
  assert.equal(store.get("daily"), false);
});

test("con otro jugador en la misma pestaña se olvida lo anterior y se pregunta de nuevo", async () => {
  const store = createPendingStore();
  const q = consulta();
  const a = store.refresh("daily", "u1", q.check, 100000, 0);
  q.responder(true);
  await a;
  const b = store.refresh("daily", "u2", q.check, 100000, 1);
  assert.equal(store.get("daily"), false);
  q.responder(false);
  await b;
  assert.equal(q.total(), 2);
});

test("si la consulta falla no se guarda nada y se intenta otra vez", async () => {
  const store = createPendingStore();
  let llamadas = 0;
  const falla = () => {
    llamadas += 1;
    return Promise.reject(new Error("sin red"));
  };
  await store.refresh("daily", "u1", falla, 100000, 0);
  await store.refresh("daily", "u1", falla, 100000, 1);
  assert.equal(llamadas, 2);
  assert.equal(store.get("daily"), false);
});
