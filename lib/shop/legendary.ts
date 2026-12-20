// La legendaria del ciclo: textos y cuentas de la pantalla (jugador y admin). Todo puro.
import type { LegendaryCycleStatus, LegendaryState } from "./types";

// «12 días, 3 h» / «5 h 20 min» / «14 min» / «40 s»: lo que falta para que termine el ciclo.
export function countdownText(totalSeconds: number): string {
  const s = Math.max(0, Math.floor(totalSeconds));
  const days = Math.floor(s / 86400);
  const hours = Math.floor((s % 86400) / 3600);
  const minutes = Math.floor((s % 3600) / 60);
  if (days > 0) return `${days} ${days === 1 ? "día" : "días"}, ${hours} h`;
  if (hours > 0) return `${hours} h ${minutes} min`;
  if (minutes > 0) return `${minutes} min`;
  return `${s} s`;
}

// Cuánto del precio lleva el jugador, de 0 a 100 (para la barra «Llevas X de Y»).
export function progressPercent(balance: number, price: number): number {
  if (price <= 0) return 100;
  return Math.max(0, Math.min(100, Math.floor((balance / price) * 100)));
}

export const NO_LEGENDARY_TEXT = "Este ciclo no hay legendaria. Lo que ahorres pasa al siguiente.";
export const SAVE_NOTE = "Si no la compras, tus monedas pasan al ciclo siguiente.";
// Una compra por jugador y ciclo. Tener ya la carta no lo impide (se puede reclamar igual).
export const OWNED_TEXT = "Ya la has comprado en este ciclo";

// Un aviso (no un bloqueo) para quien ya tiene copias de la carta.
export function ownedCopiesNote(quantity: number): string | null {
  if (quantity <= 0) return null;
  return quantity === 1
    ? "Ya tienes 1 copia de esta carta. Si la compras, tendrás otra."
    : `Ya tienes ${quantity} copias de esta carta. Si la compras, tendrás una más.`;
}

// El texto del botón (o el aviso que lo reemplaza) según el estado.
export function legendaryButton(status: LegendaryState["status"]): { label: string; disabled: boolean } {
  switch (status) {
    case "ok":
      return { label: "Comprar", disabled: false };
    case "saldo_insuficiente":
      return { label: "Saldo insuficiente", disabled: true };
    case "ya_la_compraste":
      return { label: OWNED_TEXT, disabled: true };
    case "sin_legendaria":
      return { label: "Sin legendaria este ciclo", disabled: true };
  }
}

// Los textos del admin para el estado de un ciclo.
export const CYCLE_STATUS_LABELS: Record<LegendaryCycleStatus, string> = {
  "sin carta": "Sin carta",
  lista: "Lista",
  activa: "Activa",
  cerrada: "Cerrada",
};

const MONTHS = ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic"];
const WEEKDAYS = ["dom", "lun", "mar", "mié", "jue", "vie", "sáb"];

// «jue 7 ene 2027» a partir de «2027-01-07» (sin pasar por zonas horarias).
export function dayLabel(isoDay: string): string {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(isoDay);
  if (!m) return isoDay;
  const date = new Date(Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3])));
  return `${WEEKDAYS[date.getUTCDay()]} ${date.getUTCDate()} ${MONTHS[date.getUTCMonth()]} ${date.getUTCFullYear()}`;
}

// Los errores de la legendaria que se muestran al jugador (además de los de la tienda).
export function legendaryErrorText(message: string | null | undefined): string | null {
  const t = message ?? "";
  if (t.includes("ya_la_compraste")) return "Ya la has comprado en este ciclo: no se te cobró nada.";
  if (t.includes("Esa carta no está disponible.")) return "Esa carta no está disponible ahora.";
  return null;
}

// Los errores del admin de la legendaria que se muestran tal cual; el resto, uno genérico.
export function adminLegendaryError(message: string | null | undefined): string {
  const t = message ?? "";
  const known = [
    "Este ciclo ya tiene compras: no se puede cambiar la carta.",
    "Esa carta no se puede poner: tiene que existir, estar activa y no ser una variante.",
    "Ese ciclo ya terminó.",
    "El precio tiene que ser de 1 moneda o más.",
    "El número de ciclo no es válido.",
    "Esa no es la legendaria de un ciclo.",
    "La piel del sobre no es válida.",
    "La imagen del sobre tiene que ser un archivo subido a la carpeta de sobres de la legendaria.",
  ];
  return known.find((k) => t.includes(k)) ?? "No se pudo guardar. Intenta de nuevo.";
}
