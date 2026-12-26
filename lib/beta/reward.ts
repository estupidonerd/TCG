// Premio de cierre de la beta (20261128000000_beta_reward): parámetros, quién ve el popup y sus líneas. Puro (sin React
// ni red) para poder probarlo.
import type { AccessMode } from "../access/constants.ts";

export const BETA_REWARD_KEY = "beta_reward_2026";
export const WELCOME_SHIELD_KEY = "welcome_shield";
// El popup no sale antes de la reapertura.
export const BETA_POPUP_FROM = "2027-01-07T00:00:00-05:00";

export type RewardParams = { cardsPerPack: number; perLeftover: number; base: number; baseLegendary: number };

export const DEFAULT_PARAMS: RewardParams = { cardsPerPack: 6, perLeftover: 10, base: 100, baseLegendary: 300 };

export function parseParams(raw: Partial<Record<keyof RewardParams, unknown>>): RewardParams | null {
  const read = (value: unknown, min: number, max: number) => {
    if (typeof value !== "number" && (typeof value !== "string" || value.trim() === "")) return null;
    const n = Number(value);
    return Number.isInteger(n) && n >= min && n <= max ? n : null;
  };
  const cardsPerPack = read(raw.cardsPerPack, 1, 1000);
  const perLeftover = read(raw.perLeftover, 0, 100000);
  const base = read(raw.base, 0, 1000000);
  const baseLegendary = read(raw.baseLegendary, 0, 1000000);
  if (cardsPerPack === null || perLeftover === null || base === null || baseLegendary === null) return null;
  return { cardsPerPack, perLeftover, base, baseLegendary };
}

// Lo que devuelve player_beta_reward().
export type PlayerReward = {
  cards_before: number;
  packs_granted: number;
  leftover_cards: number;
  cards_per_pack: number;
  coins_granted: number;
  had_legendary: boolean;
};

export function shouldShowRewardPopup(input: { accessMode: AccessMode; now: string | null; seen: boolean | null }): boolean {
  // seen o now nulos = no se pudo saber: mejor no mostrarlo.
  if (input.accessMode !== "open" || input.seen !== false || !input.now) return false;
  return Date.parse(input.now) >= Date.parse(BETA_POPUP_FROM);
}

export const POPUP_TEXT = {
  title: "Volvimos, y gracias por estar en la beta",
  intro: "El juego arranca de cero y tú sales con ventaja por haber estado desde el principio. Esto es lo que te dejamos:",
  coinsAfter: "para gastar en la tienda.",
  shield: "Un escudo gratis para proteger tu racha.",
  medal: "Tu medalla Beta y una carta que solo tienen los beta testers.",
  legendary: "Tenías legendarias en la beta. Ya no están, pero te dejamos más monedas para que vayas por la legendaria del primer ciclo.",
  forge:
    "Date una vuelta por la forja, dentro de Arcade: pones tus cartas repetidas y, con suerte, sale algo mejor. Si no sale, te devuelve unas monedas de consuelo.",
  openPacks: "Abrir mis sobres",
  go: "Vamos",
  tour: "Ver el recorrido",
};

// Las líneas que dependen de lo que tenía cada quien. Null = no sale.
export function packsLine(reward: PlayerReward): string | null {
  const { cards_before: cards, packs_granted: packs, cards_per_pack: per } = reward;
  if (packs <= 0) return null;
  const cartas = cards === 1 ? "Tu carta de la beta se convirtió" : `Tus ${cards} cartas de la beta se convirtieron`;
  const sobres = packs === 1 ? "1 sobre BetaRewards" : `${packs} sobres BetaRewards`;
  return `${cartas} en ${sobres}, uno por cada ${per}. ${packs === 1 ? "Lo" : "Los"} abres en Regalos.`;
}

export function leftoverLine(reward: PlayerReward): string | null {
  const n = reward.leftover_cards;
  if (n <= 0) return null;
  return n === 1
    ? "La carta que no alcanzó para otro sobre te la pagamos en monedas."
    : `Las ${n} cartas que no alcanzaron para otro sobre te las pagamos en monedas.`;
}
