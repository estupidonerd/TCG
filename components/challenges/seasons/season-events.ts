// Aviso entre pantallas: «hay (o ya no hay) algo nuevo de la temporada» para el puntico rojo del menú de Arcade y
// el de la subpestaña Temporada.
export const SEASON_STATUS_EVENT = "season:status";

export function announceSeasonPending(pending: boolean) {
  if (typeof window === "undefined") return;
  window.dispatchEvent(new CustomEvent(SEASON_STATUS_EVENT, { detail: { pending } }));
}
