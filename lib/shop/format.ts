// Textos y reglas de la pantalla de la tienda. Todo puro (sin React ni red) para poder probarlo.
import type { ShopItem, ShopKind, ShopPeriod, ShopStatus } from "./types";

export const KIND_LABELS: Record<ShopKind, string> = {
  pack: "Sobres",
  random_card: "Cartas misteriosas",
  shield: "Escudos de racha",
  forge_item: "Objetos de forja",
  skin: "Skins",
  back: "Dorsos",
};

// Orden en que salen las secciones de la tienda.
export const KIND_ORDER: ShopKind[] = ["pack", "random_card", "shield", "forge_item", "skin", "back"];

// El tipo en singular, para la etiqueta de cada artículo.
export const KIND_SINGULAR: Record<ShopKind, string> = {
  pack: "Sobre",
  random_card: "Carta misteriosa",
  shield: "Escudo",
  forge_item: "Objeto de forja",
  skin: "Skin",
  back: "Dorso",
};

export const PERIOD_LABELS: Record<ShopPeriod, string> = {
  day: "por día",
  week: "por semana",
  cycle: "por ciclo",
  forever: "en total",
};

// «Límite: 1 por día», o null si no hay límite.
export function limitText(item: Pick<ShopItem, "per_user_limit" | "per_user_period">): string | null {
  if (item.per_user_limit === null || item.per_user_period === null) return null;
  return `Límite: ${item.per_user_limit} ${PERIOD_LABELS[item.per_user_period]}`;
}

// Lo que se ve en el botón de comprar y si se puede tocar.
export function buyButton(item: Pick<ShopItem, "status" | "stock_left" | "user_left">): { label: string; disabled: boolean } {
  switch (item.status) {
    case "ok":
      return { label: "Comprar", disabled: false };
    case "agotado":
      return { label: "Agotado", disabled: true };
    case "limite_alcanzado":
      return { label: "Límite alcanzado", disabled: true };
    case "inventario_lleno":
      return { label: "Inventario lleno", disabled: true };
    case "saldo_insuficiente":
      return { label: "Saldo insuficiente", disabled: true };
    case "ya_lo_tienes":
      return { label: "Ya lo tienes", disabled: true };
  }
}

// Una línea de ayuda bajo el artículo (lo que queda), o null.
export function leftText(item: Pick<ShopItem, "stock_left" | "user_left" | "status">): string | null {
  if (item.status === "agotado") return null;
  const parts: string[] = [];
  if (item.stock_left !== null) parts.push(item.stock_left === 1 ? "Queda 1 en la tienda" : `Quedan ${item.stock_left} en la tienda`);
  if (item.user_left !== null && item.status !== "limite_alcanzado") {
    parts.push(item.user_left === 1 ? "Te queda 1 por comprar" : `Te quedan ${item.user_left} por comprar`);
  }
  return parts.length > 0 ? parts.join(" · ") : null;
}

// «x3» cuando una compra entrega más de una unidad.
export function quantityText(item: Pick<ShopItem, "kind" | "quantity">): string | null {
  return (item.kind === "shield" || item.kind === "forge_item") && item.quantity > 1 ? `x${item.quantity}` : null;
}

// Los filtros de arriba de la tienda: Todo, Sobres, Cartas y Extras (escudos, objetos de forja, skins y dorsos juntos: los
// cosméticos son artículos normales, sin sección aparte).
export type ShopFilter = "all" | "pack" | "random_card" | "extras";

export const FILTER_LABELS: Record<Exclude<ShopFilter, "all">, string> = {
  pack: "Sobres",
  random_card: "Cartas",
  extras: "Extras",
};

const FILTER_ORDER: Exclude<ShopFilter, "all">[] = ["pack", "random_card", "extras"];

function filterOf(kind: ShopKind): Exclude<ShopFilter, "all"> {
  return kind === "pack" || kind === "random_card" ? kind : "extras";
}

// Los filtros que tienen algo que mostrar ahora (en el orden de siempre), sin «Todo».
export function availableFilters(items: Pick<ShopItem, "kind">[]): Exclude<ShopFilter, "all">[] {
  return FILTER_ORDER.filter((f) => items.some((i) => filterOf(i.kind) === f));
}

// Lo que se ve según el filtro elegido. Los artículos siguen en el orden de la tienda.
export function filterItems<T extends Pick<ShopItem, "kind">>(items: T[], filter: ShopFilter): T[] {
  return filter === "all" ? items : items.filter((i) => filterOf(i.kind) === filter);
}

const KNOWN: Record<string, string> = {
  ya_la_compraste: "Ya la has comprado en este ciclo: no se te cobró nada.",
  agotado: "Se agotó: alguien más lo compró antes.",
  limite_alcanzado: "Ya llegaste al límite de compras de este artículo.",
  inventario_lleno: "Tu inventario de este objeto está lleno: no se te cobró nada.",
  saldo_insuficiente: "No te alcanzan las monedas.",
  ya_lo_tienes: "Ya lo tienes: no se te cobró nada.",
};

// Los mensajes de la base que sí se muestran tal cual al jugador.
const PASS_THROUGH = [
  "Ese artículo no está disponible.",
  "Ese sobre no está disponible ahora.",
  "Tu cuenta está inhabilitada temporalmente y no puede hacer compras.",
  "Necesitas iniciar sesión.",
  "Disponible cuando existan las temporadas",
  "Los cosméticos están apagados por ahora.",
  "No hay cartas disponibles para esta carta misteriosa.",
  "Esa carta no está disponible.",
  "No hay cartas disponibles para este sobre. Contacta a un admin.",
];

export function shopErrorText(message: string | null | undefined): string {
  const text = message ?? "";
  for (const [code, label] of Object.entries(KNOWN)) if (text === code || text.includes(code)) return label;
  const pass = PASS_THROUGH.find((p) => text.includes(p));
  return pass ?? "No se pudo completar la compra. Intenta de nuevo.";
}

// El texto de confirmación antes de cobrar (botones: Comprar · Cancelar).
export function confirmText(item: Pick<ShopItem, "title">, formattedPrice: string): string {
  return `Vas a comprar ${item.title} por ${formattedPrice} monedas.`;
}

export function statusIsBlocking(status: ShopStatus): boolean {
  return status !== "ok";
}
