"use client";

import { useRef, useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { fieldInputClass } from "@/components/admin/form-field";
import { ErrorMessage } from "@/components/admin/submit-button";
import type { CsvPreview, Overview } from "@/lib/patreon/admin";
import { tierLabel } from "@/lib/patreon/shared";
import { primaryButton, secondaryButton } from "../sobres-automaticos/fields";
import { applyCsv, previewCsv } from "./actions";

type Review = { preview: CsvPreview; noEmail: number; discarded: number; formerFree: number; rows: number };

const dateText = (iso: string) =>
  new Intl.DateTimeFormat("es-CO", { day: "numeric", month: "long", year: "numeric", timeZone: "America/Bogota" }).format(new Date(iso));

export function CsvImport({ lastImport }: { lastImport: Overview["last_import"] }) {
  const router = useRouter();
  const fileInput = useRef<HTMLInputElement>(null);
  const [file, setFile] = useState<File | null>(null);
  const [review, setReview] = useState<Review | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();

  const send = (apply: boolean) => {
    if (!file) return setError("Elige el archivo CSV que exporta Patreon.");
    setError(null);
    setNotice(null);
    const form = new FormData();
    form.set("file", file);
    startTransition(async () => {
      const result = await (apply ? applyCsv(form) : previewCsv(form));
      if (!result.ok) return setError(result.error);
      if (!apply) return setReview(result);
      setReview(null);
      setFile(null);
      if (fileInput.current) fileInput.current.value = "";
      setNotice("Importación aplicada.");
      router.refresh();
    });
  };

  return (
    <section aria-label="Importar el CSV de Patreon" className="flex flex-col gap-3">
      <h2 className="text-lg">Importar el CSV de Patreon</h2>
      <p className="max-w-2xl text-xs text-marca-noche/60">
        Súbelo antes del último día del mes: el reparto usa el nivel que cada quien tenga ese día. Solo se leen nombre, correo,
        Discord, estado, nivel, monto y moneda; las direcciones y teléfonos no se guardan.
      </p>
      <p className="text-sm">
        {lastImport ? `Última importación: ${dateText(lastImport.created_at)}.` : "Todavía no has subido ningún CSV."}
      </p>
      <div className="flex flex-wrap gap-2">
        <div className="w-full max-w-sm">
          <input
            ref={fileInput}
            type="file"
            accept=".csv,text/csv"
            aria-label="Archivo CSV"
            onChange={(e) => {
              setFile(e.target.files?.[0] ?? null);
              setReview(null);
              setError(null);
            }}
            className={fieldInputClass}
          />
        </div>
        <button type="button" onClick={() => send(false)} disabled={pending || !file} className={secondaryButton}>
          {pending && !review ? "Leyendo…" : "Ver vista previa"}
        </button>
      </div>
      <ErrorMessage message={error} />
      {notice && (
        <p role="status" className="rounded border border-marca-violeta/40 bg-marca-violeta/10 px-3 py-2 text-sm">
          {notice}
        </p>
      )}

      {review && (
        <div aria-live="polite" className="flex flex-col gap-3 rounded-lg border border-marca-noche/15 bg-white p-4">
          <h3 className="text-base font-bold">Vista previa (todavía no se guardó nada)</h3>
          <ul className="text-sm">
            <li>
              Se mantienen: <b>{review.preview.kept}</b>
            </li>
            <li>
              Solicitudes pendientes que se resuelven: <b>{review.preview.requests_resolved}</b>
              {review.preview.conflicts > 0 && <b> ({review.preview.conflicts} quedan en conflicto)</b>}
            </li>
            <li>
              Filas leídas: <b>{review.rows}</b> · que no se guardan (anteriores, rechazadas, fraude): <b>{review.discarded}</b>
            </li>
            <li>
              Anteriores que hoy son miembros gratis: <b>{review.formerFree}</b>
              {review.formerFree > 0 && " (cada uno recibe la medalla Patreon si se verifica)"}
            </li>
            <li>
              Sin correo, no se pueden emparejar: <b>{review.noEmail}</b>
            </li>
            <li>
              Sin nivel efectivo (van a «Por resolver»): <b>{review.preview.without_tier}</b>
            </li>
          </ul>
          <Changes title="Entran" list={review.preview.entering} />
          <Changes title="Suben de nivel" list={review.preview.up} />
          <Changes title="Bajan de nivel" list={review.preview.down} />
          <Changes title="Pierden el nivel" list={review.preview.leaving} />
          <div className="flex gap-3">
            <button type="button" onClick={() => send(true)} disabled={pending} className={primaryButton}>
              {pending ? "Aplicando…" : "Confirmar e importar"}
            </button>
            <button type="button" onClick={() => setReview(null)} disabled={pending} className={secondaryButton}>
              Cancelar
            </button>
          </div>
        </div>
      )}
    </section>
  );
}

function Changes({ title, list }: { title: string; list: CsvPreview["entering"] }) {
  return (
    <div className="text-sm">
      <p>
        {title}: <b>{list.length}</b>
      </p>
      {list.length > 0 && (
        <ul className="max-h-40 overflow-auto rounded border border-marca-noche/10 px-3 py-1 text-xs">
          {list.map((c, i) => (
            <li key={`${c.code}-${i}`}>
              {c.name} ({c.code}): {tierLabel(c.from)} → {tierLabel(c.to)}
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
