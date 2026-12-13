// Avisos entre las piezas de la semana (la pantalla Semanal, la animación de revelar y el
// puntico del menú) sin que ninguna consulte por su cuenta lo que ya sabe otra.

// «Puede haber una entrega nueva»: la animación de revelar se fija si hay algo pendiente
// (después del reto diario o de usar un escudo).
export const WEEKLY_CHECK_EVENT = "weekly:check";
// «Hay (o ya no hay) una entrega por revelar»: la usa el puntico del menú.
export const WEEKLY_STATUS_EVENT = "weekly:status";
// «Lo de la semana cambió»: la pantalla Semanal se vuelve a cargar (por ejemplo, al cerrar la
// animación de revelar).
export const WEEKLY_CHANGED_EVENT = "weekly:changed";

function send(name: string, detail?: unknown) {
  if (typeof window === "undefined") return;
  window.dispatchEvent(new CustomEvent(name, { detail }));
}

export const announceWeeklyCheck = () => send(WEEKLY_CHECK_EVENT);
export const announceWeeklyPending = (pending: boolean) => send(WEEKLY_STATUS_EVENT, { pending });
export const announceWeeklyChanged = () => send(WEEKLY_CHANGED_EVENT);
