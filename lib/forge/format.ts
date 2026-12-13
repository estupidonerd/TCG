// Lógica y textos de la pantalla de la forja. Todo puro (sin React ni red) para poder probarlo.
import type { ForgeCard, ForgeLevel, ForgePreview } from "./types";

// La selección es «carta -> cuántas copias se ponen».
export type Selection = Map<string, number>;

export const BLOCKED_TEXT =
  "Ya forjaste hoy. Vuelve mañana o consigue una forja extra en la tienda.";
export const FAIL_NOTE = "Si la forja falla, pierdes las cartas y recibes un consuelo.";

export function selectionTotal(selection: Selection): number {
  let total = 0;
  for (const qty of selection.values()) total += qty;
  return total;
}

// [{card_id, quantity}] en el orden de la selección, listo para mandar a la base.
export function selectionToInputs(selection: Selection): { card_id: string; quantity: number }[] {
  return Array.from(selection.entries())
    .filter(([, quantity]) => quantity > 0)
    .map(([card_id, quantity]) => ({ card_id, quantity }));
}

// Pone una copia más de una carta, sin pasar de lo que le sobra ni del máximo total. Devuelve la
// misma selección si no se puede.
export function addCopy(selection: Selection, card: Pick<ForgeCard, "card_id" | "available">, max: number): Selection {
  const current = selection.get(card.card_id) ?? 0;
  if (current >= card.available || selectionTotal(selection) >= max) return selection;
  const next = new Map(selection);
  next.set(card.card_id, current + 1);
  return next;
}

// Quita una copia de una carta (y la saca de la selección si era la última).
export function removeCopy(selection: Selection, cardId: string): Selection {
  const current = selection.get(cardId) ?? 0;
  if (current <= 0) return selection;
  const next = new Map(selection);
  if (current === 1) next.delete(cardId);
  else next.set(cardId, current - 1);
  return next;
}

// Cuántas copias de una carta siguen libres para poner.
export function freeCopies(selection: Selection, card: Pick<ForgeCard, "card_id" | "available">): number {
  return Math.max(0, card.available - (selection.get(card.card_id) ?? 0));
}

// Si una carta de la selección ya no está entre las que se pueden forjar (o le sobran menos), se
// ajusta: así una recarga de la lista nunca deja una selección imposible.
export function pruneSelection(selection: Selection, cards: Pick<ForgeCard, "card_id" | "available">[]): Selection {
  const available = new Map(cards.map((c) => [c.card_id, c.available]));
  const next: Selection = new Map();
  for (const [cardId, qty] of selection) {
    const free = available.get(cardId) ?? 0;
    const fit = Math.min(qty, free);
    if (fit > 0) next.set(cardId, fit);
  }
  return next;
}

export function levelLabel(level: ForgeLevel): string {
  return level === "altas" ? "Altas" : level === "medias" ? "Medias" : "Bajas";
}

// 1, 2 o 3 tramos encendidos del medidor.
export function levelSteps(level: ForgeLevel): 1 | 2 | 3 {
  return level === "altas" ? 3 : level === "medias" ? 2 : 1;
}

export type ForgeButton = {
  // 'forge' = gratis, 'extra' = con una ficha, 'blocked' = ya no puede hoy.
  kind: "forge" | "extra" | "blocked";
  label: string;
  disabled: boolean;
  // Una ayuda corta cuando está apagado por el número de cartas.
  hint: string | null;
};

// El botón de la forja según la forja gratis de hoy, las fichas y cuántas cartas se pusieron.
export function forgeButton(preview: ForgePreview | null, total: number, min: number, max: number): ForgeButton {
  const inRange = total >= min && total <= max;
  const rangeHint = inRange ? null : `Elige entre ${min} y ${max} cartas.`;
  if (!preview) return { kind: "forge", label: "Forjar", disabled: true, hint: rangeHint };
  if (preview.free_available) {
    return { kind: "forge", label: "Forjar", disabled: !inRange, hint: rangeHint };
  }
  if (preview.tokens > 0) {
    return { kind: "extra", label: `Usar forja extra (tienes ${preview.tokens})`, disabled: !inRange, hint: rangeHint };
  }
  return { kind: "blocked", label: BLOCKED_TEXT, disabled: true, hint: null };
}

// Los errores de la base ya vienen en español; el código sin_forja_disponible y el resto se resumen.
export function forgeErrorText(message: string | null | undefined): string {
  const text = (message ?? "").trim();
  if (text.includes("sin_forja_disponible")) return BLOCKED_TEXT;
  if (
    /^(Elige entre|Las cartas legendarias|La carta ".+" no se puede forjar|No puedes usar|Una de las cartas no existe|Cada carta necesita|El formato de las cartas|Necesitas iniciar sesión)/.test(
      text,
    )
  ) {
    return text;
  }
  return "No se pudo completar. Intenta de nuevo.";
}

// «1 carta» / «3 cartas».
export function cardsLabel(n: number): string {
  return `${n} ${n === 1 ? "carta" : "cartas"}`;
}
