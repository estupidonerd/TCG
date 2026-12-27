import { ADMIN } from "@/lib/admin/routes";
import Link from "next/link";
import { createClient } from "@/lib/supabase/server";
import { fieldInputClass } from "@/components/admin/form-field";
import { RARITIES, RARITY_LABELS } from "@/lib/supabase/types";
import type { Card, CardSet } from "@/lib/supabase/types";
import { CardsBrowser, type BrowserCard } from "./cards-browser";
import { AutoFilterForm } from "./filter-form";

type SortMode = "name" | "orden";

export default async function AdminCardsPage({
  searchParams,
}: {
  searchParams: Promise<{ set?: string; rarity?: string; genre?: string; q?: string; sort?: string; print?: string; sel?: string }>;
}) {
  const params = await searchParams;
  // ?sel=1: "Ver solo las seleccionadas". Se ignoran los demás filtros y se
  // carga todo el catálogo; el listado muestra solo las que están seleccionadas.
  const onlySelected = params.sel === "1";
  const { set: setFilter, rarity: rarityFilter, genre: genreFilter, q, sort, print: printFilter } = onlySelected
    ? { set: undefined, rarity: undefined, genre: undefined, q: undefined, sort: params.sort, print: undefined }
    : params;
  const onlyWithoutPrint = printFilter === "sin";
  const sortMode: SortMode = sort === "orden" ? "orden" : "name";
  const supabase = await createClient();

  const [{ data: sets }, { data: traits }, { data: genres }] = await Promise.all([
    supabase
      .from("card_sets")
      .select("id, name, slug, description, released_at, is_active")
      .order("name"),
    supabase.from("traits").select("id, name").order("sort_order"),
    supabase.from("genres").select("id, name").order("sort_order"),
  ]);

  let query = supabase
    .from("cards")
    .select("id, set_id, slug, name, rarity, image_front_url, is_active, sort_order, variant_of, is_secret")
    .order("name", { ascending: true });

  if (setFilter) query = query.eq("set_id", setFilter);
  if (rarityFilter) query = query.eq("rarity", rarityFilter);
  if (genreFilter) query = query.eq("genre_id", genreFilter);
  if (onlyWithoutPrint) query = query.is("print_front_url", null);
  if (q?.trim()) query = query.ilike("name", `%${q.trim()}%`);

  const { data: cards } = await query;

  const typedSets = (sets as CardSet[] | null) ?? [];

  // Agrupadas por expansión (alfabético, mismo orden que el selector de
  // arriba), y adentro de cada una por nombre o por el número interno
  // (sort_order) según lo que se elija -- sort_order es el orden que ve el
  // jugador en /coleccion, acá es solo una forma más de navegar el catálogo,
  // no la que manda por defecto.
  const typedCards = (cards as Card[] | null) ?? [];
  const cardsBySet = new Map<string, Card[]>();
  for (const card of typedCards) {
    const list = cardsBySet.get(card.set_id) ?? [];
    list.push(card);
    cardsBySet.set(card.set_id, list);
  }
  if (sortMode === "orden") {
    for (const list of cardsBySet.values()) {
      list.sort((a, b) => a.sort_order - b.sort_order);
    }
  }
  const knownSetIds = new Set(typedSets.map((s) => s.id));
  const orderedCards = [
    ...typedSets.flatMap((set) => cardsBySet.get(set.id) ?? []),
    ...typedCards.filter((card) => !knownSetIds.has(card.set_id)),
  ];

  return (
    <div className="flex flex-col gap-4">
      <div className="flex flex-wrap items-center justify-between gap-4">
        <h1 className="text-2xl">Cartas</h1>
        <div className="flex items-center gap-2">
          <Link
            href={ADMIN.cartasSubidaMasa}
            aria-label="Subir varias cartas"
            title="Subir varias cartas"
            className="flex h-9 w-9 items-center justify-center rounded border border-marca-noche/20 text-marca-noche hover:bg-marca-noche/5"
          >
            {/* Varias cartas apiladas con una flecha hacia arriba. */}
            <svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
              <rect x="3" y="7" width="10" height="14" rx="1.5" />
              <path d="M7 4.5h9.5A1.5 1.5 0 0 1 18 6v8" />
              <path d="M20.5 18V9m0 0-2.5 2.5M20.5 9l2.5 2.5" />
            </svg>
          </Link>
          <Link
            href={ADMIN.cartaNueva}
            className="rounded bg-marca-rojo px-4 py-2 text-sm font-semibold text-marca-claro"
          >
            Nueva carta
          </Link>
        </div>
      </div>

      <AutoFilterForm className="flex flex-wrap gap-3">
        {/* Primer renglón: las listas. Debajo, el buscador (al lado queda
            «Limpiar filtros» cuando hay algún filtro). */}
        <div className="flex w-full flex-wrap gap-3">
          <select name="set" defaultValue={setFilter ?? ""} className={`${fieldInputClass} w-full sm:w-auto`}>
            <option value="">Todas las expansiones</option>
            {typedSets.map((s) => (
              <option key={s.id} value={s.id}>
                {s.name}
              </option>
            ))}
          </select>
          <select
            name="rarity"
            defaultValue={rarityFilter ?? ""}
            className={`${fieldInputClass} w-full sm:w-auto`}
          >
            <option value="">Todas las rarezas</option>
            {RARITIES.map((r) => (
              <option key={r} value={r}>
                {RARITY_LABELS[r]}
              </option>
            ))}
          </select>
          <select name="genre" defaultValue={genreFilter ?? ""} className={`${fieldInputClass} w-full sm:w-auto`}>
            <option value="">Todos los géneros</option>
            {((genres as { id: string; name: string }[] | null) ?? []).map((g) => (
              <option key={g.id} value={g.id}>
                {g.name}
              </option>
            ))}
          </select>
          <select name="print" defaultValue={onlyWithoutPrint ? "sin" : ""} className={`${fieldInputClass} w-full sm:w-auto`}>
            <option value="">Con o sin archivo de impresión</option>
            <option value="sin">Sin archivo de impresión</option>
          </select>
          <select name="sort" defaultValue={sortMode} className={`${fieldInputClass} w-full sm:w-auto`}>
            <option value="name">Ordenar por nombre</option>
            <option value="orden">Ordenar por número interno</option>
          </select>
        </div>
        <input
          type="text"
          name="q"
          defaultValue={q ?? ""}
          placeholder="Buscar carta por nombre…"
          enterKeyHint="search"
          className={`${fieldInputClass} w-full sm:w-80`}
        />
      </AutoFilterForm>

      <CardsBrowser
        cards={orderedCards.map(
          (c): BrowserCard => ({
            id: c.id,
            name: c.name,
            set_id: c.set_id,
            rarity: c.rarity,
            image_front_url: c.image_front_url,
            is_active: c.is_active,
            isVariant: c.variant_of !== null && c.variant_of !== undefined,
            isSecret: c.is_secret === true,
          }),
        )}
        sets={typedSets.map((st) => ({ id: st.id, name: st.name }))}
        traits={((traits as { id: string; name: string }[] | null) ?? []).map((t) => ({ id: t.id, name: t.name }))}
        genres={((genres as { id: string; name: string }[] | null) ?? []).map((g) => ({ id: g.id, name: g.name }))}
        onlySelected={onlySelected}
      />
    </div>
  );
}
