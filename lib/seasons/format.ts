// Textos y cuentas de la pantalla de temporada. Todo puro (sin React ni red) para poder probarlo.
import type { BandReason, SeasonAwards, SeasonProgress } from "./types";

// La marca del ritmo perfecto queda siempre al 80 % de la barra y la barra nunca se llena (tope del 97 %).
export const PACE_MARK_PERCENT = 80;
export const BAR_MAX_PERCENT = 97;

// Cuánto se llena la barra con un total frente a la referencia (el ritmo perfecto a hoy o la temporada perfecta).
// Debajo de la referencia sube en línea recta hasta la marca: con un total igual queda exactamente en el 80 %.
// Por encima, el 17 % que queda hasta el tope se reparte con una curva que se va aplanando
// (80 + 17 × (1 − 1/veces la referencia)): quien lleva más siempre se ve un poco más lleno, sin salto en la marca
// y sin llegar nunca al tope.
export function barFillPercent(total: number, reference: number): number {
  if (!(reference > 0) || !(total > 0)) return 0;
  const ratio = total / reference;
  const percent =
    ratio <= 1
      ? PACE_MARK_PERCENT * ratio
      : PACE_MARK_PERCENT + (BAR_MAX_PERCENT - PACE_MARK_PERCENT) * (1 - 1 / ratio);
  return Math.min(BAR_MAX_PERCENT, Math.max(0, Math.round(percent * 10) / 10));
}

// «Vas N por debajo» o «Vas N por encima» del ritmo perfecto.
export function paceGap(total: number, pace: number): { direction: "debajo" | "encima" | "igual"; amount: number } {
  const diff = pace - total;
  if (diff > 0) return { direction: "debajo", amount: diff };
  if (diff < 0) return { direction: "encima", amount: -diff };
  return { direction: "igual", amount: 0 };
}

export const PACE_DISCLAIMER_NOTE =
  "El equipo puede reconocer a los mejores de cada temporada con algo especial. Las cuentas duplicadas o con trampas pueden ser excluidas.";

export const OPEN_SEASON_TEXT = "Temporada abierta";
// El premio de cartas al top 10. Dice los grupos, nunca cuáles cartas.
export const CARDS_PRIZE_TEXT =
  "Premio: cartas para los 10 primeros. Del 1.º, una legendaria; del 2.º al 5.º, una épica, variante o secreta; del 6.º al 10.º, una rara.";

// El titular para quien salió en la lista de ganadores. Distingue el premio personalizado de las cartas.
export function winnerHeadline(awards: SeasonAwards | null | undefined): string | null {
  if (!awards?.listed) return null;
  if (awards.prize) return "¡Ganaste el premio!";
  if (awards.card) return "¡Ganaste cartas!";
  return "¡Quedaste entre los 10 primeros!";
}

// Lo que va debajo del titular en la ventana de fin (ahí no se dibuja la carta).
export function winnerCardNote(awards: SeasonAwards | null | undefined): string | null {
  if (!awards?.listed || !awards.card) return null;
  return awards.prize ? "También recibiste una carta: ya está en tu colección." : "Tu carta ya está en tu colección.";
}

// El texto cuando no hay franja, según el motivo que devuelve la base.
export function bandReasonText(reason: BandReason | null | undefined): string {
  switch (reason) {
    case "pocos_jugadores":
      return "El ranking se activa cuando haya más jugadores.";
    case "sin_monedas":
      return "Consigue tus primeras monedas de la temporada para entrar al ranking.";
    case "sin_franja":
      return "Todavía no estás en el 50% superior. Cada moneda cuenta.";
    default:
      return "";
  }
}

export const bandBadgeText = (threshold: number): string => `Estás en el ${threshold}% superior`;
export const nextBandText = (nextBand: number): string => `para subir al top ${nextBand}%`;

// «Lo reciben los 3 primeros» (con uno solo: «Lo recibe quien quede primero»).
export function prizeWinnersText(count: number): string {
  return count === 1 ? "Lo recibe quien quede primero" : `Lo reciben los ${count} primeros`;
}

// La franja final guardada («10» = top 10 %): su texto, o el de que no hubo franja.
export function finalBandText(band: string | null | undefined): string {
  return band ? `Quedaste en el ${band}% superior` : "Esta vez no quedaste en una franja";
}

export function pastBandText(band: string | null | undefined): string {
  return band ? `${band}% superior` : "Sin franja";
}

// ¿Hay algo nuevo para el jugador? Un premio visible que no ha visto en su versión actual (el de la temporada en
// curso o el de la recién anunciada), o la ventana de fin de temporada sin ver. Es lo que enciende el punto rojo.
export function seasonPending(progress: SeasonProgress | null | undefined): boolean {
  if (!progress) return false;
  const prize = progress.prize;
  if (prize && prize.configured && !prize.seen) return true;
  const announced = progress.previous?.announcement?.prize;
  if (announced && !announced.seen) return true;
  return Boolean(progress.previous?.end_window);
}

// La tarjeta de espera: la temporada anterior ya terminó y todavía no se anuncian los ganadores.
export function awaitingAnnouncement(progress: SeasonProgress | null | undefined): { name: string } | null {
  const previous = progress?.previous;
  if (!previous || previous.announced) return null;
  return { name: previous.name };
}
