"use client";

import { useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { ShopLinkButton } from "@/components/challenges/shop/shop-links";
import { SHOP_LINK_LIMITS, charCount, validateShopLink, type ShopLink } from "@/lib/shop/link";
import { clearShopLink, saveShopLink } from "./actions";

const inputClass =
  "w-full rounded border border-line-strong bg-surface px-3 py-2 text-sm text-fg focus:border-accent focus:outline-none";
const primaryButton =
  "min-h-11 rounded bg-primary px-4 py-2 text-sm font-semibold text-on-primary-soft transition-opacity hover:opacity-90 disabled:cursor-not-allowed disabled:opacity-50";
const secondaryButton =
  "min-h-11 rounded border border-line-strong bg-surface px-4 py-2 text-sm font-semibold text-fg transition-colors hover:border-accent hover:text-accent disabled:cursor-not-allowed disabled:opacity-50";

// El botón externo de la Tienda: el texto y la dirección (con su contador), la vista previa del botón tal
// como lo ve el jugador, «Guardar» y «Quitar» (que borra los dos).
export function LinkForm({ initial }: { initial: ShopLink | null }) {
  const router = useRouter();
  const [label, setLabel] = useState(initial?.label ?? "");
  const [url, setUrl] = useState(initial?.url ?? "");
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();

  const labelCount = charCount(label);
  const urlCount = charCount(url);
  // La vista previa solo se dibuja si lo escrito ya sería válido (lo mismo que revisa el servidor).
  const check = validateShopLink(label, url);
  const saved = initial !== null;

  function onSave(event: React.FormEvent) {
    event.preventDefault();
    setError(null);
    setNotice(null);
    startTransition(async () => {
      const res = await saveShopLink(label, url);
      if (!res.ok) {
        setError(res.error);
        return;
      }
      setLabel(label.trim());
      setUrl(url.trim());
      setNotice("Guardado. Ya se ve en la Tienda.");
      router.refresh();
    });
  }

  function onClear() {
    setError(null);
    setNotice(null);
    startTransition(async () => {
      const res = await clearShopLink();
      if (!res.ok) {
        setError(res.error);
        return;
      }
      setLabel("");
      setUrl("");
      setNotice("Quitado. La Tienda ya no muestra el botón.");
      router.refresh();
    });
  }

  return (
    <form onSubmit={onSave} className="flex flex-col gap-4 rounded-lg border border-line bg-surface p-4">
      <label className="flex flex-col gap-1">
        <span className="flex items-baseline justify-between gap-2 text-sm font-semibold text-fg">
          Texto del botón
          <span className={`text-xs font-normal ${labelCount > SHOP_LINK_LIMITS.label ? "text-danger" : "text-muted"}`} aria-live="polite">
            {labelCount}/{SHOP_LINK_LIMITS.label}
          </span>
        </span>
        <input
          value={label}
          onChange={(e) => setLabel(e.target.value)}
          placeholder="Por ejemplo: Apóyanos"
          autoComplete="off"
          className={inputClass}
        />
      </label>

      <label className="flex flex-col gap-1">
        <span className="flex items-baseline justify-between gap-2 text-sm font-semibold text-fg">
          Dirección (enlace)
          <span className={`text-xs font-normal ${urlCount > SHOP_LINK_LIMITS.url ? "text-danger" : "text-muted"}`} aria-live="polite">
            {urlCount}/{SHOP_LINK_LIMITS.url}
          </span>
        </span>
        <input
          type="url"
          inputMode="url"
          value={url}
          onChange={(e) => setUrl(e.target.value)}
          placeholder="https://…"
          autoComplete="off"
          className={inputClass}
        />
        <span className="text-xs text-muted">Tiene que empezar por https://. Se abre en una pestaña nueva.</span>
      </label>

      <div className="flex flex-col gap-2">
        <span className="text-sm font-semibold text-fg">Vista previa</span>
        <div className="rounded-xl border border-dashed border-line-strong bg-page p-4">
          {check.ok ? (
            <ShopLinkButton link={check.value} preview />
          ) : (
            <p className="text-sm text-muted">Escribe el texto y la dirección para ver el botón.</p>
          )}
        </div>
      </div>

      {error && (
        <p role="alert" className="rounded border border-danger/40 bg-danger/10 px-3 py-2 text-sm text-danger">
          {error}
        </p>
      )}
      {notice && (
        <p role="status" className="text-sm font-semibold text-accent">
          {notice}
        </p>
      )}

      <div className="flex flex-wrap gap-2">
        <button type="submit" disabled={pending} className={primaryButton}>
          {pending ? "Guardando…" : "Guardar"}
        </button>
        <button type="button" onClick={onClear} disabled={pending || (!saved && label === "" && url === "")} className={secondaryButton}>
          Quitar
        </button>
      </div>
    </form>
  );
}
