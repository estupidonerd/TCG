"use client";

import { useCallback, useState } from "react";
import { useRouter } from "next/navigation";
import { EmptyState } from "@/components/ui/empty-state";
import type { CodeBatchStats } from "@/lib/supabase/types";
import { BatchCard } from "./batch-card";
import { CodesBulkPanel } from "./codes-bulk-panel";

// Lista de lotes con sus estadísticas, la selección de códigos (compartida
// entre todos los lotes), el panel de edición en masa y el contador fijo.
export function CodesManager({
  batches,
  packTypes,
}: {
  batches: CodeBatchStats[];
  packTypes: { id: string; name: string; archived?: boolean }[];
}) {
  const router = useRouter();
  const [selected, setSelected] = useState<Set<string>>(() => new Set());
  const [version, setVersion] = useState(0);
  // Cambia para montar el panel de edición en masa de nuevo, sin campos
  // marcados: después de aplicar y al elegir un lote completo.
  const [panelKey, setPanelKey] = useState(0);
  const [notice, setNotice] = useState<string | null>(null);

  const onToggle = useCallback((id: string, on: boolean) => {
    setNotice(null);
    setSelected((prev) => {
      if (prev.has(id) === on) return prev;
      const next = new Set(prev);
      if (on) next.add(id);
      else next.delete(id);
      return next;
    });
  }, []);

  const scrollToPanel = () =>
    requestAnimationFrame(() =>
      document.getElementById("edicion-masa-codigos")?.scrollIntoView({ behavior: "smooth", block: "start" }),
    );

  const onSelectWhole = (ids: string[]) => {
    setNotice(null);
    setPanelKey((k) => k + 1);
    setSelected((prev) => new Set([...prev, ...ids]));
  };

  // «Editar lote»: deja seleccionados exactamente los códigos de ese lote y
  // lleva al panel de edición en masa.
  const onEditWhole = (ids: string[]) => {
    setNotice(null);
    setPanelKey((k) => k + 1);
    setSelected(new Set(ids));
    scrollToPanel();
  };

  const onChanged = () => {
    setVersion((v) => v + 1);
    router.refresh();
  };

  const count = selected.size;

  return (
    <div className="flex flex-col gap-4 pb-24">
      {notice && (
        <p role="status" className="rounded bg-marca-violeta/10 px-3 py-2 text-sm font-semibold text-marca-violeta">
          {notice}
        </p>
      )}
      {count > 0 && (
        <CodesBulkPanel
          key={panelKey}
          ids={Array.from(selected)}
          onApplied={(message) => {
            setNotice(message);
            setPanelKey((k) => k + 1);
            onChanged();
          }}
        />
      )}

      <div className="flex flex-col gap-3">
        {batches.map((batch) => (
          <BatchCard
            key={batch.batch_label}
            batch={batch}
            packTypes={packTypes}
            selected={selected}
            onToggle={onToggle}
            onSelectWhole={onSelectWhole}
            onEditWhole={onEditWhole}
            version={version}
            onChanged={onChanged}
          />
        ))}
        {batches.length === 0 && (
          <EmptyState icon="🎟️" message="Todavía no se generó ningún lote de códigos." compact />
        )}
      </div>

      {/* Contador fijo, siempre a la vista. */}
      <div className="fixed inset-x-0 bottom-0 z-30 border-t border-marca-noche/10 bg-white/95 px-4 py-3 backdrop-blur-sm [padding-bottom:max(0.75rem,env(safe-area-inset-bottom))]">
        <div className="mx-auto flex max-w-5xl flex-wrap items-center gap-x-4 gap-y-2">
          <span role="status" className="text-sm font-bold text-marca-noche">
            {count} {count === 1 ? "código seleccionado" : "códigos seleccionados"}
          </span>
          {count > 0 && (
            <div className="ml-auto flex flex-wrap gap-2">
              <button
                type="button"
                onClick={scrollToPanel}
                className="rounded border border-marca-violeta px-3 py-1.5 text-sm font-semibold text-marca-violeta hover:bg-marca-violeta/10"
              >
                Editar seleccionados
              </button>
              <button
                type="button"
                onClick={() => {
                  setNotice(null);
                  setSelected(new Set());
                }}
                className="rounded border border-marca-rojo px-3 py-1.5 text-sm font-semibold text-marca-rojo hover:bg-marca-rojo/10"
              >
                Limpiar selección
              </button>
            </div>
          )}
        </div>
      </div>
    </div>
  );
}
