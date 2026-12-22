// «¿Hay algo pendiente?» (el reto diario, la carta de la semana, los sobres automáticos): un dato compartido por el puntico del menú y los de
// las subpestañas, para que se consulte una sola vez. Puro (sin React ni red) para poder probarlo.

export type PendingKind = "daily" | "weekly" | "packs";

// El reto de hoy está pendiente si no se empezó o quedó a medias. Sin reto (o sin dato), no.
export function isDailyPending(status: string | null | undefined): boolean {
  return status === "not_started" || status === "in_progress";
}

type Entry = {
  value: boolean;
  // Cuándo se supo el valor (nulo = todavía no se sabe).
  at: number | null;
  owner: string | null;
  inflight: Promise<void> | null;
  // Sube con cada valor nuevo: una consulta vieja no pisa un aviso que llegó mientras viajaba.
  version: number;
  listeners: Set<() => void>;
};

export function createPendingStore() {
  const entries = new Map<PendingKind, Entry>();

  function entry(kind: PendingKind): Entry {
    let e = entries.get(kind);
    if (!e) {
      e = { value: false, at: null, owner: null, inflight: null, version: 0, listeners: new Set() };
      entries.set(kind, e);
    }
    return e;
  }

  function set(kind: PendingKind, value: boolean, now = Date.now()) {
    const e = entry(kind);
    e.version += 1;
    e.at = now;
    if (e.value === value) return;
    e.value = value;
    e.listeners.forEach((listener) => listener());
  }

  return {
    get: (kind: PendingKind): boolean => entry(kind).value,
    set,
    subscribe(kind: PendingKind, listener: () => void): () => void {
      const e = entry(kind);
      e.listeners.add(listener);
      return () => e.listeners.delete(listener);
    },
    // Consulta solo si hace falta: si ya hay una en camino se reutiliza, y si el valor tiene menos de maxAge también.
    refresh(kind: PendingKind, userId: string, check: () => Promise<boolean>, maxAge: number, now = Date.now()): Promise<void> {
      const e = entry(kind);
      if (e.owner !== null && e.owner !== userId) {
        // Otro jugador en la misma pestaña: lo del anterior no sirve.
        set(kind, false, now);
        e.at = null;
        e.inflight = null;
      }
      e.owner = userId;
      if (e.inflight) return e.inflight;
      if (e.at !== null && now - e.at < maxAge) return Promise.resolve();
      const version = e.version;
      const request: Promise<void> = check()
        .then((value) => {
          if (e.version === version && e.owner === userId) set(kind, value, now);
        })
        // Si falla, no se guarda nada: se vuelve a preguntar la próxima vez.
        .catch(() => {})
        .finally(() => {
          if (e.inflight === request) e.inflight = null;
        });
      e.inflight = request;
      return request;
    },
  };
}
