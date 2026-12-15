// El contador de la Colección de ANTES de los anillos de progreso (2.19): «N / M cartas conseguidas» y un chip por
// expansión («Nombre: tengo/total»). Ya NO se muestra (lo reemplazan los anillos de collection-rings.tsx, cuyos
// totales vienen de la base). Se deja el código por si se quiere volver a usar; no lo importa ninguna pantalla.
import type { CardSet, CollectionCard } from "@/lib/supabase/types";

export function LegacyCollectionCounter({ cards, setsInUse }: { cards: CollectionCard[]; setsInUse: CardSet[] }) {
  const totalObtained = cards.filter((c) => c.quantity > 0).length;
  const progressBySet = new Map<string, { obtained: number; total: number }>();
  for (const card of cards) {
    const entry = progressBySet.get(card.set_id) ?? { obtained: 0, total: 0 };
    entry.total += 1;
    if (card.quantity > 0) entry.obtained += 1;
    progressBySet.set(card.set_id, entry);
  }
  return (
    <>
      <p className="text-lg font-semibold text-fg">
        {totalObtained} / {cards.length} cartas conseguidas
      </p>
      {setsInUse.length > 0 && (
        <div className="flex flex-wrap gap-2">
          {setsInUse.map((set) => {
            const progress = progressBySet.get(set.id) ?? { obtained: 0, total: 0 };
            return (
              <span
                key={set.id}
                className="rounded-full border border-fg/15 bg-surface px-3 py-1 text-xs font-semibold text-fg/80"
              >
                {set.name}: {progress.obtained}/{progress.total}
              </span>
            );
          })}
        </div>
      )}
    </>
  );
}
