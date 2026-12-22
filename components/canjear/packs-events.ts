// Aviso entre la sección «Tus sobres» y el puntico rojo del menú: la sección cuenta si quedan sobres listos y el menú
// lo muestra sin volver a consultar.
export const PACKS_STATUS_EVENT = "packs:status";

export function announcePacksPending(pending: boolean) {
  if (typeof window === "undefined") return;
  window.dispatchEvent(new CustomEvent(PACKS_STATUS_EVENT, { detail: { pending } }));
}
