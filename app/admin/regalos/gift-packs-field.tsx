"use client";

import { useState } from "react";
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
  const [choice, setChoice] = useState("");
  const byId = new Map(packTypes.map((p) => [p.id, p]));
  const available = packTypes.filter((p) => !value.some((v) => v.pack_type_id === p.id));

  const add = () => {
    if (!choice) return;
    onChange([...value, { pack_type_id: choice, quantity: 1 }]);
    setChoice("");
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
        <div className="flex gap-2">
          <select
            value={choice}
            onChange={(e) => setChoice(e.target.value)}
            aria-label="Tipo de sobre a sortear"
            className={`${fieldInputClass} min-w-0 flex-1`}
          >
            <option value="">Elige un tipo de sobre…</option>
            {available.map((p) => (
              <option key={p.id} value={p.id}>
                {p.name}
              </option>
            ))}
          </select>
          <button
            type="button"
            onClick={add}
            disabled={!choice}
            className="shrink-0 rounded border border-marca-violeta px-3 py-2 text-sm font-semibold text-marca-violeta hover:bg-marca-violeta/10 disabled:cursor-not-allowed disabled:opacity-50"
          >
            Agregar
          </button>
        </div>
      ) : (
        <p className="text-xs text-marca-noche/60">
          {packTypes.length === 0 ? "Todavía no hay tipos de sobre." : "Ya agregaste todos los tipos de sobre."}
        </p>
      )}
    </div>
  );
}
