"use client";

import { CardPickerField, type PickableCard } from "./card-picker-field";

// Elige varias cartas del catálogo: el mismo buscador de CardPickerField para agregar de a una y la lista de las
// elegidas debajo, cada una con su botón para quitarla. Sin tope aquí: lo pone quien lo usa.
export function MultiCardPickerField({
  cards,
  value,
  onChange,
  max,
}: {
  cards: PickableCard[];
  value: string[];
  onChange: (ids: string[]) => void;
  max: number;
}) {
  const names = new Map(cards.map((c) => [c.id, c.name]));
  const full = value.length >= max;

  return (
    <div className="flex flex-col gap-2">
      {!full && (
        <CardPickerField
          cards={cards.filter((c) => !value.includes(c.id))}
          value=""
          onChange={(id) => {
            if (id && !value.includes(id)) onChange([...value, id]);
          }}
          placeholder="Buscar una carta para agregar…"
        />
      )}
      {full && <p className="text-xs text-marca-noche/60">Llegaste al máximo de {max} cartas.</p>}
      {value.length === 0 ? (
        <p className="text-xs text-marca-noche/60">Todavía no hay cartas en la lista.</p>
      ) : (
        <ul className="flex flex-wrap gap-2">
          {value.map((id) => (
            <li
              key={id}
              className="flex items-center gap-2 rounded border border-marca-noche/20 bg-marca-noche/5 px-2 py-1 text-sm text-marca-noche"
            >
              <span className="font-semibold">{names.get(id) ?? "Carta que ya no existe"}</span>
              <button
                type="button"
                onClick={() => onChange(value.filter((x) => x !== id))}
                aria-label={`Quitar ${names.get(id) ?? "la carta"} de la lista`}
                className="text-xs font-semibold text-marca-violeta hover:underline"
              >
                Quitar
              </button>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
