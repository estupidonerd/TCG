"use client";

import { useRef, useState, useTransition } from "react";
import { downloadTextFile } from "@/lib/utils/download-file";
import type { ImportReview } from "@/lib/podcast/types";

type Props = {
  // Texto de la pestaña.
  intro: string;
  rules: string[];
  // Plantilla: solo el encabezado en el archivo; la fila de ejemplo se ve aquí.
  templateName: string;
  headers: string[];
  example: string[];
  review: (text: string) => Promise<ImportReview>;
  apply: (text: string) => Promise<ImportReview>;
};

const primaryButton =
  "min-h-11 rounded bg-primary px-4 py-2 text-sm font-semibold text-on-primary-soft transition-opacity hover:opacity-90 disabled:cursor-not-allowed disabled:opacity-50";
const secondaryButton =
  "min-h-11 rounded border border-line-strong bg-surface px-4 py-2 text-sm font-semibold text-fg transition-colors hover:border-accent hover:text-accent disabled:cursor-not-allowed disabled:opacity-50";

const SHOWN_ERRORS = 100;

// Elegir un archivo -> vista previa (no se guarda nada) -> confirmar. Aplicar
// vuelve a leer el mismo texto, así que lo que se guarda es lo que se revisó.
export function ImportPanel({ intro, rules, templateName, headers, example, review, apply }: Props) {
  const [fileName, setFileName] = useState<string | null>(null);
  const [text, setText] = useState<string | null>(null);
  const [result, setResult] = useState<ImportReview | null>(null);
  const [pending, startTransition] = useTransition();
  const [busy, setBusy] = useState<"review" | "apply" | null>(null);
  const [showAllErrors, setShowAllErrors] = useState(false);
  const inputRef = useRef<HTMLInputElement>(null);

  const reset = () => {
    setFileName(null);
    setText(null);
    setResult(null);
    setShowAllErrors(false);
    if (inputRef.current) inputRef.current.value = "";
  };

  const handleFile = async (file: File | undefined) => {
    setResult(null);
    setShowAllErrors(false);
    if (!file) {
      setFileName(null);
      setText(null);
      return;
    }
    setFileName(file.name);
    const content = await file.text();
    setText(content);
    setBusy("review");
    startTransition(async () => {
      try {
        setResult(await review(content));
      } catch {
        setResult({ ok: false, error: "No se pudo revisar el archivo. Intenta de nuevo." });
      } finally {
        setBusy(null);
      }
    });
  };

  const handleApply = () => {
    if (text === null || pending) return;
    setBusy("apply");
    startTransition(async () => {
      try {
        setResult(await apply(text));
      } catch {
        setResult({ ok: false, error: "No se pudo guardar. Intenta de nuevo." });
      } finally {
        setBusy(null);
      }
    });
  };

  const done = result?.ok && result.applied;
  const errors = result?.ok ? result.errors : [];
  const warnings = result?.ok ? result.warnings : [];

  return (
    <div className="flex flex-col gap-6">
      <section className="flex flex-col gap-3 rounded-lg border border-line bg-surface p-4">
        <p className="text-sm text-fg">{intro}</p>
        <ul className="flex list-disc flex-col gap-1 pl-5 text-sm text-muted">
          {rules.map((rule) => (
            <li key={rule}>{rule}</li>
          ))}
        </ul>

        <div className="flex flex-col gap-1">
          <p className="text-xs font-semibold text-fg">Así se ve una fila (en la plantilla solo viene el encabezado):</p>
          <div className="overflow-x-auto rounded border border-line">
            <table className="min-w-full text-left text-xs">
              <thead className="bg-page text-muted">
                <tr>
                  {headers.map((h) => (
                    <th key={h} className="whitespace-nowrap px-2 py-1 font-semibold">
                      {h}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody>
                <tr>
                  {example.map((cell, i) => (
                    <td key={i} className="whitespace-nowrap px-2 py-1 text-fg">
                      {cell}
                    </td>
                  ))}
                </tr>
              </tbody>
            </table>
          </div>
        </div>

        <div>
          <button
            type="button"
            onClick={() => downloadTextFile(templateName, `﻿${headers.join(",")}\r\n`)}
            className={secondaryButton}
          >
            Descargar plantilla
          </button>
        </div>
      </section>

      {!done && (
        <section className="flex flex-col gap-3">
          <label className="flex flex-col gap-1">
            <span className="text-sm font-semibold text-fg">Archivo CSV</span>
            <input
              ref={inputRef}
              type="file"
              accept=".csv,text/csv,text/plain"
              onChange={(e) => void handleFile(e.target.files?.[0])}
              disabled={pending}
              className="text-sm text-fg file:mr-2 file:min-h-10 file:rounded file:border-0 file:bg-accent file:px-3 file:py-1.5 file:text-sm file:font-semibold file:text-on-primary"
            />
            <span className="text-xs text-muted">
              Nada se guarda hasta que revises la vista previa y confirmes.
            </span>
          </label>
          {busy === "review" && (
            <p role="status" className="text-sm text-muted">
              Revisando {fileName}…
            </p>
          )}
        </section>
      )}

      {result && !result.ok && (
        <p role="alert" className="rounded border border-danger/40 bg-danger/10 px-3 py-2 text-sm text-danger">
          {result.error}
        </p>
      )}

      {result?.ok && (
        <section
          aria-label={done ? "Resultado de la importación" : "Vista previa"}
          className={`flex flex-col gap-4 rounded-lg border p-4 ${done ? "border-accent/40 bg-accent/10" : "border-line bg-surface"}`}
        >
          <h2 className="text-lg">{done ? "Listo, se guardó" : "Vista previa (todavía no se guardó nada)"}</h2>
          <p className="text-sm text-muted">
            {fileName ? `${fileName}: ` : ""}
            {result.rowCount.toLocaleString("es-CO")} {result.rowCount === 1 ? "fila" : "filas"} con datos.
          </p>

          <dl className="grid grid-cols-2 gap-2 min-[640px]:grid-cols-4">
            {result.summary.map((item) => (
              <div key={item.label} className="flex flex-col gap-1 rounded border border-line bg-surface px-3 py-2">
                <dt className="order-2 text-xs leading-tight text-muted">{item.label}</dt>
                <dd
                  className={`order-1 text-2xl font-black ${
                    item.tone === "bad" && item.value > 0 ? "text-danger" : "text-fg"
                  }`}
                >
                  {item.value.toLocaleString("es-CO")}
                </dd>
              </div>
            ))}
          </dl>

          {result.note && <p className="text-sm text-fg">{result.note}</p>}
          {result.ignoredColumns.length > 0 && (
            <p className="text-sm text-muted">
              Estas columnas no se reconocen y se ignoran: {result.ignoredColumns.map((c) => `«${c}»`).join(", ")}.
            </p>
          )}

          {warnings.length > 0 && (
            <div className="flex flex-col gap-2">
              <h3 className="text-sm font-bold text-fg">
                Advertencias ({new Set(warnings.map((w) => w.row)).size}{" "}
                {new Set(warnings.map((w) => w.row)).size === 1 ? "fila" : "filas"}) — se guardan igual, pero revísalas
              </h3>
              <ul className="flex max-h-60 flex-col gap-1 overflow-y-auto rounded border border-highlight/60 bg-highlight/20 p-2 text-sm">
                {warnings.map((w, i) => (
                  <li key={`${w.row}-${i}`} className="flex gap-2">
                    <span className="shrink-0 font-bold text-fg">Fila {w.row}</span>
                    <span className="text-fg">{w.message}</span>
                  </li>
                ))}
              </ul>
            </div>
          )}

          {errors.length > 0 && (
            <div className="flex flex-col gap-2">
              <h3 className="text-sm font-bold text-danger">
                Errores ({new Set(errors.map((e) => e.row)).size}{" "}
                {new Set(errors.map((e) => e.row)).size === 1 ? "fila" : "filas"}) — esas filas no se guardan
              </h3>
              <ul className="flex max-h-72 flex-col gap-1 overflow-y-auto rounded border border-danger/30 bg-danger/5 p-2 text-sm">
                {(showAllErrors ? errors : errors.slice(0, SHOWN_ERRORS)).map((e, i) => (
                  <li key={`${e.row}-${i}`} className="flex gap-2">
                    <span className="shrink-0 font-bold text-danger">Fila {e.row}</span>
                    <span className="text-fg">{e.message}</span>
                  </li>
                ))}
              </ul>
              {errors.length > SHOWN_ERRORS && !showAllErrors && (
                <button type="button" onClick={() => setShowAllErrors(true)} className="self-start text-sm font-semibold text-accent underline">
                  Ver los {errors.length.toLocaleString("es-CO")} errores
                </button>
              )}
              <p className="text-xs text-muted">
                Arregla el archivo y súbelo otra vez si quieres incluirlas. Para contarlas igual que una hoja de
                cálculo, la fila 1 es el encabezado.
              </p>
            </div>
          )}

          {!done && (
            <div className="flex flex-wrap items-center gap-3">
              <button type="button" onClick={handleApply} disabled={pending || result.writable === 0} className={primaryButton}>
                {busy === "apply"
                  ? "Guardando…"
                  : result.writable === 0
                    ? "No hay nada para guardar"
                    : `Aplicar ${result.writable.toLocaleString("es-CO")} ${result.writable === 1 ? "fila" : "filas"}`}
              </button>
              <button type="button" onClick={reset} disabled={pending} className={secondaryButton}>
                Cancelar
              </button>
              {errors.length > 0 && result.writable > 0 && (
                <span className="text-xs text-muted">Las filas con error se omiten; las demás se guardan juntas.</span>
              )}
            </div>
          )}

          {done && (
            <div>
              <button type="button" onClick={reset} className={secondaryButton}>
                Importar otro archivo
              </button>
            </div>
          )}
        </section>
      )}
    </div>
  );
}
