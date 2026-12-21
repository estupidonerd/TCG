"use client";

import { useState, useTransition, type FormEvent } from "react";
import { useRouter } from "next/navigation";
import { FORGE_ITEM_MODES, FORGE_ITEM_TARGETS, numText } from "@/lib/forge/admin";
import { itemEffectText } from "@/lib/forge/format";
import type { AdminForgeItem, ForgeItemMode, ForgeItemTarget } from "@/lib/forge/types";
import { saveForgeItem } from "./actions";

const inputClass =
  "w-full rounded border border-line-strong bg-surface px-3 py-2 text-sm text-fg focus:border-accent focus:outline-none disabled:opacity-60";
const primaryButton =
  "min-h-11 rounded bg-primary px-4 py-2 text-sm font-semibold text-on-primary-soft transition-opacity hover:opacity-90 disabled:cursor-not-allowed disabled:opacity-50";
const secondaryButton =
  "min-h-11 rounded border border-line-strong bg-surface px-4 py-2 text-sm font-semibold text-fg transition-colors hover:border-accent hover:text-accent";

function Field({ label, hint, children }: { label: string; hint?: string; children: React.ReactNode }) {
  return (
    <label className="flex flex-col gap-1">
      <span className="text-sm font-semibold text-fg">{label}</span>
      {children}
      {hint && <span className="text-xs text-muted">{hint}</span>}
    </label>
  );
}

function ItemForm({ item, onDone }: { item: AdminForgeItem | null; onDone: () => void }) {
  const router = useRouter();
  const [mode, setMode] = useState<ForgeItemMode>(item?.mode ?? "boost");
  const [target, setTarget] = useState<ForgeItemTarget>(item?.target ?? "rare");
  const [error, setError] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();

  function onSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setError(null);
    const formData = new FormData(event.currentTarget);
    formData.set("mode", mode);
    formData.set("target", mode === "boost" ? target : "");
    startTransition(async () => {
      const res = await saveForgeItem(formData);
      if (!res.ok) {
        setError(res.error);
        return;
      }
      router.refresh();
      onDone();
    });
  }

  return (
    <form onSubmit={onSubmit} className="flex flex-col gap-4 rounded-lg border border-line bg-surface p-4">
      {item && <input type="hidden" name="id" value={item.id} />}
      <div className="grid gap-4 sm:grid-cols-2">
        <Field label="Nombre">
          <input name="name" defaultValue={item?.name ?? ""} maxLength={60} required className={inputClass} />
        </Field>
        <Field label="Máximo por jugador" hint="Vacío = sin máximo.">
          <input name="max_quantity" inputMode="numeric" defaultValue={item ? String(item.max_quantity ?? "") : "10"} className={inputClass} />
        </Field>
        <Field label="Tipo" hint={item ? "No se cambia: crea un objeto nuevo." : undefined}>
          <select value={mode} onChange={(e) => setMode(e.target.value as ForgeItemMode)} disabled={Boolean(item)} className={inputClass}>
            {FORGE_ITEM_MODES.map((m) => (
              <option key={m.value} value={m.value}>
                {m.label}
              </option>
            ))}
          </select>
        </Field>
        {mode === "boost" && (
          <Field label="Sube la posibilidad de">
            <select value={target} onChange={(e) => setTarget(e.target.value as ForgeItemTarget)} disabled={Boolean(item)} className={inputClass}>
              {FORGE_ITEM_TARGETS.map((t) => (
                <option key={t.value} value={t.value}>
                  {t.label}
                </option>
              ))}
            </select>
          </Field>
        )}
        {mode === "boost" && target !== "legendary" && (
          <Field label="Multiplicador" hint="Acepta decimales: 1,25 o 1,5 (2 = el doble). El aumento sale del peso de fallar.">
            <input name="multiplier" inputMode="decimal" defaultValue={String(item?.multiplier ?? 2)} className={inputClass} />
          </Field>
        )}
        {mode === "boost" && target === "legendary" && (
          <Field label="Puntos de probabilidad" hint="Por ejemplo 2 = 2 de cada 100 forjas. Salen del fallo.">
            <input name="points" inputMode="decimal" defaultValue={String(item?.points ?? 2)} className={inputClass} />
          </Field>
        )}
      </div>
      <Field label="Imagen (opcional)" hint="WebP, JPG o PNG de hasta 1 MB.">
        <input
          type="file"
          name="image"
          accept="image/webp,image/jpeg,image/png"
          className="text-sm text-fg file:mr-2 file:min-h-10 file:cursor-pointer file:rounded file:border-0 file:bg-accent file:px-3 file:py-1.5 file:text-sm file:font-semibold file:text-on-primary"
        />
      </Field>
      {item?.image_url && (
        <div className="flex items-center gap-3">
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img src={item.image_url} alt="" className="h-16 w-16 rounded border border-line object-contain" />
          <label className="flex items-center gap-2 text-sm text-fg">
            <input type="checkbox" name="remove_image" className="h-4 w-4" /> Quitar imagen
          </label>
        </div>
      )}
      <label className="flex items-center gap-2 text-sm font-semibold text-fg">
        <input type="checkbox" name="active" defaultChecked={item?.active ?? true} className="h-4 w-4" />
        Activo (se puede vender y regalar; si lo apagas, quien ya lo tiene lo puede seguir usando)
      </label>
      {error && (
        <p role="alert" className="rounded border border-danger/40 bg-danger/10 px-3 py-2 text-sm text-danger">
          {error}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <button type="submit" disabled={pending} className={primaryButton}>
          {pending ? "Guardando…" : item ? "Guardar cambios" : "Crear objeto"}
        </button>
        <button type="button" onClick={onDone} disabled={pending} className={secondaryButton}>
          Cancelar
        </button>
      </div>
    </form>
  );
}

// El catálogo de objetos de forja. Los objetos no se borran: se desactivan. «Editar» abre el formulario en su lugar.
export function ForgeItemsAdmin({ items }: { items: AdminForgeItem[] }) {
  const [editing, setEditing] = useState<string | null>(null);

  return (
    <div className="flex flex-col gap-3">
      {editing === "nuevo" ? (
        <ItemForm item={null} onDone={() => setEditing(null)} />
      ) : (
        <button type="button" onClick={() => setEditing("nuevo")} className={`self-start ${primaryButton}`}>
          Crear un objeto
        </button>
      )}
      {items.length === 0 ? (
        <p className="rounded-lg border border-line bg-surface p-4 text-sm text-muted">Todavía no hay objetos de forja.</p>
      ) : (
        <ul className="flex flex-col gap-2">
          {items.map((item) =>
            editing === item.id ? (
              <li key={item.id}>
                <ItemForm item={item} onDone={() => setEditing(null)} />
              </li>
            ) : (
              <li key={item.id} className="flex flex-wrap items-center gap-3 rounded-lg border border-line bg-surface p-3">
                {item.image_url && (
                  // eslint-disable-next-line @next/next/no-img-element
                  <img src={item.image_url} alt="" className="h-10 w-10 rounded border border-line object-contain" />
                )}
                <div className="min-w-0 flex-1">
                  <p className="text-sm font-semibold text-fg">
                    {item.name}
                    {!item.active && <span className="ml-2 text-xs font-normal text-danger">Inactivo</span>}
                  </p>
                  <p className="text-xs text-muted">
                    {itemEffectText(item)} · máximo {item.max_quantity === null ? "sin límite" : numText(item.max_quantity)} ·{" "}
                    {item.holders} {item.holders === 1 ? "jugador lo tiene" : "jugadores lo tienen"} ({item.units}{" "}
                    {item.units === 1 ? "unidad" : "unidades"})
                  </p>
                </div>
                <button type="button" onClick={() => setEditing(item.id)} className={secondaryButton}>
                  Editar
                </button>
              </li>
            ),
          )}
        </ul>
      )}
    </div>
  );
}
