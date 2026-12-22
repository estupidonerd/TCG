import test from "node:test";
import assert from "node:assert/strict";
import {
  adminSeasonError,
  parseAnnouncement,
  parseCreateSeason,
  parsePrize,
  parseSetEnd,
  previewNotes,
  warningBarText,
} from "./admin.ts";

function form(entries: Record<string, string>): FormData {
  const fd = new FormData();
  for (const [k, v] of Object.entries(entries)) fd.append(k, v);
  return fd;
}

test("crear una temporada abierta (sin fin)", () => {
  const r = parseCreateSeason(form({ name: " Temporada 1 ", starts_at: "", ends_at: "" }));
  assert.deepEqual(r, { ok: true, value: { name: "Temporada 1", startsAt: null, endsAt: null, nextName: null } });
});

test("con fecha de fin, la siguiente es obligatoria y las fechas se leen en hora de Colombia", () => {
  assert.equal(parseCreateSeason(form({ name: "T", ends_at: "2027-03-08T00:00" })).ok, false);
  const r = parseCreateSeason(form({ name: "T", starts_at: "2027-03-01T00:00", ends_at: "2027-03-08T00:00", next_name: "T2" }));
  assert.equal(r.ok && r.value.endsAt, "2027-03-08T05:00:00.000Z");
  assert.equal(r.ok && r.value.nextName, "T2");
  assert.equal(parseCreateSeason(form({ name: "T", starts_at: "2027-03-08T00:00", ends_at: "2027-03-01T00:00", next_name: "T2" })).ok, false);
  assert.equal(parseCreateSeason(form({ name: "", ends_at: "" })).ok, false);
  assert.equal(parseCreateSeason(form({ name: "x".repeat(81) })).ok, false);
  assert.equal(parseCreateSeason(form({ name: "T", ends_at: "ayer" })).ok, false);
});

test("poner la fecha de fin: la fecha y, sin siguiente, su nombre", () => {
  assert.equal(parseSetEnd(form({ ends_at: "2027-03-08T00:00" }), false).ok, false);
  const sin = parseSetEnd(form({ ends_at: "2027-03-08T00:00", next_name: "Dos" }), false);
  assert.equal(sin.ok && sin.value.nextName, "Dos");
  const con = parseSetEnd(form({ ends_at: "2027-03-08T00:00" }), true);
  assert.equal(con.ok && con.value.nextName, null);
  assert.equal(parseSetEnd(form({ next_name: "Dos" }), true).ok, false);
});

test("el premio: texto y ganadores de 1 en adelante", () => {
  assert.deepEqual(parsePrize(form({ prize_text: " Una carta ", winners_count: "3" })), { ok: true, value: { text: "Una carta", winnersCount: 3 } });
  assert.equal(parsePrize(form({ prize_text: "", winners_count: "3" })).ok, false);
  assert.equal(parsePrize(form({ prize_text: "x", winners_count: "0" })).ok, false);
  assert.equal(parsePrize(form({ prize_text: "x", winners_count: "2,5" })).ok, false);
  assert.equal(parsePrize(form({ prize_text: "x", winners_count: "" })).ok, false);
});

test("el anuncio es opcional y limitado", () => {
  assert.deepEqual(parseAnnouncement(form({ announcement_text: "  " })), { ok: true, value: null });
  assert.deepEqual(parseAnnouncement(form({ announcement_text: "Gracias" })), { ok: true, value: "Gracias" });
  assert.equal(parseAnnouncement(form({ announcement_text: "x".repeat(2001) })).ok, false);
});

test("los errores de la base se muestran en español claro", () => {
  assert.equal(adminSeasonError("Esta temporada ya se anunció."), "Esta temporada ya se anunció.");
  assert.equal(adminSeasonError("Ponle fecha de fin primero"), "Ponle fecha de fin primero");
  assert.match(adminSeasonError("La cantidad de ganadores solo puede subir (ahora es 5)."), /ahora es 5/);
  assert.match(adminSeasonError("No hay cartas elegibles para el premio por defecto del grupo «rara». Agrega cartas."), /grupo «rara»/);
  assert.equal(adminSeasonError("duplicate key value violates unique constraint"), "No se pudo completar. Intenta de nuevo.");
  assert.equal(adminSeasonError(null), "No se pudo completar. Intenta de nuevo.");
});

test("solo queda la barra de «falta anunciarla»", () => {
  assert.equal(warningBarText("Uno"), "La temporada Uno ya terminó y falta cerrarla y anunciarla.");
});

test("la vista previa dice qué se entrega en cada combinación", () => {
  const notas = (grant_cards: boolean, prize_winners: number, prize_visible = true) =>
    previewNotes({ grant_cards, prize_winners, prize_visible }).join(" ");
  assert.equal(notas(true, 0), "Se entregan cartas a los 10 primeros (se sortean al anunciar).");
  assert.equal(notas(false, 0), "No se entrega ninguna carta. Salen los 10 primeros como reconocimiento.");
  assert.equal(notas(true, 3), "Se entregan cartas a los 10 primeros (se sortean al anunciar). Premio personalizado: lo entregas tú a los 3 primeros.");
  assert.match(notas(false, 1), /quien quede primero/);
  assert.match(notas(true, 3, false), /Al anunciar, el premio se mostrará a los jugadores\. Si no quieres que se vea, quítalo antes\./);
  assert.doesNotMatch(notas(true, 3, true), /se mostrará/);
});

test("los errores de los interruptores se muestran tal cual", () => {
  for (const m of [
    "Los ganadores ya se anunciaron: el interruptor de cartas no se puede cambiar.",
    "El premio ya se mostró a los jugadores: no se puede ocultar.",
    "Primero configura el premio (texto y ganadores) para mostrarlo.",
  ]) assert.equal(adminSeasonError(m), m);
});

import { PHASE_LABELS, formatDate, seasonPhase } from "./admin.ts";

test("la fase de una temporada según su fecha y su cierre", () => {
  const now = Date.parse("2027-03-10T12:00:00Z");
  const s = (over: object) => ({ starts_at: "2027-03-01T05:00:00Z", ends_at: null as string | null, closed_at: null as string | null, announced_at: null as string | null, ...over });
  assert.equal(seasonPhase(s({ starts_at: "2027-04-01T05:00:00Z" }), now), "programada");
  assert.equal(seasonPhase(s({}), now), "en_curso_abierta");
  assert.equal(seasonPhase(s({ ends_at: "2027-03-20T05:00:00Z" }), now), "en_curso");
  assert.equal(seasonPhase(s({ ends_at: "2027-03-08T05:00:00Z" }), now), "terminada");
  assert.equal(seasonPhase(s({ ends_at: "2027-03-08T05:00:00Z", closed_at: "2027-03-09T05:00:00Z" }), now), "cerrada");
  assert.equal(seasonPhase(s({ ends_at: "2027-03-08T05:00:00Z", closed_at: "x", announced_at: "y" }), now), "anunciada");
  assert.equal(PHASE_LABELS.terminada, "Terminada: falta cerrarla");
});

test("las fechas se leen en hora de Colombia", () => {
  assert.equal(formatDate("2027-03-08T05:00:00Z"), "08/03/2027");
  assert.equal(formatDate("2027-03-08T04:59:00Z"), "07/03/2027");
  assert.equal(formatDate(null), "");
});
