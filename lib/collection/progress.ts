// Anillos de progreso de la Colección (2.19). Los números los calcula la base (player_collection_progress):
// tengo = cartas distintas del grupo que el jugador tiene; total = las que no son secretas más las secretas que ya
// tiene. Aquí solo se leen y se dibujan; nunca se calcula un total con cartas secretas en el navegador.

export type CollectionRing = { set_id: string; slug: string; name: string; have: number; total: number };

// Lee la respuesta de la base y descarta lo que no tenga la forma esperada (nunca falla).
export function parseCollectionProgress(data: unknown): CollectionRing[] {
  if (!Array.isArray(data)) return [];
  const rings: CollectionRing[] = [];
  for (const item of data) {
    if (typeof item !== "object" || item === null) continue;
    const row = item as Record<string, unknown>;
    if (
      typeof row.set_id !== "string" ||
      typeof row.slug !== "string" ||
      typeof row.name !== "string" ||
      typeof row.have !== "number" ||
      typeof row.total !== "number" ||
      !Number.isFinite(row.have) ||
      !Number.isFinite(row.total) ||
      row.total <= 0
    ) {
      continue;
    }
    rings.push({ set_id: row.set_id, slug: row.slug, name: row.name, have: Math.max(0, row.have), total: row.total });
  }
  return rings;
}

// Qué tan lleno está el anillo, de 0 a 1.
export function ringFraction(have: number, total: number): number {
  if (!(total > 0) || !(have > 0)) return 0;
  return Math.min(1, have / total);
}

export function ringLabel(ring: Pick<CollectionRing, "have" | "total">): string {
  return `${ring.have}/${ring.total}`;
}

export function ringIsComplete(ring: Pick<CollectionRing, "have" | "total">): boolean {
  return ring.total > 0 && ring.have >= ring.total;
}

// Tocar un anillo filtra la Colección por ese grupo; tocarlo de nuevo quita el filtro.
export function toggleRingFilter(current: string, setId: string): string {
  return current === setId ? "" : setId;
}

// La etiqueta que lee un lector de pantalla.
export function ringAriaLabel(ring: CollectionRing): string {
  return `${ring.name}: ${ring.have} de ${ring.total} cartas`;
}
