"use client";

import { useState, useTransition, type FormEvent } from "react";
import { ChallengeBanner as Banner } from "@/components/challenges/challenge-banner";
import { ColorField } from "@/components/admin/color-field";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import {
  BANNER_CONTENT_LINE_DEFAULT,
  BANNER_MAX_BYTES,
  BANNER_RECOMMENDED_SIZE,
  BANNER_RECOMMENDED_WIDTH,
  BANNER_SUBTITLE_MAX,
  BANNER_TITLE_MAX,
  type ChallengeBanner,
} from "@/lib/challenges/types";
import { removeBannerImage, saveBanner } from "./actions";
import { BannerImageField, type Dims } from "./banner-image-field";

const inputClass =
  "w-full rounded border border-line-strong bg-surface px-3 py-2 text-sm text-fg focus:border-accent focus:outline-none";
const primaryButton =
  "min-h-11 rounded bg-primary px-4 py-2 text-sm font-semibold text-on-primary-soft transition-opacity hover:opacity-90 disabled:cursor-not-allowed disabled:opacity-50";

const MAIN_HINT = `Súbela en WebP, de ${BANNER_RECOMMENDED_WIDTH} px de ancho. El alto lo eliges tú. A ${BANNER_RECOMMENDED_WIDTH} px de ancho, la línea por defecto (16:4) cae a los 480 px de alto (${BANNER_RECOMMENDED_SIZE}): si tu imagen es más alta, el contenido se pone encima de ella desde esa línea; si es más baja, el contenido empieza donde ella termina. La línea se puede mover con el deslizador de abajo. También sirven JPG y PNG, hasta 1 MB. Si es más angosta que la pantalla, se agranda para llegar de lado a lado y se verá más suave. Lo importante del dibujo va en el centro, y el tercio inferior izquierdo de la franja de arriba tranquilo, porque ahí va el título. La imagen no lleva texto dibujado.`;
const ALT_HINT = `La imagen especial se puede mostrar en lugar de la normal (por ejemplo, en una fecha especial). Mismas reglas: WebP de ${BANNER_RECOMMENDED_WIDTH} px de ancho y el alto que quieras (o JPG/PNG), hasta 1 MB. Tiene su propia casilla de «contenido debajo» y su propia línea.`;

// Una ranura: título, subtítulo, las dos imágenes, el interruptor de la imagen
// especial y la vista previa en celular y en escritorio (con lo que se escribe y
// se elige, antes de guardar).
export function BannerSlotForm({ slot, label, initial }: { slot: string; label: string; initial: ChallengeBanner }) {
  const [saved, setSaved] = useState(initial);
  const [title, setTitle] = useState(initial.title ?? "");
  const [subtitle, setSubtitle] = useState(initial.subtitle ?? "");
  const [showAlt, setShowAlt] = useState(initial.show_alt);
  const [contentBelow, setContentBelow] = useState(initial.content_below);
  const [altContentBelow, setAltContentBelow] = useState(initial.alt_content_below);
  const [contentLine, setContentLine] = useState(Number(initial.content_line));
  const [altContentLine, setAltContentLine] = useState(Number(initial.alt_content_line));
  const [mainDims, setMainDims] = useState<Dims | null>(null);
  const [altDims, setAltDims] = useState<Dims | null>(null);
  const [titleColor, setTitleColor] = useState(initial.title_color);
  const [subtitleColor, setSubtitleColor] = useState(initial.subtitle_color);
  const [mainPreview, setMainPreview] = useState<string | null>(null);
  const [altPreview, setAltPreview] = useState<string | null>(null);
  const [mainFile, setMainFile] = useState<File | null>(null);
  const [altFile, setAltFile] = useState<File | null>(null);
  const [resetKey, setResetKey] = useState(0);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [confirmRemove, setConfirmRemove] = useState<"main" | "alt" | null>(null);
  const [removing, setRemoving] = useState<"main" | "alt" | null>(null);
  const [pending, startTransition] = useTransition();

  const mainUrl = mainPreview ?? saved.image_url;
  const altUrl = altPreview ?? saved.alt_image_url;
  const canShowAlt = Boolean(altUrl);
  const showingAlt = showAlt && Boolean(altUrl);
  const previewImage = showingAlt ? altUrl : mainUrl;
  const previewBelow = showingAlt ? altContentBelow : contentBelow;
  const previewLine = showingAlt ? altContentLine : contentLine;
  const shownDims = showingAlt ? altDims : mainDims;
  const previewRatio = shownDims ? shownDims.height / shownDims.width : undefined;

  const tooHeavy = (mainFile?.size ?? 0) > BANNER_MAX_BYTES || (altFile?.size ?? 0) > BANNER_MAX_BYTES;

  const handleSubmit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (pending || tooHeavy) return;
    const formData = new FormData(event.currentTarget);
    formData.set("slot", slot);
    formData.set("show_alt", showAlt && canShowAlt ? "true" : "false");
    formData.set("content_below", contentBelow && mainUrl ? "true" : "false");
    formData.set("alt_content_below", altContentBelow && altUrl ? "true" : "false");
    formData.set("content_line", String(mainUrl ? contentLine : BANNER_CONTENT_LINE_DEFAULT));
    formData.set("alt_content_line", String(altUrl ? altContentLine : BANNER_CONTENT_LINE_DEFAULT));
    setError(null);
    setNotice(null);
    startTransition(async () => {
      try {
        const result = await saveBanner(formData);
        if (!result.ok) {
          setError(result.error);
          return;
        }
        setSaved(result.banner);
        setTitle(result.banner.title ?? "");
        setSubtitle(result.banner.subtitle ?? "");
        setShowAlt(result.banner.show_alt);
        setContentBelow(result.banner.content_below);
        setAltContentBelow(result.banner.alt_content_below);
        setContentLine(Number(result.banner.content_line));
        setAltContentLine(Number(result.banner.alt_content_line));
        setTitleColor(result.banner.title_color);
        setSubtitleColor(result.banner.subtitle_color);
        setMainPreview(null);
        setAltPreview(null);
        setMainFile(null);
        setAltFile(null);
        setResetKey((k) => k + 1);
        setNotice("Guardado.");
      } catch {
        setError("No se pudo guardar. Intenta de nuevo.");
      }
    });
  };

  const handleRemove = (which: "main" | "alt") => {
    setConfirmRemove(null);
    setError(null);
    setNotice(null);
    setRemoving(which);
    startTransition(async () => {
      try {
        const result = await removeBannerImage(slot, which);
        if (!result.ok) {
          setError(result.error);
          return;
        }
        setSaved(result.banner);
        if (which === "alt") setShowAlt(false);
        if (which === "main") {
          setContentBelow(false);
          setContentLine(BANNER_CONTENT_LINE_DEFAULT);
        } else {
          setAltContentBelow(false);
          setAltContentLine(BANNER_CONTENT_LINE_DEFAULT);
        }
        setNotice(which === "main" ? "Imagen quitada." : "Imagen especial quitada.");
      } catch {
        setError("No se pudo quitar la imagen. Intenta de nuevo.");
      } finally {
        setRemoving(null);
      }
    });
  };

  // La vista previa: el mismo banner que ven los jugadores, con una caja de contenido de ejemplo.
  const renderPreview = () => (
    <Banner
      title={title || null}
      subtitle={subtitle || null}
      imageUrl={previewImage}
      heading={label}
      titleColor={titleColor}
      subtitleColor={subtitleColor}
      contentBelow={previewBelow}
      contentLine={previewLine}
      minRatio={previewRatio}
      asDiv
    >
      <div className="px-[4cqw] pb-[4cqw] pt-[3cqw]">
        <div className="flex h-[16cqw] min-h-14 items-center justify-center rounded-lg border border-line bg-surface text-xs font-semibold text-muted">
          Contenido de {label}
        </div>
      </div>
    </Banner>
  );

  return (
    <section aria-label={`Banner de ${label}`} className="flex flex-col gap-5 rounded-lg border border-line bg-surface p-4">
      <h2 className="text-xl">{label}</h2>

      <form onSubmit={handleSubmit} className="flex flex-col gap-5">
        <div className="grid gap-4 min-[640px]:grid-cols-2">
          <label className="flex flex-col gap-1">
            <span className="text-sm font-semibold text-fg">Título</span>
            <input
              type="text"
              name="title"
              value={title}
              onChange={(e) => setTitle(e.target.value)}
              maxLength={BANNER_TITLE_MAX}
              className={inputClass}
              placeholder={label}
              disabled={pending}
            />
            <span className="text-xs text-muted">
              {title.length}/{BANNER_TITLE_MAX}. Va en mayúsculas sobre la imagen; mejor corto. Si lo dejas vacío, con
              imagen el banner muestra solo la imagen, y sin imagen el encabezado dice «{label}».
            </span>
          </label>
          <label className="flex flex-col gap-1">
            <span className="text-sm font-semibold text-fg">Subtítulo</span>
            <input
              type="text"
              name="subtitle"
              value={subtitle}
              onChange={(e) => setSubtitle(e.target.value)}
              maxLength={BANNER_SUBTITLE_MAX}
              className={inputClass}
              disabled={pending}
            />
            <span className="text-xs text-muted">{subtitle.length}/{BANNER_SUBTITLE_MAX}. Opcional.</span>
          </label>
        </div>

        <div className="grid gap-4 min-[640px]:grid-cols-2">
          <ColorField label="Color del título" name="title_color" defaultValue={saved.title_color} onChange={setTitleColor} />
          <ColorField label="Color del subtítulo" name="subtitle_color" defaultValue={saved.subtitle_color} onChange={setSubtitleColor} />
          <p className="text-xs text-muted min-[640px]:col-span-2">
            Blanco (#FFFFFF) es el de siempre. Los colores van sobre una franja oscura abajo de la imagen; mira la vista
            previa para comprobar que se lean.
          </p>
        </div>

        <div className="grid gap-6 min-[640px]:grid-cols-2">
          <BannerImageField
            label="Imagen"
            name="image"
            savedUrl={saved.image_url}
            onChange={(file, url) => {
              setMainFile(file);
              setMainPreview(url);
            }}
            onRemove={() => setConfirmRemove("main")}
            removing={removing === "main"}
            disabled={pending}
            hint={MAIN_HINT}
            resetKey={resetKey}
            onDims={setMainDims}
            contentBelow={contentBelow}
            onContentBelowChange={setContentBelow}
            contentLine={contentLine}
            onContentLineChange={setContentLine}
          />
          <BannerImageField
            label="Imagen especial"
            name="alt_image"
            savedUrl={saved.alt_image_url}
            onChange={(file, url) => {
              setAltFile(file);
              setAltPreview(url);
              if (!url && !saved.alt_image_url) setShowAlt(false);
            }}
            onRemove={() => setConfirmRemove("alt")}
            removing={removing === "alt"}
            disabled={pending}
            hint={ALT_HINT}
            resetKey={resetKey}
            onDims={setAltDims}
            contentBelow={altContentBelow}
            onContentBelowChange={setAltContentBelow}
            contentLine={altContentLine}
            onContentLineChange={setAltContentLine}
          />
        </div>

        <label className={`flex items-start gap-3 ${canShowAlt ? "" : "opacity-60"}`}>
          <input
            type="checkbox"
            role="switch"
            checked={showAlt && canShowAlt}
            onChange={(e) => setShowAlt(e.target.checked)}
            disabled={!canShowAlt || pending}
            className="mt-1 h-5 w-5 accent-accent"
          />
          <span className="flex flex-col">
            <span className="text-sm font-semibold text-fg">Mostrar imagen especial</span>
            <span className="text-xs text-muted">
              {canShowAlt
                ? "Mientras esté encendido, los jugadores ven la imagen especial en lugar de la normal."
                : "Sube primero la imagen especial para poder encenderlo."}
            </span>
          </span>
        </label>

        <div className="flex flex-col gap-2">
          <h3 className="text-sm font-bold text-fg">Vista previa</h3>
          <p className="text-xs text-muted">Así se ve con lo que hay escrito y elegido ahora, aunque todavía no lo hayas guardado.</p>
          <div className="grid gap-4 min-[900px]:grid-cols-[minmax(0,375px)_minmax(0,1fr)]">
            <figure className="flex flex-col gap-1">
              <figcaption className="text-xs font-semibold text-muted">Celular (375 px)</figcaption>
              <div className="w-full max-w-[375px] overflow-hidden rounded-xl border border-line bg-page">
                {renderPreview()}
              </div>
            </figure>
            <figure className="flex flex-col gap-1">
              <figcaption className="text-xs font-semibold text-muted">Escritorio (de lado a lado)</figcaption>
              <div className="w-full overflow-hidden rounded-xl border border-line bg-page">
                {renderPreview()}
              </div>
            </figure>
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
        <div>
          <button type="submit" disabled={pending || tooHeavy} className={primaryButton}>
            {pending && !removing ? "Guardando…" : "Guardar"}
          </button>
        </div>
      </form>

      {confirmRemove && (
        <ConfirmDialog
          message={`¿Quitar ${confirmRemove === "main" ? "la imagen" : "la imagen especial"} de ${label}? Se borra el archivo y el banner queda sin ${confirmRemove === "main" ? "imagen" : "imagen especial"}.`}
          confirmLabel="Quitar imagen"
          destructive
          onConfirm={() => handleRemove(confirmRemove)}
          onCancel={() => setConfirmRemove(null)}
        />
      )}
    </section>
  );
}
