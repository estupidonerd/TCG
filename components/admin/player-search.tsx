"use client";

import { useEffect, useState } from "react";
import { FormField, fieldInputClass } from "@/components/admin/form-field";
import { searchPlayers, type PlayerOption } from "@/lib/admin/search-players";

// Buscador de jugadores por nombre, código o correo, con la lista de resultados. El texto lo guarda quien lo usa.
export function PlayerSearch({
  term,
  onTermChange,
  onPick,
  onError,
  label,
  hint,
  showEmail = false,
  showBanned = false,
  exclude,
}: {
  term: string;
  onTermChange: (term: string) => void;
  onPick: (player: PlayerOption) => void;
  onError: (message: string) => void;
  label: string;
  hint: string;
  showEmail?: boolean;
  // Marca «Suspendida» junto a las cuentas suspendidas.
  showBanned?: boolean;
  // Los ya elegidos, que no vuelven a ofrecerse.
  exclude?: ReadonlySet<string>;
}) {
  const [options, setOptions] = useState<PlayerOption[]>([]);

  // Busca mientras se escribe, con una pausa corta.
  useEffect(() => {
    if (term.trim().length < 2) {
      setOptions([]);
      return;
    }
    let cancelled = false;
    const id = window.setTimeout(async () => {
      const result = await searchPlayers(term);
      if (cancelled) return;
      if (result.ok) setOptions(result.players);
      else onError(result.error);
    }, 300);
    return () => {
      cancelled = true;
      window.clearTimeout(id);
    };
    // onError cambia en cada render de quien lo usa: solo se vuelve a buscar cuando cambia el texto.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [term]);

  const shown = exclude ? options.filter((o) => !exclude.has(o.id)) : options;

  return (
    <div className="flex flex-col gap-2">
      <FormField label={label} hint={hint}>
        <input type="search" value={term} onChange={(e) => onTermChange(e.target.value)} className={fieldInputClass} />
      </FormField>
      {shown.length > 0 && (
        <ul className="flex flex-col divide-y divide-marca-noche/10 rounded border border-marca-noche/15">
          {shown.map((o) => (
            <li key={o.id}>
              <button type="button" onClick={() => onPick(o)} className="w-full px-3 py-2 text-left text-sm hover:bg-marca-violeta/10">
                <span className="font-semibold">{o.name ?? "Sin nombre"}</span>{" "}
                <span className="text-marca-noche/60">{showEmail ? `${o.code} · ${o.email}` : o.code}</span>
                {showBanned && o.banned && (
                  <span className="ml-2 rounded bg-marca-rojo px-1.5 py-0.5 text-xs font-bold uppercase text-marca-claro">Suspendida</span>
                )}
              </button>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
