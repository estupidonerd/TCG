// Lista de usuarios bloqueados en /ajustes: operaciones puras para que la pantalla actualice
// la lista al instante y pueda devolverla a como estaba si el borrado falla.
export type BlockedEntryLike = { blockedId: string };

export function removeBlocked<T extends BlockedEntryLike>(list: T[], blockedId: string): T[] {
  return list.filter((entry) => entry.blockedId !== blockedId);
}

// Devuelve la entrada a su sitio (el mismo índice que tenía), sin duplicarla.
export function restoreBlocked<T extends BlockedEntryLike>(list: T[], entry: T, index: number): T[] {
  if (list.some((e) => e.blockedId === entry.blockedId)) return list;
  const next = [...list];
  next.splice(Math.min(Math.max(index, 0), next.length), 0, entry);
  return next;
}
