"use client";

import { useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { extraChoiceWarning, extraOptionLabel } from "@/lib/cosmetics/admin";
import type { AdminCosmetic } from "@/lib/cosmetics/types";
import type { LegendaryCycleRow } from "@/lib/shop/types";
import { clearLegendaryExtra, saveLegendaryExtra } from "./actions";

const inputClass =
  "w-full rounded border border-line-strong bg-surface px-3 py-2 text-sm text-fg focus:border-accent focus:outline-none disabled:opacity-50";
const primaryButton =
  "min-h-11 rounded bg-primary px-4 py-2 text-sm font-semibold text-on-primary-soft transition-opacity hover:opacity-90 disabled:cursor-not-allowed disabled:opacity-50";
const dangerButton =
  "min-h-11 rounded border border-danger/50 bg-surface px-4 py-2 text-sm font-semibold text-danger transition-colors hover:bg-danger/10 disabled:cursor-not-allowed disabled:opacity-50";

function thumbOf(c: AdminCosmetic | undefined): string | null {
  return c ? (c.preview_url ?? c.back_url ?? c.cover_url ?? c.mat_url ?? null) : null;
}

// Un selector de cosméticos ya creados (Skin o Dorso), con «Ninguno» y la miniatura de lo elegido.
function Picker({
  label,
  value,
  options,
  onChange,
  disabled,
}: {
  label: string;
  value: string;
  options: AdminCosmetic[];
  onChange: (id: string) => void;
  disabled: boolean;
}) {
  const chosen = options.find((c) => c.id === value);
  const thumb = thumbOf(chosen);
  const warning = extraChoiceWarning(chosen);
  return (
    <div className="flex flex-col gap-2 rounded border border-line p-3">
      <label className="flex flex-col gap-1">
        <span className="text-sm font-semibold text-fg">{label}</span>
        <select value={value} onChange={(e) => onChange(e.target.value)} disabled={disabled} className={inputClass}>
          <option value="">Ninguno</option>
          {options.map((c) => (
            <option key={c.id} value={c.id}>
              {extraOptionLabel(c)}
            </option>
          ))}
        </select>
      </label>
      <div className="flex h-20 w-16 items-center justify-center overflow-hidden rounded border border-line bg-marca-noche/10">
        {thumb ? (
          // eslint-disable-next-line @next/next/no-img-element -- imagen del bucket cosmetics
          <img src={thumb} alt="" className="h-full w-full object-contain" draggable={false} />
        ) : (
          <span className="px-1 text-center text-[10px] text-muted">{chosen ? "Sin imagen" : "Ninguno"}</span>
        )}
      </div>
      {warning && (
        <p role="status" className="rounded border border-highlight bg-highlight/10 px-3 py-2 text-xs font-semibold text-fg">
          {warning}
        </p>
      )}
    </div>
  );
}

// El extra opcional de un ciclo: una skin y un dorso sorpresa que el jugador recibe, además de la carta, al comprar la
// legendaria. Se ELIGEN entre los cosméticos ya creados (los subes en «Skins y dorsos»). Antes de comprar los jugadores no
// ven nada del extra. Se puede cambiar siempre (también con compras): quien ya compró no lo recibe, solo quien compre después.
export function ExtraEditor({ row, closed, cosmetics }: { row: LegendaryCycleRow; closed: boolean; cosmetics: AdminCosmetic[] }) {
  const router = useRouter();
  const extra = row.extra;
  const [skinId, setSkinId] = useState(extra?.skin?.id ?? "");
  const [backId, setBackId] = useState(extra?.back?.id ?? "");
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();

  const disabled = closed || pending;
  const skins = cosmetics.filter((c) => c.kind === "skin");
  const backs = cosmetics.filter((c) => c.kind === "back");
  const changed = skinId !== (extra?.skin?.id ?? "") || backId !== (extra?.back?.id ?? "");

  function onSave() {
    setError(null);
    setNotice(null);
    startTransition(async () => {
      const res = await saveLegendaryExtra(row.item_id ?? "", skinId || null, backId || null);
      if (!res.ok) {
        setError(res.error);
        return;
      }
      setNotice(res.extra ? "Extra guardado." : "Este ciclo quedó sin extra.");
      router.refresh();
    });
  }

  function onClear() {
    setError(null);
    setNotice(null);
    startTransition(async () => {
      const res = await clearLegendaryExtra(row.item_id ?? "");
      if (!res.ok) {
        setError(res.error);
        return;
      }
      setSkinId("");
      setBackId("");
      setNotice("Este ciclo quedó sin extra.");
      router.refresh();
    });
  }

  return (
    <section aria-label={`Extra opcional del ciclo ${row.cycle_number}`} className="mt-4 flex flex-col gap-3 border-t border-line pt-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h4 className="text-sm font-bold text-fg">Extra opcional (sorpresa al comprar)</h4>
        <span className={`rounded-full border px-2.5 py-0.5 text-xs font-bold ${extra ? "border-accent text-accent" : "border-line-strong text-muted"}`}>
          {extra ? "Este ciclo tiene extra" : "Este ciclo no tiene extra"}
        </span>
      </div>
      <p className="text-xs text-muted">
        Una skin y un dorso que el jugador recibe, además de la carta, al comprar la legendaria. Elige entre los que ya creaste en
        «Skins y dorsos» (puede ser cualquiera, también uno en venta). Antes de comprar no ve nada del extra; si ya tenía uno, no se
        le vuelve a dar. Se puede cambiar siempre, también con compras: quien ya compró no recibe el cambio, solo quien compre después.
      </p>
      {row.purchases > 0 && !closed && (
        <p className="text-xs font-semibold text-muted">
          Este ciclo ya tiene {row.purchases} {row.purchases === 1 ? "compra" : "compras"}: lo que cambies aquí solo lo recibe quien compre desde ahora.
        </p>
      )}
      {closed && <p className="text-xs text-muted">Este ciclo ya terminó: no se puede editar.</p>}

      {cosmetics.length === 0 ? (
        <p className="rounded border border-line bg-page px-3 py-2 text-sm text-muted">
          Todavía no hay skins ni dorsos creados. Créalos primero en «Skins y dorsos» (pestaña Tienda).
        </p>
      ) : (
        <div className="grid gap-3 sm:grid-cols-2">
          <Picker label="Skin" value={skinId} options={skins} onChange={setSkinId} disabled={disabled} />
          <Picker label="Dorso" value={backId} options={backs} onChange={setBackId} disabled={disabled} />
        </div>
      )}

      <div className="flex flex-col gap-2">
        <div className="flex flex-wrap gap-2">
          <button type="button" onClick={onSave} disabled={disabled || !changed} className={primaryButton}>
            {pending ? "Guardando…" : "Guardar extra"}
          </button>
          {extra && (
            <button type="button" onClick={onClear} disabled={disabled} className={dangerButton}>
              Quitar todo el extra
            </button>
          )}
        </div>
        {notice && <p role="status" className="text-sm font-semibold text-fg">{notice}</p>}
        {error && <p role="alert" className="rounded border border-danger/40 bg-danger/10 px-3 py-2 text-sm font-semibold text-danger">{error}</p>}
      </div>
    </section>
  );
}
