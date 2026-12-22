import test from "node:test";
import assert from "node:assert/strict";
import {
  awaitingAnnouncement,
  bandBadgeText,
  bandReasonText,
  barFillPercent,
  finalBandText,
  nextBandText,
  paceGap,
  pastBandText,
  prizeWinnersText,
  seasonPending,
  winnerCardNote,
  winnerHeadline,
  CARDS_PRIZE_TEXT,
} from "./format.ts";
import type { SeasonProgress } from "./types.ts";

const base = (over: Partial<SeasonProgress> = {}): SeasonProgress => ({
  season: null, me: null, prize: null, previous: null, next: null, ...over,
});
const previous = (over: Partial<NonNullable<SeasonProgress["previous"]>> = {}) => ({
  id: "p", name: "Anterior", cover_url: null, ended_at: "2027-03-08T00:00:00Z", announced: false,
  my_final: { total: 0, band: null }, end_window: false, my_awards: null, ...over,
});

test("la barra: el ritmo perfecto exacto queda al 80 % y nunca se llena", () => {
  assert.equal(barFillPercent(1000, 1000), 80);
  assert.equal(barFillPercent(500, 1000), 40);
  assert.equal(barFillPercent(0, 1000), 0);
  // Por encima del ritmo: curva que se aplana, siempre creciente, sin salto en la marca y sin llegar al tope.
  assert.equal(barFillPercent(1250, 1000), 83.4);
  assert.equal(barFillPercent(2000, 1000), 88.5);
  assert.equal(barFillPercent(120, 50), 89.9);
  assert.equal(barFillPercent(300, 50), 94.2);
  assert.ok(barFillPercent(300, 50) > barFillPercent(120, 50));
  assert.equal(barFillPercent(1100, 1000), 81.5);
  assert.ok(barFillPercent(99999, 1000) <= 97 && barFillPercent(99999, 1000) > 96.5);
  assert.equal(barFillPercent(10, 0), 0);
  assert.equal(barFillPercent(-5, 100), 0);
});

test("por debajo o por encima del ritmo", () => {
  assert.deepEqual(paceGap(185, 300), { direction: "debajo", amount: 115 });
  assert.deepEqual(paceGap(350, 300), { direction: "encima", amount: 50 });
  assert.deepEqual(paceGap(300, 300), { direction: "igual", amount: 0 });
});

test("los tres textos de «sin franja», tal como los pidió Juan", () => {
  assert.equal(bandReasonText("pocos_jugadores"), "El ranking se activa cuando haya más jugadores.");
  assert.equal(bandReasonText("sin_monedas"), "Consigue tus primeras monedas de la temporada para entrar al ranking.");
  assert.equal(bandReasonText("sin_franja"), "Todavía no estás en el 50% superior. Cada moneda cuenta.");
  assert.equal(bandReasonText(null), "");
});

test("la insignia de la franja y la frase de cercanía", () => {
  assert.equal(bandBadgeText(10), "Estás en el 10% superior");
  assert.equal(nextBandText(5), "para subir al top 5%");
  assert.equal(finalBandText("10"), "Quedaste en el 10% superior");
  assert.equal(finalBandText(null), "Esta vez no quedaste en una franja");
  assert.equal(pastBandText("25"), "25% superior");
  assert.equal(pastBandText(null), "Sin franja");
});

test("lo que reciben los ganadores", () => {
  assert.equal(prizeWinnersText(3), "Lo reciben los 3 primeros");
  assert.equal(prizeWinnersText(1), "Lo recibe quien quede primero");
});

test("el titular distingue el premio personalizado de las cartas", () => {
  assert.equal(winnerHeadline(null), null);
  assert.equal(winnerHeadline({ listed: false, prize: false, card: false }), null);
  assert.equal(winnerHeadline({ listed: true, prize: true, card: true }), "¡Ganaste el premio!");
  assert.equal(winnerHeadline({ listed: true, prize: true, card: false }), "¡Ganaste el premio!");
  assert.equal(winnerHeadline({ listed: true, prize: false, card: true }), "¡Ganaste cartas!");
  assert.equal(winnerHeadline({ listed: true, prize: false, card: false }), "¡Quedaste entre los 10 primeros!");
  assert.equal(winnerCardNote({ listed: true, prize: true, card: true }), "También recibiste una carta: ya está en tu colección.");
  assert.equal(winnerCardNote({ listed: true, prize: false, card: true }), "Tu carta ya está en tu colección.");
  assert.equal(winnerCardNote({ listed: true, prize: true, card: false }), null);
  assert.equal(winnerCardNote(null), null);
});

test("el texto del premio de cartas dice los grupos y nunca cuáles cartas", () => {
  assert.equal(
    CARDS_PRIZE_TEXT,
    "Premio: cartas para los 10 primeros. Del 1.º, una legendaria; del 2.º al 5.º, una épica, variante o secreta; del 6.º al 10.º, una rara.",
  );
});

test("el punto rojo: premio sin ver en su versión actual o ventana de fin sin ver", () => {
  assert.equal(seasonPending(null), false);
  assert.equal(seasonPending(base()), false);
  assert.equal(seasonPending(base({ prize: { configured: false, chest_image_url: null } })), false);
  assert.equal(seasonPending(base({ prize: { configured: true, image_url: null, text: "x", winners_count: 3, seen: false } })), true);
  assert.equal(seasonPending(base({ prize: { configured: true, image_url: null, text: "x", winners_count: 3, seen: true } })), false);
  assert.equal(seasonPending(base({ previous: previous({ end_window: true }) })), true);
  assert.equal(seasonPending(base({ previous: previous({ end_window: false }) })), false);
  const anuncio = (seen: boolean) =>
    previous({
      announced: true,
      announcement: {
        text: null, announced_at: "2027-03-09T00:00:00Z", winners: [], is_winner: false, my_prize_card: null,
        prize: { configured: true, image_url: null, text: "x", winners_count: 3, seen },
      },
    });
  assert.equal(seasonPending(base({ previous: anuncio(false) })), true);
  assert.equal(seasonPending(base({ previous: anuncio(true) })), false);
});

test("la tarjeta de espera: la anterior terminó y no se ha anunciado", () => {
  assert.deepEqual(awaitingAnnouncement(base({ previous: previous({ announced: false }) })), { name: "Anterior" });
  assert.equal(awaitingAnnouncement(base({ previous: previous({ announced: true }) })), null);
  assert.equal(awaitingAnnouncement(base()), null);
});

test("ningún texto de la temporada usa voseo", () => {
  const todo = [bandReasonText("pocos_jugadores"), bandReasonText("sin_monedas"), bandReasonText("sin_franja"), bandBadgeText(5), nextBandText(5), prizeWinnersText(2), CARDS_PRIZE_TEXT,
    winnerHeadline({ listed: true, prize: false, card: true }), winnerCardNote({ listed: true, prize: true, card: true })].join(" ");
  assert.doesNotMatch(todo, /\b(tenés|querés|podés|hacé|andá|vos)\b/i);
});
