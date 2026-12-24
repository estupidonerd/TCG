import test from "node:test";
import assert from "node:assert/strict";
import {
  CUSTOM_RULE,
  EMPTY_RULE,
  EMPTY_SCHEDULE,
  NO_FILTERS,
  deleteRuleText,
  describeCadence,
  emailsError,
  filterSchedules,
  firstData,
  pageOfRemoved,
  parseEmails,
  ruleData,
  ruleWarning,
  scheduleData,
  stoppedReason,
  unclaimedText,
  type ScheduleRow,
} from "./auto-admin.ts";

test("cinco correos: 3 con cuenta, 1 sin cuenta y 1 repetido quedan 4 y se cuenta el repetido", () => {
  const r = parseEmails("Uno@x.com, dos@x.com;\n tres@x.com\tnadie@x.com  uno@X.com");
  assert.deepEqual(r.emails, ["uno@x.com", "dos@x.com", "tres@x.com", "nadie@x.com"]);
  assert.equal(r.duplicates, 1);
  assert.equal(r.ignored, 0);
});

test("lo que se copia de una hoja: se quitan envolturas y lo que no es correo", () => {
  const r = parseEmails("Nombre <ana@x.com>\n\"beto@x.com\".");
  assert.deepEqual(r.emails, ["ana@x.com", "beto@x.com"]);
  assert.equal(r.ignored, 1);
});

test("límite de 500 correos", () => {
  assert.equal(emailsError(0), "Pega al menos un correo.");
  assert.equal(emailsError(500), null);
  assert.match(emailsError(501) ?? "", /Máximo 500/);
});

const conTipo = { ...EMPTY_SCHEDULE, packTypeId: "t" };

test("programación: valores por defecto y vacíos", () => {
  assert.deepEqual(scheduleData(conTipo), {
    ok: true,
    data: { pack_type_id: "t", cadence: "monthly", day_of_month: 1, every_days: null, quantity: 1, max_stored: null },
  });
  const vacia = scheduleData({ ...conTipo, quantity: "" });
  assert.equal(vacia.ok && vacia.data.quantity, 1);
  assert.equal(scheduleData(EMPTY_SCHEDULE).ok, false);
});

test("programación: rangos", () => {
  for (const mala of [
    { day: "29" },
    { day: "-1" },
    { day: "" },
    { cadence: "every_days" as const, every: "0" },
    { quantity: "1001" },
    { quantity: "1.5" },
    { unlimited: false, max: "" },
    { unlimited: false, max: "0" },
  ]) {
    assert.equal(scheduleData({ ...conTipo, ...mala }).ok, false, JSON.stringify(mala));
  }
  const cada = scheduleData({ ...conTipo, cadence: "every_days", every: "10", unlimited: false, max: "3" });
  assert.deepEqual(cada.ok && [cada.data.day_of_month, cada.data.every_days, cada.data.max_stored], [null, 10, 3]);
});

test("primer sobre", () => {
  assert.deepEqual(firstData({ first: "now", firstDays: "" }), { ok: true, data: { first: "now", first_days: null } });
  assert.deepEqual(firstData({ first: "days", firstDays: "3" }), { ok: true, data: { first: "days", first_days: 3 } });
  assert.equal(firstData({ first: "days", firstDays: "" }).ok, false);
});

test("regla: las casillas que no aplican a la audiencia se apagan", () => {
  const base = { ...EMPTY_RULE, packTypeId: "t", name: " Sobre mensual ", firstImmediately: true, applyToExisting: true };
  const lista = ruleData({ ...base, audience: "list" });
  assert.deepEqual(lista.ok && [lista.data.first_immediately, lista.data.apply_to_existing, lista.data.name], [false, false, "Sobre mensual"]);
  const patrons = ruleData({ ...base, audience: "patrons", patronTier: "iniciado" });
  assert.deepEqual(patrons.ok && [patrons.data.first_immediately, patrons.data.apply_to_existing], [true, false]);
  assert.equal(ruleData({ ...base, name: "  " }).ok, false);
});

test("aviso antes de guardar: cuenta los jugadores y los que reciben de inmediato", () => {
  assert.equal(ruleWarning({ newPlayers: 0, immediate: 0, notFound: [] }), null);
  assert.equal(
    ruleWarning({ newPlayers: 3, immediate: 3, notFound: [] }),
    "Esto le dará sobres a 3 jugadores. 3 de ellos reciben sobres en este momento.",
  );
  assert.equal(ruleWarning({ newPlayers: 1, immediate: 0, notFound: ["a@x.com"] }), "Esto le dará sobres a 1 jugador. Sin cuenta (no reciben nada): a@x.com.");
});

test("cadencia en palabras", () => {
  assert.equal(describeCadence("monthly", 15, null), "Día 15 de cada mes");
  assert.equal(describeCadence("every_days", null, 7), "Cada 7 días");
  assert.equal(describeCadence("every_days", null, 1), "Cada día");
});

const fila = (x: Partial<ScheduleRow>) =>
  ({ name: "Ana", player_code: "ABCD1234", email: "ana@x.com", rule_id: "r1", rule_active: true, pack_type_id: "p1", is_active: true, paused_by_patron: false, ...x }) as ScheduleRow;

test("motivo de que no llegue nada", () => {
  assert.equal(stoppedReason(fila({})), null);
  assert.equal(stoppedReason(fila({ is_active: false })), "Pausada");
  assert.equal(stoppedReason(fila({ is_active: false, paused_by_patron: true })), "Pausada: ya no tiene ese nivel de Patreon");
  assert.equal(stoppedReason(fila({ rule_active: false })), "Regla apagada");
});

test("buscador y filtros de jugadores", () => {
  const filas = [fila({ id: "1" }), fila({ id: "2", name: "Beto", email: "beto@x.com", player_code: "ZZZZ9999", rule_id: null, rule_active: null, is_active: false, pack_type_id: "p2" })];
  const ids = (f: object) => filterSchedules(filas, { ...NO_FILTERS, ...f }).map((r) => r.id);
  assert.deepEqual(ids({}), ["1", "2"]);
  assert.deepEqual(ids({ search: "zzzz" }), ["2"]);
  assert.deepEqual(ids({ search: "ANA@" }), ["1"]);
  assert.deepEqual(ids({ ruleId: CUSTOM_RULE }), ["2"]);
  assert.deepEqual(ids({ ruleId: "r1" }), ["1"]);
  assert.deepEqual(ids({ packTypeId: "p2" }), ["2"]);
  assert.deepEqual(ids({ status: "active" }), ["1"]);
  assert.deepEqual(ids({ status: "paused" }), ["2"]);
});

test("sobres que se pierden al quitar", () => {
  assert.equal(unclaimedText(0), "No hay sobres sin reclamar.");
  assert.equal(unclaimedText(1), "Se pierde 1 sobre sin reclamar.");
  assert.equal(unclaimedText(3), "Se pierden 3 sobres sin reclamar.");
});

test("quitadas: búsqueda por nombre o código y paginación", () => {
  const todas = Array.from({ length: 23 }, (_, i) => ({ name: i === 4 ? null : `Jugador ${i}`, code: `COD${i}X` }));
  const p1 = pageOfRemoved(todas, "", 1);
  assert.deepEqual([p1.items.length, p1.total, p1.page, p1.pages], [10, 23, 1, 3]);
  assert.equal(pageOfRemoved(todas, "", 3).items.length, 3);
  // Si al devolver desaparece la última página, se muestra la anterior.
  assert.equal(pageOfRemoved(todas.slice(0, 20), "", 3).page, 2);
  assert.deepEqual(pageOfRemoved(todas, "cod4x", 1).items, [{ name: null, code: "COD4X" }]);
  assert.equal(pageOfRemoved(todas, "JUGADOR 1", 1).total, 11);
  assert.deepEqual(pageOfRemoved([], "x", 5), { items: [], total: 0, page: 1, pages: 1 });
});

test("día 0 es el último del mes; 0 sobres solo con un nivel de Patreon", () => {
  const conTipo = { ...EMPTY_SCHEDULE, packTypeId: "t" };
  const ultimo = scheduleData({ ...conTipo, day: "0" });
  assert.equal(ultimo.ok && ultimo.data.day_of_month, 0);
  assert.equal(describeCadence("monthly", 0, null), "Último día de cada mes");
  assert.equal(scheduleData({ ...conTipo, quantity: "0" }).ok, false);

  const regla = { ...EMPTY_RULE, ...conTipo, name: "Gratis", quantity: "0" };
  assert.equal(ruleData(regla).ok, false);
  assert.equal(ruleData({ ...regla, audience: "patrons" }).ok, false); // sin nivel
  const conNivel = ruleData({ ...regla, audience: "patrons", patronTier: "gratis" });
  assert.deepEqual(conNivel.ok && [conNivel.data.patron_tier, conNivel.data.quantity], ["gratis", 0]);
});

test("eliminar regla: el texto dice cuántos sobres se pierden y de quiénes", () => {
  assert.equal(
    deleteRuleText({ players: 2, holders: 1, unclaimed: 7 }),
    "Se elimina la regla y 7 sobres sin abrir de 1 jugador. La tienen 2 jugadores. Lo ya abierto no se toca. Si no quieres perderlos, pausa la regla.",
  );
  assert.match(deleteRuleText({ players: 1, holders: 1, unclaimed: 1 }), /1 sobre sin abrir de 1 jugador\. La tiene 1 jugador\./);
  assert.equal(
    deleteRuleText({ players: 0, holders: 0, unclaimed: 0 }),
    "Se elimina la regla. No hay sobres sin abrir. No la tiene ningún jugador. Lo ya abierto no se toca.",
  );
});
