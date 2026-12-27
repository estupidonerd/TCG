"use client";

import { useEffect, useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { PackPreview } from "@/components/canjear/pack-preview";
import { PACK_IMAGE_RECOMMENDED, packImageFileError, resolvePackImage } from "@/lib/packs/image-rules";
import { formatKb } from "@/lib/splash/types";
import type { LegendaryCycleRow } from "@/lib/shop/types";
import { PACK_SKINS, type PackSkin } from "@/lib/supabase/types";
import { resetLegendaryPack, saveLegendaryPack } from "./actions";

const inputClass =
  "w-full rounded border border-line-strong bg-surface px-3 py-2 text-sm text-fg focus:border-accent focus:outline-none disabled:opacity-50";
const primaryButton =
  "min-h-11 rounded bg-primary px-4 py-2 text-sm font-semibold text-on-primary-soft transition-opacity hover:opacity-90 disabled:cursor-not-allowed disabled:opacity-50";
const secondaryButton =
  "min-h-11 rounded border border-line-strong bg-surface px-4 py-2 text-sm font-semibold text-fg transition-colors hover:border-accent hover:text-accent disabled:cursor-not-allowed disabled:opacity-50";

const SKIN_LABELS: Record<PackSkin, string> = { normal: "Normal", dorado: "Dorada", tornasolado: "Tornasolada" };

const SOURCE_TEXT = {
  own: "Imagen propia de este ciclo.",
  base: "Sin imagen propia: se usa la imagen base de «Sobre (imagen base)» en Sitio > Ajustes.",
  gradient: "Sin imagen propia ni base en Sitio > Ajustes: se usa el degradado violeta y rojo con el emoji.",
} as const;

// El sobre con que se abre la compra de la legendaria (2.26): imagen y piel opcionales, solo estéticas. Se pueden cambiar
// SIEMPRE, también con el ciclo en curso y con compras (la carta no). Sin elección, el sobre es el base. Los jugadores no
// ven nada de esto antes de comprar. Es otro formulario aparte del ciclo (un formulario no puede ir dentro de otro).
export function PackEditor({ row, closed, baseImageUrl }: { row: LegendaryCycleRow; closed: boolean; baseImageUrl: string | null }) {
  const router = useRouter();
  const savedImage = row.pack_image_url;
  const savedSkin = row.pack_skin;
  const [skin, setSkin] = useState<PackSkin>(savedSkin);
  const [picked, setPicked] = useState<{ name: string; size: number; url: string } | null>(null);
  const [removeImage, setRemoveImage] = useState(false);
  const [fileKey, setFileKey] = useState(0);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();

  // Libera la dirección temporal de la vista previa cuando se cambia de archivo o se cierra la pantalla.
  useEffect(() => {
    const url = picked?.url;
    return () => {
      if (url) URL.revokeObjectURL(url);
    };
  }, [picked?.url]);

  const disabled = closed || pending;
  const isBase = savedImage === null && savedSkin === "normal";
  const ownImage = picked ? picked.url : removeImage ? null : savedImage;
  const shown = resolvePackImage(ownImage, baseImageUrl);
  const changed = picked !== null || removeImage || skin !== savedSkin;

  function onPick(file: File | undefined) {
    setError(null);
    setNotice(null);
    if (!file) {
      setPicked(null);
      return;
    }
    const problem = packImageFileError(file);
    if (problem) {
      setError(problem);
      setPicked(null);
      setFileKey((k) => k + 1);
      return;
    }
    setPicked({ name: file.name, size: file.size, url: URL.createObjectURL(file) });
    setRemoveImage(false);
  }

  function onSave(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setError(null);
    setNotice(null);
    const formData = new FormData(event.currentTarget);
    formData.set("skin", skin);
    formData.set("remove_image", removeImage ? "on" : "");
    startTransition(async () => {
      const res = await saveLegendaryPack(row.item_id ?? "", formData);
      if (!res.ok) {
        setError(res.error);
        return;
      }
      setNotice("Sobre guardado.");
      setPicked(null);
      setRemoveImage(false);
      setFileKey((k) => k + 1);
      router.refresh();
    });
  }

  function onReset() {
    setError(null);
    setNotice(null);
    startTransition(async () => {
      const res = await resetLegendaryPack(row.item_id ?? "");
      if (!res.ok) {
        setError(res.error);
        return;
      }
      setSkin("normal");
      setPicked(null);
      setRemoveImage(false);
      setFileKey((k) => k + 1);
      setNotice("El ciclo volvió al sobre base.");
      router.refresh();
    });
  }

  return (
    <section aria-label={`Sobre de la compra del ciclo ${row.cycle_number}`} className="mt-4 flex flex-col gap-3 border-t border-line pt-4">
      <form onSubmit={onSave} className="flex flex-col gap-3">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <h4 className="text-sm font-bold text-fg">Sobre de la compra (opcional)</h4>
          <span className={`rounded-full border px-2.5 py-0.5 text-xs font-bold ${isBase ? "border-line-strong text-muted" : "border-accent text-accent"}`}>
            {isBase ? "Sobre base" : "Sobre propio"}
          </span>
        </div>
        <p className="text-xs text-muted">
          El sobre que se abre cuando el jugador compra la legendaria. Por defecto es el sobre base (la imagen de «Sobre (imagen base)»
          en Ajustes o, si no hay, el degradado de siempre). Puedes ponerle una imagen y una piel propias a este ciclo, y cambiarlas en
          cualquier momento, también con compras: es solo estético. Antes de comprar el jugador no ve nada del sobre.
        </p>
        {closed && <p className="text-xs text-muted">Este ciclo ya terminó: no se puede editar.</p>}

        <div className="flex flex-wrap items-start gap-4">
          <div className="flex flex-col items-center gap-1">
            <PackPreview imageUrl={shown.url} skin={skin} />
            <span className="text-[11px] text-muted">Vista previa</span>
          </div>
          <div className="flex min-w-0 flex-1 flex-col gap-3">
            <p className="text-xs text-muted">{SOURCE_TEXT[shown.source]}</p>

            <div className="flex flex-col gap-1.5">
              <span className="text-sm font-semibold text-fg">Imagen del sobre</span>
              <input
                key={fileKey}
                type="file"
                name="image"
                accept="image/webp,image/jpeg,image/png"
                disabled={disabled}
                onChange={(e) => onPick(e.target.files?.[0])}
                aria-label={`Imagen del sobre del ciclo ${row.cycle_number}`}
                className="text-sm text-fg file:mr-2 file:min-h-10 file:cursor-pointer file:rounded file:border-0 file:bg-accent file:px-3 file:py-1.5 file:text-sm file:font-semibold file:text-on-primary"
              />
              <span className="text-xs text-muted">
                PNG, JPG o WebP de hasta 8 MB (como la imagen de un tipo de sobre). Se dibuja a 3:4 y se recorta para llenar el sobre:
                recomendado {PACK_IMAGE_RECOMMENDED}, con lo importante hacia el centro. La banda inferior con «Toca para abrir» la tapa un poco.
              </span>
              {picked && (
                <span className="text-xs text-fg">
                  Elegiste <strong>{picked.name}</strong> ({formatKb(picked.size)}). Se sube al guardar.
                </span>
              )}
              {savedImage && !picked && (
                <label className="flex items-center gap-2 text-sm text-fg">
                  <input
                    type="checkbox"
                    checked={removeImage}
                    disabled={disabled}
                    onChange={(e) => setRemoveImage(e.target.checked)}
                    className="h-4 w-4"
                  />
                  Quitar imagen (la piel se queda como esté elegida)
                </label>
              )}
            </div>

            <label className="flex max-w-56 flex-col gap-1">
              <span className="text-sm font-semibold text-fg">Piel del sobre</span>
              <select value={skin} disabled={disabled} onChange={(e) => setSkin(e.target.value as PackSkin)} className={inputClass}>
                {PACK_SKINS.map((s) => (
                  <option key={s} value={s}>
                    {SKIN_LABELS[s]}
                  </option>
                ))}
              </select>
              <span className="text-xs text-muted">Se dibuja encima de la imagen que resulte.</span>
            </label>
          </div>
        </div>

        <div className="flex flex-wrap items-center gap-2">
          <button type="submit" disabled={disabled || !changed} className={primaryButton}>
            {pending ? "Guardando…" : "Guardar sobre"}
          </button>
          <button type="button" onClick={onReset} disabled={disabled || isBase} className={secondaryButton}>
            Volver al sobre base
          </button>
        </div>
        {notice && (
          <p role="status" className="text-sm font-semibold text-fg">
            {notice}
          </p>
        )}
        {error && (
          <p role="alert" className="rounded border border-danger/40 bg-danger/10 px-3 py-2 text-sm font-semibold text-danger">
            {error}
          </p>
        )}
      </form>
    </section>
  );
}
