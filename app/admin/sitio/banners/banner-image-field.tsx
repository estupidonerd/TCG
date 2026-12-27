"use client";

import { useEffect, useRef, useState } from "react";
import {
  BANNER_ALLOWED_MIME,
  BANNER_CONTENT_LINE_DEFAULT,
  BANNER_CONTENT_LINE_MAX,
  BANNER_CONTENT_LINE_MIN,
  BANNER_CONTENT_LINE_STEP,
  BANNER_MAX_BYTES,
  BANNER_RECOMMENDED_WIDTH,
  contentLinePx,
  formatContentLine,
  imageEndLine,
} from "@/lib/challenges/types";
import { formatKb, weightWarning } from "@/lib/splash/types";

type Props = {
  label: string;
  // Nombre del campo en el formulario (image o alt_image).
  name: string;
  // Imagen ya guardada, si hay.
  savedUrl: string | null;
  // Avisa al formulario del archivo elegido y de su dirección local (para la
  // vista previa). null = no hay archivo nuevo.
  onChange: (file: File | null, localUrl: string | null) => void;
  onRemove: () => void;
  removing: boolean;
  disabled: boolean;
  hint: string;
  // Cambia al guardar para limpiar el campo de archivo.
  resetKey: number;
  // Avisa del tamaño real de la imagen que se ve (null si no hay o no se pudo leer).
  onDims?: (dims: Dims | null) => void;
  // Casilla «Contenido debajo de la imagen»: nombre del campo y estado (la guarda el padre).
  contentBelow: boolean;
  onContentBelowChange: (value: boolean) => void;
  // Deslizador «Dónde empieza el contenido (16:N)», de la misma imagen.
  contentLine: number;
  onContentLineChange: (value: number) => void;
};

export type Dims = { width: number; height: number };

const smallButton =
  "min-h-9 rounded border border-line-strong bg-surface px-3 text-xs font-semibold text-fg transition-colors hover:border-accent hover:text-accent disabled:cursor-not-allowed disabled:opacity-50";

// Una imagen del banner: vista previa, campo de archivo, avisos de peso y
// de proporción (solo avisan, nunca rechazan) y «Quitar imagen».
export function BannerImageField({
  label,
  name,
  savedUrl,
  onChange,
  onRemove,
  removing,
  disabled,
  hint,
  resetKey,
  onDims,
  contentBelow,
  onContentBelowChange,
  contentLine,
  onContentLineChange,
}: Props) {
  const inputRef = useRef<HTMLInputElement>(null);
  const [file, setFile] = useState<File | null>(null);
  const [localUrl, setLocalUrl] = useState<string | null>(null);
  const [dims, setDims] = useState<Dims | null>(null);

  const shownUrl = localUrl ?? savedUrl;

  // Después de guardar: el archivo elegido ya se subió.
  useEffect(() => {
    setFile(null);
    setLocalUrl(null);
    if (inputRef.current) inputRef.current.value = "";
  }, [resetKey]);

  useEffect(() => {
    return () => {
      if (localUrl) URL.revokeObjectURL(localUrl);
    };
  }, [localUrl]);

  // Tamaño real de la imagen que se ve (la nueva o la guardada).
  useEffect(() => {
    if (!shownUrl) {
      setDims(null);
      onDims?.(null);
      return;
    }
    let cancelled = false;
    const img = new window.Image();
    img.onload = () => {
      if (cancelled) return;
      const next = { width: img.naturalWidth, height: img.naturalHeight };
      setDims(next);
      onDims?.(next);
    };
    img.onerror = () => {
      if (cancelled) return;
      setDims(null);
      onDims?.(null);
    };
    img.src = shownUrl;
    return () => {
      cancelled = true;
    };
    // onDims viene del padre y cambia en cada render; solo importa cuando cambia la imagen.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [shownUrl]);

  const handleChange = (event: React.ChangeEvent<HTMLInputElement>) => {
    const next = event.target.files?.[0] ?? null;
    const url = next ? URL.createObjectURL(next) : null;
    setFile(next);
    setLocalUrl(url);
    onChange(next, url);
  };

  const discard = () => {
    setFile(null);
    setLocalUrl(null);
    if (inputRef.current) inputRef.current.value = "";
    onChange(null, null);
  };

  const heavy = file ? file.size > BANNER_MAX_BYTES : false;
  const wrongType = file ? !(BANNER_ALLOWED_MIME as readonly string[]).includes(file.type) : false;
  const weight = file && !heavy ? weightWarning(file.size) : null;
  // Más angosta que lo recomendado: se agranda para llegar al ancho de la pantalla.
  const narrow = dims !== null && dims.width < BANNER_RECOMMENDED_WIDTH;
  // La línea no cuenta sin imagen ni con el contenido debajo.
  const lineOff = !shownUrl || contentBelow;
  const shownLine = shownUrl ? contentLine : BANNER_CONTENT_LINE_DEFAULT;

  return (
    <div className="flex flex-col gap-2">
      <span className="text-sm font-semibold text-fg">{label}</span>

      <div className="flex max-h-48 w-full max-w-sm items-center justify-center overflow-hidden rounded-lg border border-line bg-page">
        {shownUrl ? (
          // eslint-disable-next-line @next/next/no-img-element -- vista previa de una imagen pública o de un archivo local recién elegido
          <img src={shownUrl} alt="" className="h-auto max-h-48 w-full object-contain" />
        ) : (
          <span className="flex h-20 items-center justify-center px-2 text-center text-xs text-muted">Sin imagen</span>
        )}
      </div>

      <input
        ref={inputRef}
        type="file"
        name={name}
        accept="image/png,image/jpeg,image/webp"
        onChange={handleChange}
        disabled={disabled}
        aria-label={label}
        className="text-sm text-fg file:mr-2 file:min-h-10 file:rounded file:border-0 file:bg-accent file:px-3 file:py-1.5 file:text-sm file:font-semibold file:text-on-primary"
      />
      <p className="text-xs text-muted">{hint}</p>

      {file && (
        <p className="text-xs text-fg">
          Elegiste <strong>{file.name}</strong> ({formatKb(file.size)}). Se sube al presionar «Guardar».
        </p>
      )}
      {wrongType && <p role="alert" className="text-xs font-semibold text-danger">Tiene que ser WebP, JPG o PNG.</p>}
      {heavy && (
        <p role="alert" className="text-xs font-semibold text-danger">
          Pesa {formatKb(file!.size)} y el máximo es 1 MB. Comprímela o conviértela a WebP.
        </p>
      )}
      {weight && <p className="text-xs font-semibold text-fg">{weight}.</p>}
      {narrow && dims && (
        <p className="text-xs font-semibold text-fg">
          Esta imagen mide {dims.width} × {dims.height}. Se agranda para llegar al ancho de la pantalla y se verá más
          suave; lo mejor es {BANNER_RECOMMENDED_WIDTH} px de ancho.
        </p>
      )}
      {!narrow && dims && (
        <p className="text-xs text-muted">
          Mide {dims.width} × {dims.height}.
        </p>
      )}

      <label className={`flex items-start gap-2 ${shownUrl ? "" : "opacity-60"}`}>
        <input
          type="checkbox"
          checked={shownUrl ? contentBelow : false}
          onChange={(e) => onContentBelowChange(e.target.checked)}
          disabled={disabled || !shownUrl}
          className="mt-0.5 h-4 w-4 accent-accent"
        />
        <span className="flex flex-col">
          <span className="text-sm font-semibold text-fg">Contenido debajo de la imagen (sin superponerse)</span>
          <span className="text-xs text-muted">
            Desactivado: el contenido empieza en la línea que elijas abajo (16:4 por defecto) y, si tu imagen es más
            alta, se pone encima de ella.
            Activado: el contenido va debajo, cuando la imagen termina, sea cual sea su proporción.
          </span>
        </span>
      </label>

      <div className={`flex flex-col gap-1 ${lineOff ? "opacity-60" : ""}`}>
        <label className="flex flex-col gap-1">
          <span className="flex flex-wrap items-baseline justify-between gap-x-3">
            <span className="text-sm font-semibold text-fg">Dónde empieza el contenido (16:N)</span>
            <span className="text-sm font-bold tabular-nums text-fg">
              16:{formatContentLine(shownLine)} · {contentLinePx(shownLine)} px a {BANNER_RECOMMENDED_WIDTH}
            </span>
          </span>
          <input
            type="range"
            min={BANNER_CONTENT_LINE_MIN}
            max={BANNER_CONTENT_LINE_MAX}
            step={BANNER_CONTENT_LINE_STEP}
            value={shownLine}
            onChange={(e) => onContentLineChange(Number(e.target.value))}
            disabled={disabled || lineOff}
            aria-valuetext={`16:${formatContentLine(shownLine)}`}
            className="h-11 w-full accent-accent disabled:cursor-not-allowed"
          />
        </label>
        {shownUrl && dims && !contentBelow && (
          <span className="text-xs font-semibold text-fg">
            Tu imagen termina en 16:{formatContentLine(imageEndLine(dims))}; por encima de eso no cambia nada.
          </span>
        )}
        <span className="text-xs text-muted">
          {!shownUrl
            ? "Sube una imagen para poder moverlo."
            : contentBelow
              ? "No cuenta mientras el contenido vaya debajo de la imagen."
              : "Por debajo de 16:4, si el título no cabe, la línea se detiene en su borde."}
        </span>
        <div>
          <button
            type="button"
            onClick={() => onContentLineChange(BANNER_CONTENT_LINE_DEFAULT)}
            disabled={disabled || lineOff || contentLine === BANNER_CONTENT_LINE_DEFAULT}
            className={smallButton}
          >
            Volver a 16:4
          </button>
        </div>
      </div>

      <div className="flex flex-wrap gap-2">
        {file && (
          <button type="button" onClick={discard} disabled={disabled} className={smallButton}>
            Descartar elección
          </button>
        )}
        {savedUrl && (
          <button type="button" onClick={onRemove} disabled={disabled || removing} className={smallButton}>
            {removing ? "Quitando…" : "Quitar imagen"}
          </button>
        )}
      </div>
    </div>
  );
}
