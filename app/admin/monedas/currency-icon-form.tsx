"use client";

import { useState, useTransition, type ChangeEvent, type FormEvent } from "react";
import { CoinAmount } from "@/components/coins/coin-amount";
import { DEFAULT_CURRENCY_ICON } from "@/components/providers/wallet-provider";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { removeCurrencyIcon, updateCurrencyIcon } from "./actions";

const ACCEPT = "image/webp,image/png,image/svg+xml";

// Ícono de la moneda: el único dato de la moneda (no tiene nombre). Imagen
// cuadrada WebP, PNG o SVG, con vista previa y «Quitar ícono» para volver al de
// por defecto. El servidor vuelve a validar todo (tipo, peso, que sea cuadrada).
export function CurrencyIconForm({ initialUrl }: { initialUrl: string | null }) {
  const [savedUrl, setSavedUrl] = useState<string | null>(initialUrl);
  const [preview, setPreview] = useState<string | null>(null);
  const [localError, setLocalError] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [confirmingRemove, setConfirmingRemove] = useState(false);
  const [pending, startTransition] = useTransition();

  const shown = preview ?? savedUrl ?? DEFAULT_CURRENCY_ICON;

  // Revisión rápida en el navegador (el servidor repite la de verdad): que se
  // vea y que sea cuadrada. En SVG el navegador no siempre da medidas, ahí
  // decide el servidor.
  const handleChange = (event: ChangeEvent<HTMLInputElement>) => {
    setNotice(null);
    setError(null);
    setLocalError(null);
    const file = event.target.files?.[0];
    if (!file) {
      setPreview(null);
      return;
    }
    const url = URL.createObjectURL(file);
    const probe = new Image();
    probe.onload = () => {
      const isSvg = file.type === "image/svg+xml";
      if (!isSvg && probe.naturalWidth !== probe.naturalHeight) {
        setLocalError(`La imagen tiene que ser cuadrada (la tuya mide ${probe.naturalWidth} × ${probe.naturalHeight}).`);
        setPreview(null);
        URL.revokeObjectURL(url);
        return;
      }
      setPreview(url);
    };
    probe.onerror = () => {
      setLocalError("No se pudo leer esa imagen.");
      setPreview(null);
    };
    probe.src = url;
  };

  const handleSubmit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    const form = event.currentTarget;
    const data = new FormData(form);
    setError(null);
    setNotice(null);
    startTransition(async () => {
      try {
        const result = await updateCurrencyIcon(data);
        if ("error" in result) {
          setError(result.error);
          return;
        }
        setSavedUrl(result.url);
        setPreview(null);
        form.reset();
        setNotice("Ícono actualizado.");
      } catch {
        setError("No se pudo subir el ícono. Intenta de nuevo.");
      }
    });
  };

  const handleRemove = () => {
    setConfirmingRemove(false);
    setError(null);
    setNotice(null);
    startTransition(async () => {
      try {
        const result = await removeCurrencyIcon();
        if ("error" in result) {
          setError(result.error);
          return;
        }
        setSavedUrl(null);
        setPreview(null);
        setNotice("Volvió el ícono por defecto.");
      } catch {
        setError("No se pudo quitar el ícono. Intenta de nuevo.");
      }
    });
  };

  return (
    <section aria-labelledby="icono-moneda" className="flex max-w-lg flex-col gap-4">
      <h2 id="icono-moneda" className="text-xl">
        Ícono
      </h2>
      <p className="text-sm text-muted">
        Aquí solo se guarda el ícono, que aparece junto a cada cifra del juego (no lleva ningún nombre). Sube una
        imagen cuadrada (WebP, PNG o SVG, hasta 512 KB).
      </p>

      <div className="flex items-center gap-4 rounded-lg border border-line bg-surface p-4">
        {/* eslint-disable-next-line @next/next/no-img-element -- vista previa de un ícono propio o subido */}
        <img src={shown} alt="Vista previa del ícono" className="h-16 w-16 shrink-0 rounded border border-line object-contain" />
        <div className="flex flex-col gap-1">
          <span className="text-xs text-muted">Así se ve junto a una cifra:</span>
          <CoinAmount amount={1234} iconUrl={shown} className="text-lg font-bold text-fg" />
          {!savedUrl && !preview && <span className="text-xs text-muted">Ahora usa el ícono por defecto.</span>}
        </div>
      </div>

      {(localError || error) && (
        <p role="alert" className="rounded border border-danger/40 bg-danger/10 px-3 py-2 text-sm text-danger">
          {localError ?? error}
        </p>
      )}
      {notice && (
        <p role="status" className="rounded border border-accent/40 bg-accent/10 px-3 py-2 text-sm text-accent">
          {notice}
        </p>
      )}

      <form onSubmit={handleSubmit} className="flex flex-col gap-3">
        <input
          type="file"
          name="icon"
          accept={ACCEPT}
          onChange={handleChange}
          className="text-sm text-fg file:mr-2 file:rounded file:border-0 file:bg-accent file:px-3 file:py-1.5 file:text-sm file:font-semibold file:text-on-primary"
        />
        <div className="flex flex-wrap gap-2">
          <button
            type="submit"
            disabled={pending || !preview}
            className="rounded bg-primary px-4 py-2 text-sm font-semibold text-on-primary-soft transition-opacity hover:opacity-90 disabled:cursor-not-allowed disabled:opacity-50"
          >
            {pending ? "Guardando…" : "Guardar ícono"}
          </button>
          {savedUrl && (
            <button
              type="button"
              onClick={() => setConfirmingRemove(true)}
              disabled={pending}
              className="rounded border border-line-strong px-4 py-2 text-sm font-semibold text-fg hover:border-primary hover:text-primary disabled:opacity-50"
            >
              Quitar ícono
            </button>
          )}
        </div>
      </form>

      {confirmingRemove && (
        <ConfirmDialog
          message="Se borra el ícono que subiste y todo el juego vuelve a mostrar el ícono por defecto. ¿Seguro?"
          confirmLabel="Quitar ícono"
          destructive
          onConfirm={handleRemove}
          onCancel={() => setConfirmingRemove(false)}
        />
      )}
    </section>
  );
}
