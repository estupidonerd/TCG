// Lógica y textos de la pantalla de la forja. Todo puro (sin React ni red) para poder probarlo.
import type { ForgeCard, ForgeItemInfo, ForgeItemReason, ForgeLevel, ForgeOutcome } from "./types";

// La selección es «carta -> cuántas copias se ponen».
export type Selection = Map<string, number>;

export const FAIL_NOTE = "Si la forja falla, pierdes las cartas y recibes un consuelo.";
export const SAFE_NOTE = "Con este objeto la forja no falla: si no sale algo mejor, recibes una carta común.";
export const MAXED_TEXT = "Ya está al máximo";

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
  label: string;
  disabled: boolean;
  // Una ayuda corta cuando está apagado por el número de cartas.
  hint: string | null;
};

// El botón de la forja: no hay límite de forjas, solo cuenta cuántas cartas se pusieron (y que el medidor haya llegado).
export function forgeButton(ready: boolean, total: number, min: number, max: number): ForgeButton {
  const inRange = total >= min && total <= max;
  return { label: "Forjar", disabled: !ready || !inRange, hint: inRange ? null : `Elige entre ${min} y ${max} cartas.` };
}

// Lo que hace un objeto, en una línea.
export function itemEffectText(item: Pick<ForgeItemInfo, "mode" | "target" | "multiplier" | "points">): string {
  if (item.mode === "safe") return "La forja no puede fallar";
  if (item.target === "legendary") return `Posibilidad de legendaria (+${String(item.points ?? 0).replace(".", ",")} puntos)`;
  const what = item.target === "rare" ? "rara" : item.target === "epic" ? "épica" : "variante";
  return `x${String(item.multiplier ?? 1).replace(".", ",")} la posibilidad de ${what}`;
}

// Por qué un objeto no se puede usar con las cartas puestas.
export const REASON_TEXT: Record<ForgeItemReason, string> = {
  sin_fallo: "Ahora no hay fallo que quitar.",
  sin_comun: "No hay una carta común que dar para las expansiones puestas.",
  sin_variante: "Ninguna de las cartas puestas tiene una variante disponible.",
  sin_resultado: "Ese resultado no puede salir con estas cartas.",
  fallo_en_piso: "La posibilidad de fallar ya está en el mínimo.",
  sin_legendaria: "No hay una legendaria disponible para la expansión de la que más cartas pusiste.",
};

// El mensaje de la apertura según lo que salió (con falla no hay apertura).
export function outcomeMessage(outcome: ForgeOutcome): string {
  switch (outcome) {
    case "variant":
      return "¡La forja dio una variante!";
    case "legendary":
      return "¡La forja dio una legendaria!";
    case "common":
      return "La forja te dio una carta común";
    default:
      return "¡La forja funcionó!";
  }
}

// Los errores de la base ya vienen en español; los códigos y el resto se traducen.
export function forgeErrorText(message: string | null | undefined): string {
  const text = (message ?? "").trim();
  const reason = /objeto_no_usable:([a-z_]+)/.exec(text)?.[1];
  if (reason) return `${REASON_TEXT[reason as ForgeItemReason] ?? "Ese objeto no se puede usar."} No se gastó nada.`;
  if (text.includes("item_insuficiente")) return "Ya no tienes ese objeto.";
  if (
    /^(Elige entre|Las cartas legendarias|La carta ".+" no se puede forjar|No puedes usar|Una de las cartas no existe|Cada carta necesita|El formato de las cartas|Necesitas iniciar sesión|Ese objeto no existe)/.test(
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
