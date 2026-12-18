import assert from "node:assert/strict";
import test from "node:test";
import { fetchAllPages } from "./paginate.ts";

const source = (n: number) => Array.from({ length: n }, (_, i) => i);
const pager = (all: number[]) => async (from: number, to: number) => ({
  data: all.slice(from, to + 1),
  error: null,
});

test("trae todas las páginas de 1.000 en 1.000", async () => {
  const out = await fetchAllPages(pager(source(2350)));
  assert.equal(out.length, 2350);
  assert.equal(out[2349], 2349);
});

test("si el total es múltiplo de la página, pide una más y termina", async () => {
  let calls = 0;
  const all = source(2000);
  const out = await fetchAllPages(async (from, to) => {
    calls += 1;
    return { data: all.slice(from, to + 1), error: null };
  });
  assert.equal(out.length, 2000);
  assert.equal(calls, 3);
});

test("sin filas devuelve una lista vacía, y un error se lanza", async () => {
  assert.deepEqual(await fetchAllPages(pager([])), []);
  await assert.rejects(
    fetchAllPages(async () => ({ data: null, error: { message: "boom" } })),
    /boom/,
  );
});
