"use client";

import { useState, type ChangeEvent } from "react";
import { inspectImage } from "@/lib/cosmetics/browser-check";
import { FILE_HINTS, FILE_LABELS, FILE_MIME, type CosmeticFileKind } from "@/lib/cosmetics/standards";
import { dimensionsError, mimeError, sizeError } from "@/lib/cosmetics/validate";
import { OPAQUE_CENTER_WARNING } from "@/lib/cosmetics/window-check";

// Un archivo de un cosmético (cover, mat o dorso) en un formulario del admin: lo elige, lo revisa al instante (formato,
// peso y medidas exactas; en un cover, además, avisa si el centro no es transparente) y deja quitarlo.
export type PickedFile = {
  file: File | null;
  // Una dirección local para ver el archivo recién elegido.
  previewUrl: string | null;
  // «Quitar archivo»: se borra el que ya estaba.
  removed: boolean;
  // Un error bloquea guardar; un aviso (el centro opaco) no.
  error: string | null;
  warning: string | null;
};

export const EMPTY_PICKED: PickedFile = { file: null, previewUrl: null, removed: false, error: null, warning: null };

// La dirección que se ve ahora: el archivo recién elegido, o el que ya estaba (salvo que se haya quitado).
export function currentUrl(existing: string | null, picked: PickedFile): string | null {
  return picked.previewUrl ?? (picked.removed ? null : existing);
}

// Pone en el formulario lo que haya que enviar de este archivo.
export function appendPicked(formData: FormData, name: CosmeticFileKind, picked: PickedFile) {
  if (picked.file && !picked.error) formData.set(name, picked.file);
  else if (picked.removed) formData.set(`remove_${name}`, "on");
}

export function CosmeticFileField({
  kind,
  existingUrl,
  value,
  onChange,
  canRemove,
  disabled = false,
  label,
}: {
  kind: CosmeticFileKind;
  existingUrl: string | null;
  value: PickedFile;
  onChange: (next: PickedFile) => void;
  // Falso cuando es el último archivo que le queda a una skin o un dorso.
  canRemove: boolean;
  disabled?: boolean;
  label?: string;
}) {
  const [inputKey, setInputKey] = useState(0);
  const shown = currentUrl(existingUrl, value);
  const title = label ?? FILE_LABELS[kind];

  async function onPick(event: ChangeEvent<HTMLInputElement>) {
    const file = event.target.files?.[0];
    if (!file) return;
    if (value.previewUrl) URL.revokeObjectURL(value.previewUrl);
    const early = mimeError(kind, file.type) ?? sizeError(file.size);
    if (early) {
      onChange({ ...EMPTY_PICKED, removed: value.removed, error: early });
      return;
    }
    const info = await inspectImage(file, kind === "cover");
    if (!info) {
      onChange({ ...EMPTY_PICKED, removed: value.removed, error: "No se pudo leer la imagen." });
      return;
    }
    const wrong = dimensionsError(kind, info.width, info.height);
    onChange({
      file: wrong ? null : file,
      previewUrl: wrong ? null : URL.createObjectURL(file),
      removed: false,
      error: wrong,
      warning: !wrong && info.centerTransparent === false ? OPAQUE_CENTER_WARNING : null,
    });
  }

  function remove() {
    if (value.previewUrl) URL.revokeObjectURL(value.previewUrl);
    onChange({ ...EMPTY_PICKED, removed: !!existingUrl });
    setInputKey((k) => k + 1);
  }

  const accept = FILE_MIME[kind].join(",");
  return (
    <div className="flex flex-col gap-2 rounded border border-line p-3">
      <span className="text-sm font-semibold text-fg">{title}</span>
      <p className="text-xs text-muted">{FILE_HINTS[kind]}</p>
      <div className="flex flex-wrap items-center gap-3">
        <div className="flex h-24 w-20 shrink-0 items-center justify-center overflow-hidden rounded border border-line bg-marca-noche/10">
          {shown ? (
            // eslint-disable-next-line @next/next/no-img-element -- imagen del bucket cosmetics o un archivo local recién elegido
            <img src={shown} alt="" className="h-full w-full object-contain" draggable={false} />
          ) : (
            <span className="px-1 text-center text-[10px] text-muted">Sin archivo</span>
          )}
        </div>
        <div className="flex min-w-0 flex-1 flex-col gap-2">
          <input
            key={inputKey}
            type="file"
            accept={accept}
            disabled={disabled}
            onChange={onPick}
            aria-label={`Archivo del ${title.toLowerCase()}`}
            className="text-sm text-fg file:mr-2 file:min-h-10 file:cursor-pointer file:rounded file:border-0 file:bg-accent file:px-3 file:py-1.5 file:text-sm file:font-semibold file:text-on-primary"
          />
          {shown && (
            <button
              type="button"
              onClick={remove}
              disabled={disabled || !canRemove}
              title={canRemove ? undefined : "Una skin necesita al menos el cover o el mat."}
              className="min-h-9 self-start rounded border border-line-strong bg-surface px-3 text-xs font-semibold text-fg transition-colors hover:border-accent hover:text-accent disabled:cursor-not-allowed disabled:opacity-50"
            >
              Quitar archivo
            </button>
          )}
        </div>
      </div>
      {value.error && (
        <p role="alert" className="rounded border border-danger/40 bg-danger/10 px-3 py-2 text-xs font-semibold text-danger">
          {value.error}
        </p>
      )}
      {value.warning && (
        <p role="status" className="rounded border border-highlight bg-highlight/10 px-3 py-2 text-xs font-semibold text-fg">
          {value.warning}
        </p>
      )}
    </div>
  );
}
