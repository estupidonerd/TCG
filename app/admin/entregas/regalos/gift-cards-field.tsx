"use client";

import { useMemo, useState } from "react";
import { fieldInputClass } from "@/components/admin/form-field";
import { RARITY_LABELS } from "@/lib/supabase/types";
import type { Rarity } from "@/lib/supabase/types";
import type { GiftCardInput } from "./types";

export type GiftPickableCard = {
  id: string;
  name: string;
  rarity: Rarity;
  is_active: boolean;
  variant_of: string | null;
};

const MAX_CARDS = 20;
const MAX_QUANTITY = 20;

// Selección múltiple de cartas con una cantidad por carta. Mismo estilo que
// el buscador de cartas de otros formularios (CardPickerField), pero
// permitiendo varias.
export function GiftCardsField({
  cards,
  value,
  onChange,
}: {
  cards: GiftPickableCard[];
  value: GiftCardInput[];
  onChange: (next: GiftCardInput[]) => void;
}) {
  const [query, setQuery] = useState("");
  const [open, setOpen] = useState(false);
  const byId = useMemo(() => new Map(cards.map((c) => [c.id, c])), [cards]);
  const chosen = useMemo(() => new Set(value.map((v) => v.card_id)), [value]);

  const filtered = useMemo(() => {
    const q = query.trim().toLowerCase();
    return cards
      .filter((c) => !chosen.has(c.id) && (!q || c.name.toLowerCase().includes(q)))
      .slice(0, 20);
  }, [cards, chosen, query]);

  const add = (id: string) => {
    if (value.length >= MAX_CARDS) return;
    onChange([...value, { card_id: id, quantity: 1 }]);
    setQuery("");
  };

  const setQuantity = (id: string, quantity: number) => {
    const q = Math.min(MAX_QUANTITY, Math.max(1, Math.trunc(quantity) || 1));
    onChange(value.map((v) => (v.card_id === id ? { ...v, quantity: q } : v)));
  };

  const atLimit = value.length >= MAX_CARDS;

  return (
    <div className="flex flex-col gap-3">
      {value.length > 0 && (
        <ul className="flex flex-col gap-2">
          {value.map((item) => {
            const card = byId.get(item.card_id);
            return (
              <li
                key={item.card_id}
                className="flex flex-wrap items-center gap-2 rounded border border-marca-noche/20 bg-marca-noche/5 px-3 py-2 text-sm"
              >
                <span className="min-w-0 flex-1 font-semibold text-marca-noche">
                  {card?.name ?? "Carta"}
                  {card && (
                    <span className="ml-2 text-xs font-normal text-marca-noche/60">
                      {RARITY_LABELS[card.rarity]}
                      {card.variant_of && " · variante"}
                      {!card.is_active && " · inactiva"}
                    </span>
                  )}
                </span>
                <label className="flex items-center gap-1 text-xs text-marca-noche/70">
                  Cantidad
                  <input
                    type="number"
                    min={1}
                    max={MAX_QUANTITY}
                    value={item.quantity}
                    onChange={(e) => setQuantity(item.card_id, Number(e.target.value))}
                    className="w-16 rounded border border-marca-noche/20 bg-white px-2 py-1 text-sm"
                  />
                </label>
                <button
                  type="button"
                  onClick={() => onChange(value.filter((v) => v.card_id !== item.card_id))}
                  className="text-xs font-semibold text-marca-rojo hover:underline"
                >
                  Quitar
                </button>
              </li>
            );
          })}
        </ul>
      )}

      <div className="relative">
        <input
          type="text"
          value={query}
          onChange={(e) => {
            setQuery(e.target.value);
            setOpen(true);
          }}
          onFocus={() => setOpen(true)}
          onBlur={() => setTimeout(() => setOpen(false), 150)}
          disabled={atLimit}
          placeholder={atLimit ? "Máximo 20 cartas distintas" : "Buscar carta por nombre…"}
          className={`${fieldInputClass} w-full disabled:opacity-60`}
        />
        {open && !atLimit && filtered.length > 0 && (
          <ul className="absolute z-10 mt-1 max-h-64 w-full overflow-auto rounded border border-marca-noche/20 bg-white shadow-lg">
            {filtered.map((card) => (
              <li key={card.id}>
                <button
                  type="button"
                  onMouseDown={(e) => e.preventDefault()}
                  onClick={() => add(card.id)}
                  className="flex w-full items-center justify-between gap-2 px-3 py-2 text-left text-sm hover:bg-marca-violeta/10"
                >
                  <span className="font-semibold text-marca-noche">{card.name}</span>
                  <span className="shrink-0 text-xs text-marca-noche/60">
                    {RARITY_LABELS[card.rarity]}
                    {card.variant_of && " · variante"}
                    {!card.is_active && " · inactiva"}
                  </span>
                </button>
              </li>
            ))}
          </ul>
        )}
      </div>
      <p className="text-xs text-marca-noche/60">
        {value.length} de {MAX_CARDS} cartas distintas, hasta {MAX_QUANTITY} copias de cada una.
      </p>
    </div>
  );
}
