"use client";

import { useCallback, useEffect, useRef, useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { fieldInputClass } from "@/components/admin/form-field";
import { ErrorMessage } from "@/components/admin/submit-button";
import { describeCadence } from "@/lib/packs/auto-admin";
import { listRemoved, restoreSchedule, type RemovedItem } from "./actions";
import { secondaryButton } from "./fields";
import { HELP } from "./help";

type Page = { items: RemovedItem[]; total: number; page: number; pages: number; all: number };

// Las programaciones quitadas de una regla (ruleId) o las personalizadas (null), con su botón «Devolver». Sin correos.
// embedded: va dentro de la caja de la regla, separada por una línea; sola, lleva su propia caja.
export function RemovedList({
  ruleId,
  title,
  ruleOff = false,
  embedded = false,
}: {
  ruleId: string | null;
  title: string;
  ruleOff?: boolean;
  embedded?: boolean;
}) {
  const router = useRouter();
  const [search, setSearch] = useState("");
  const [page, setPage] = useState(1);
  const [data, setData] = useState<Page | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();
  // Para que un doble clic no envíe dos veces antes de que el botón se deshabilite.
  const busy = useRef(false);

  const load = useCallback(async () => {
    const result = await listRemoved(ruleId, search, page);
    if (result.ok) setData(result);
    else setError(result.error);
  }, [ruleId, search, page]);

  // Con una pausa corta, para no consultar en cada tecla.
  useEffect(() => {
    const id = window.setTimeout(() => void load(), search ? 300 : 0);
    return () => window.clearTimeout(id);
  }, [load, search]);

  const restore = (item: RemovedItem) => {
    if (busy.current) return;
    busy.current = true;
    setError(null);
    setNotice(null);
    startTransition(async () => {
      const result = await restoreSchedule(item.id);
      if (!result.ok) setError(result.error);
      else {
        setNotice(result.restored ? `Se devolvió a ${item.name ?? item.code}.` : "Ya estaba devuelta.");
        router.refresh();
      }
      await load();
      busy.current = false;
    });
  };

  return (
    <section
      aria-label={title}
      className={`flex flex-col gap-3 ${embedded ? "border-t border-marca-noche/15 pt-4" : "rounded-lg border border-marca-noche/15 bg-white p-4"}`}
    >
      <h3 className="text-base font-bold">
        {title} ({data?.all ?? "…"})
      </h3>
      <p className="text-xs text-marca-noche/60">{HELP.removed}</p>
      {ruleOff && <p className="rounded bg-marca-amarillo/30 px-3 py-2 text-sm">La regla está apagada: quien devuelvas no acumula hasta que la enciendas.</p>}
      {data && data.all > 0 && (
        <label className="flex flex-col gap-1">
          <input
            type="search"
            value={search}
            onChange={(e) => {
              setSearch(e.target.value);
              setPage(1);
            }}
            placeholder="Nombre o código"
            aria-label="Buscar entre las quitadas"
            className={`${fieldInputClass} sm:max-w-xs`}
          />
          <span className="text-xs text-marca-noche/60">{HELP.removedSearch}</span>
        </label>
      )}
      <ErrorMessage message={error} />
      {notice && (
        <p role="status" className="text-sm text-marca-violeta">
          {notice}
        </p>
      )}
      {data && data.total === 0 && (
        <p className="text-sm text-marca-noche/70">{data.all === 0 ? "No hay ninguna quitada." : "Nadie coincide con la búsqueda."}</p>
      )}
      <ul className="flex flex-col divide-y divide-marca-noche/10">
        {data?.items.map((item) => (
          <li key={item.id} className="flex flex-wrap items-center gap-3 py-2 text-sm">
            <span className="min-w-0 flex-1">
              <span className="font-semibold">{item.name ?? "Sin nombre"}</span> <span className="text-xs text-marca-noche/60">{item.code}</span>
              {ruleId === null && (
                <span className="block text-xs text-marca-noche/60">
                  {item.packType} · {describeCadence(item.cadence, item.day, item.every)}
                </span>
              )}
            </span>
            {!item.canRestore && <span className="text-xs font-semibold text-marca-rojo">Ya no tiene ese nivel</span>}
            <button type="button" onClick={() => restore(item)} disabled={pending || !item.canRestore} className={secondaryButton}>
              Devolver
            </button>
          </li>
        ))}
      </ul>
      {data && data.pages > 1 && (
        <div className="flex items-center gap-3 text-sm">
          <button type="button" onClick={() => setPage(data.page - 1)} disabled={data.page <= 1} className={secondaryButton}>
            Anterior
          </button>
          <span>
            Página {data.page} de {data.pages}
          </span>
          <button type="button" onClick={() => setPage(data.page + 1)} disabled={data.page >= data.pages} className={secondaryButton}>
            Siguiente
          </button>
        </div>
      )}
    </section>
  );
}
