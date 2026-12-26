// El resumen de lo que salió en un sobre. Puro (sin React ni red) para poder probarlo.
import type { Rarity } from "../supabase/types";

type Card = { card_id: string; rarity: Rarity; is_new: boolean; quantity: number };

const RARITY_ORDER: Rarity[] = ["comun", "rara", "epica", "legendaria"];
const RARITY_WORDS: Record<Rarity, [string, string]> = {
  comun: ["común", "comunes"],
  rara: ["rara", "raras"],
  epica: ["épica", "épicas"],
  legendaria: ["legendaria", "legendarias"],
};

const count = (n: number, [one, many]: [string, string]) => `${n} ${n === 1 ? one : many}`;

export function summaryTitle(total: number): string {
  return `Obtuviste ${count(total, ["carta", "cartas"])}`;
}

// «2 nuevas · 1 repetida · 2 comunes · 1 rara»: solo lo que hay.
export function summaryLine(cards: Card[]): string {
  const nuevas = cards.filter((c) => c.is_new).length;
  const parts: string[] = [];
  if (nuevas > 0) parts.push(count(nuevas, ["nueva", "nuevas"]));
  if (cards.length - nuevas > 0) parts.push(count(cards.length - nuevas, ["repetida", "repetidas"]));
  for (const rarity of RARITY_ORDER) {
    const n = cards.filter((c) => c.rarity === rarity).length;
    if (n > 0) parts.push(count(n, RARITY_WORDS[rarity]));
  }
  return parts.join(" · ");
}

// Cuántas copias tiene ahora el jugador de una carta. Si salió dos veces en el mismo sobre, la cifra buena es la mayor.
export function copiesOwned(cards: Card[], cardId: string): number {
  return Math.max(0, ...cards.filter((c) => c.card_id === cardId).map((c) => c.quantity));
}
