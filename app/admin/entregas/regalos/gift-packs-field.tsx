"use client";

import { fieldInputClass } from "@/components/admin/form-field";
import type { GiftPackInput } from "./types";

export type GiftPickablePack = { id: string; name: string };

const MAX_QUANTITY = 5;

// Sobres que se sortean al abrir el regalo: se elige un tipo de sobre y una
// cantidad de 1 a 5. Las probabilidades salen del tipo de sobre elegido.
export function GiftPacksField({
  packTypes,
  value,
  onChange,
}: {
  packTypes: GiftPickablePack[];
  value: GiftPackInput[];
  onChange: (next: GiftPackInput[]) => void;
}) {
  const byId = new Map(packTypes.map((p) => [p.id, p]));
  const available = packTypes.filter((p) => !value.some((v) => v.pack_type_id === p.id));

  // Se agrega apenas se elige en la lista (cantidad 1); la lista vuelve a
  // "Elige un tipo de sobre…" y ya no ofrece el que se agregó.
  const add = (id: string) => {
    if (!id || value.some((v) => v.pack_type_id === id)) return;
    onChange([...value, { pack_type_id: id, quantity: 1 }]);
  };

  const setQuantity = (id: string, quantity: number) => {
    const q = Math.min(MAX_QUANTITY, Math.max(1, Math.trunc(quantity) || 1));
    onChange(value.map((v) => (v.pack_type_id === id ? { ...v, quantity: q } : v)));
  };

  return (
    <div className="flex flex-col gap-3">
      <p className="text-xs text-marca-noche/60">
        Cada sobre se sortea cuando el jugador abre el regalo, con las probabilidades de su tipo de
        sobre.
      </p>

      {value.length > 0 && (
        <ul className="flex flex-col gap-2">
          {value.map((item) => (
            <li
              key={item.pack_type_id}
              className="flex flex-wrap items-center gap-2 rounded border border-marca-noche/20 bg-marca-noche/5 px-3 py-2 text-sm"
            >
              <span className="min-w-0 flex-1 font-semibold text-marca-noche">
                {byId.get(item.pack_type_id)?.name ?? "Sobre"}
              </span>
              <label className="flex items-center gap-1 text-xs text-marca-noche/70">
                Cantidad
                <input
                  type="number"
                  min={1}
                  max={MAX_QUANTITY}
                  value={item.quantity}
                  onChange={(e) => setQuantity(item.pack_type_id, Number(e.target.value))}
                  className="w-16 rounded border border-marca-noche/20 bg-white px-2 py-1 text-sm"
                />
              </label>
              <button
                type="button"
                onClick={() => onChange(value.filter((v) => v.pack_type_id !== item.pack_type_id))}
                className="text-xs font-semibold text-marca-rojo hover:underline"
              >
                Quitar
              </button>
            </li>
          ))}
        </ul>
      )}

      {available.length > 0 ? (
        <select
          value=""
          onChange={(e) => add(e.target.value)}
          aria-label="Agregar un tipo de sobre a sortear"
          className={fieldInputClass}
        >
          <option value="">Elige un tipo de sobre para agregarlo…</option>
          {available.map((p) => (
            <option key={p.id} value={p.id}>
              {p.name}
            </option>
          ))}
        </select>
      ) : (
        <p className="text-xs text-marca-noche/60">
          {packTypes.length === 0 ? "Todavía no hay tipos de sobre." : "Ya agregaste todos los tipos de sobre."}
        </p>
      )}
    </div>
  );
}
