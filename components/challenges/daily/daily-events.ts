// Aviso entre la pantalla del reto y el puntico rojo del menú: la pantalla cuenta si
// el reto de hoy quedó pendiente y el menú lo muestra sin volver a consultar.
export const DAILY_STATUS_EVENT = "daily:status";

export function announceDailyPending(pending: boolean) {
  if (typeof window === "undefined") return;
  window.dispatchEvent(new CustomEvent(DAILY_STATUS_EVENT, { detail: { pending } }));
}
