"use client";

import { ADMIN } from "@/lib/admin/routes";
import Link from "next/link";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { RARITIES, RARITY_LABELS, type BaseCardOption } from "@/lib/supabase/types";
import {
  BULK_MAX_FILES,
  UPLOAD_FAILED_MESSAGE,
  applyBaseCard,
  applyToAll,
  copyFromPrevious,
  effectiveSlug,
  findSlugProblems,
  newRow,
  numberFrom,
  rowToFormData,
  selectFiles,
  suggestVariantSlug,
  validateRow,
  type ApplyAllField,
  type BulkRow,
  type RowErrors,
} from "@/lib/cards/bulk-rows";
import { slugify } from "@/lib/utils/slugify";
import { readImageSize } from "@/lib/utils/image-size";
import { createCardFromRow, finishBulkUpload } from "../actions";
import { BulkRowView } from "./bulk-row";
import { COLUMNS_CLASS, GRID_MIN_WIDTH_CLASS, inputClass } from "./columns";

type Option = { id: string; name: string };

// Las acciones del servidor se pueden cambiar solo para probar la pantalla sin sesión de admin.
type Actions = {
  save: (formData: FormData) => Promise<unknown>;
  finish: () => Promise<void>;
};

type Summary = {
  created: number;
  failed: { n: number; name: string; error: string }[];
  stopped: boolean;
  remaining: number;
};

const HEADERS = [
  "Imagen", "Nombre", "Slug", "Expansión", "Rareza", "Género", "Rasgo", "Poder", "Puntaje", "Artista",
  "Fecha", "Orden", "Activa", "Fandom", "Secreta", "Es variante de", "",
];

export function BulkUpload({
  sets,
  genres,
  traits,
  baseCards,
  existingSlugs,
  actions = { save: createCardFromRow, finish: finishBulkUpload },
}: {
  sets: Option[];
  genres: Option[];
  traits: Option[];
  baseCards: BaseCardOption[];
  existingSlugs: string[];
  actions?: Actions;
}) {
  const [rows, setRows] = useState<BulkRow[]>([]);
  const [previews, setPreviews] = useState<Record<string, string>>({});
  const [widths, setWidths] = useState<Record<string, number>>({});
  const [notice, setNotice] = useState<string | null>(null);
  const [dragging, setDragging] = useState(false);
  const [phase, setPhase] = useState<"editing" | "confirming" | "saving">("editing");
  const [progress, setProgress] = useState<{ current: number; total: number } | null>(null);
  const [summary, setSummary] = useState<Summary | null>(null);
  const [applyOpen, setApplyOpen] = useState(false);

  const rowsRef = useRef<BulkRow[]>([]);
  rowsRef.current = rows;
  const previewsRef = useRef<Record<string, string>>({});
  previewsRef.current = previews;
  const counterRef = useRef(0);
  const runningRef = useRef(false);
  const stopRef = useRef(false);

  const existing = useMemo(() => new Set(existingSlugs), [existingSlugs]);

  // Los object URL de las miniaturas se liberan al salir.
  useEffect(() => {
    return () => {
      for (const url of Object.values(previewsRef.current)) URL.revokeObjectURL(url);
    };
  }, []);

  // Mientras se sube, avisa si intentan cerrar la pestaña.
  useEffect(() => {
    if (phase !== "saving") return;
    const handler = (event: BeforeUnloadEvent) => {
      event.preventDefault();
    };
    window.addEventListener("beforeunload", handler);
    return () => window.removeEventListener("beforeunload", handler);
  }, [phase]);

  const takenSlugs = useCallback(
    (exceptKey?: string) => {
      const taken = new Set(existing);
      for (const r of rowsRef.current) {
        if (r.key === exceptKey) continue;
        const s = effectiveSlug(r);
        if (s) taken.add(s);
      }
      return taken;
    },
    [existing],
  );

  const addFiles = (list: FileList | File[]) => {
    if (runningRef.current) return;
    const files = Array.from(list);
    if (files.length === 0) return;
    const sel = selectFiles(files, rowsRef.current.length);
    const parts: string[] = [];
    if (sel.overflow > 0) {
      parts.push(
        `Máximo ${BULK_MAX_FILES} cartas por tanda: se conservaron las primeras y ${sel.overflow} ${sel.overflow === 1 ? "archivo quedó fuera" : "archivos quedaron fuera"}.`,
      );
    }
    if (sel.wrongType.length > 0) {
      parts.push(`Solo PNG, JPEG o WebP. No se admitió: ${sel.wrongType.join(", ")}.`);
    }
    setNotice(parts.length > 0 ? parts.join(" ") : null);
    if (sel.accepted.length === 0) return;

    const added = sel.accepted.map((file) => {
      counterRef.current += 1;
      return newRow({
        key: crypto.randomUUID(),
        n: counterRef.current,
        cardId: crypto.randomUUID(),
        file,
      });
    });
    const urls: Record<string, string> = {};
    for (const row of added) urls[row.key] = URL.createObjectURL(row.file);
    setPreviews((p) => ({ ...p, ...urls }));
    setRows((r) => [...r, ...added]);
    for (const row of added) {
      void readImageSize(row.file).then((size) => {
        if (size) setWidths((w) => ({ ...w, [row.key]: size.width }));
      });
    }
  };

  const patchRow = useCallback((key: string, patch: Partial<BulkRow>) => {
    setRows((rs) => rs.map((r) => (r.key === key ? { ...r, ...patch, error: null } : r)));
  }, []);

  const onName = useCallback(
    (key: string, name: string) => {
      const row = rowsRef.current.find((r) => r.key === key);
      if (!row) return;
      const patch: Partial<BulkRow> = { name };
      if (!row.slugTouched) {
        patch.slug =
          row.is_variant && row.variant_of ? suggestVariantSlug(name, takenSlugs(key)) : slugify(name);
      }
      patchRow(key, patch);
    },
    [patchRow, takenSlugs],
  );

  const onPickBase = useCallback(
    (key: string, baseId: string) => {
      if (!baseId) {
        patchRow(key, { variant_of: "" });
        return;
      }
      const base = baseCards.find((c) => c.id === baseId);
      if (!base) return;
      const taken = takenSlugs(key);
      setRows((rs) => rs.map((r) => (r.key === key ? applyBaseCard(r, base, taken) : r)));
    },
    [baseCards, patchRow, takenSlugs],
  );

  const onCopyPrevious = useCallback((key: string) => {
    setRows((rs) => copyFromPrevious(rs, rs.findIndex((r) => r.key === key)));
  }, []);

  const removeRow = useCallback((key: string) => {
    const url = previewsRef.current[key];
    if (url) URL.revokeObjectURL(url);
    setPreviews((p) => {
      const { [key]: _gone, ...rest } = p;
      void _gone;
      return rest;
    });
    setRows((rs) => rs.filter((r) => r.key !== key));
  }, []);

  // Errores por fila: los de las reglas compartidas y los slugs repetidos.
  const errorsByKey = useMemo(() => {
    const problems = findSlugProblems(rows, existing);
    const map = new Map<string, RowErrors>();
    for (const row of rows) {
      const errors = validateRow(row);
      const slugProblem = problems.get(row.key);
      if (slugProblem && !errors.slug) errors.slug = slugProblem;
      map.set(row.key, errors);
    }
    return map;
  }, [rows, existing]);

  const invalidCount = useMemo(
    () => rows.filter((r) => Object.keys(errorsByKey.get(r.key) ?? {}).length > 0).length,
    [rows, errorsByKey],
  );
  const canSave = rows.length > 0 && invalidCount === 0 && phase === "editing";
  const activeCount = rows.filter((r) => r.is_active).length;
  const inactiveCount = rows.length - activeCount;

  const run = async () => {
    if (runningRef.current) return;
    runningRef.current = true;
    stopRef.current = false;
    setSummary(null);
    setPhase("saving");

    const queue = rowsRef.current.slice();
    let created = 0;
    const failed: Summary["failed"] = [];

    for (let i = 0; i < queue.length; i += 1) {
      if (stopRef.current) break;
      const row = queue[i];
      setProgress({ current: i + 1, total: queue.length });

      let result: { ok: boolean; error?: string } | null = null;
      try {
        result = (await actions.save(rowToFormData(row))) as typeof result;
      } catch {
        // Un 413, un corte de red o una respuesta que no es la esperada: no es un error de la carta.
        result = { ok: false, error: UPLOAD_FAILED_MESSAGE };
      }
      if (!result || typeof result !== "object" || typeof result.ok !== "boolean") {
        result = { ok: false, error: UPLOAD_FAILED_MESSAGE };
      }

      if (result.ok) {
        created += 1;
        removeRow(row.key);
      } else {
        const error = result.error || UPLOAD_FAILED_MESSAGE;
        failed.push({ n: row.n, name: row.name, error });
        setRows((rs) => rs.map((r) => (r.key === row.key ? { ...r, error } : r)));
      }
    }

    try {
      await actions.finish();
    } catch {
      // Revalidar el listado es solo para que se vea al entrar; no cambia lo creado.
    }
    const attempted = created + failed.length;
    setSummary({
      created,
      failed,
      stopped: stopRef.current,
      remaining: queue.length - attempted,
    });
    setProgress(null);
    setPhase("editing");
    runningRef.current = false;
  };

  const locked = phase === "saving";

  return (
    <div className="flex flex-col gap-4">
      <div
        onDragOver={(e) => {
          e.preventDefault();
          if (!locked) setDragging(true);
        }}
        onDragLeave={() => setDragging(false)}
        onDrop={(e) => {
          e.preventDefault();
          setDragging(false);
          addFiles(e.dataTransfer.files);
        }}
        className={`flex flex-col items-center gap-2 rounded-lg border-2 border-dashed p-6 text-center ${
          dragging ? "border-marca-violeta bg-marca-violeta/5" : "border-marca-noche/20"
        }`}
      >
        <p className="text-sm font-semibold text-marca-noche">
          {rows.length === 0
            ? "Arrastra aquí las imágenes de las cartas, o elígelas."
            : `Arrastra más imágenes o elígelas (${rows.length} de ${BULK_MAX_FILES}).`}
        </p>
        <p className="text-xs text-marca-noche/60">
          PNG, JPEG o WebP, hasta {BULK_MAX_FILES} por tanda. Se usan como imagen web; no hay archivo de
          impresión (se imprime con la imagen web).
        </p>
        <input
          type="file"
          multiple
          accept="image/png,image/jpeg,image/webp"
          disabled={locked}
          aria-label="Elegir imágenes de cartas"
          onChange={(e) => {
            addFiles(e.target.files ?? []);
            e.target.value = "";
          }}
          className="text-sm text-marca-noche file:mr-2 file:rounded file:border-0 file:bg-marca-violeta file:px-3 file:py-1.5 file:text-sm file:font-semibold file:text-white"
        />
      </div>

      {notice && (
        <p className="rounded border border-marca-rojo/40 bg-marca-rojo/10 px-3 py-2 text-sm text-marca-rojo" role="status">
          {notice}
        </p>
      )}

      {summary && <SummaryBox summary={summary} />}

      {rows.length > 0 && (
        <>
          <fieldset disabled={locked} className="flex min-w-0 flex-col gap-3 border-0 p-0">
            <button
              type="button"
              onClick={() => setApplyOpen((o) => !o)}
              aria-expanded={applyOpen}
              className="self-start text-sm font-semibold text-marca-violeta hover:underline lg:hidden"
            >
              {applyOpen ? "Ocultar «aplicar a todas»" : "Aplicar un valor a todas las filas"}
            </button>

            <div className="overflow-x-auto">
              <div className={`flex flex-col gap-2 ${GRID_MIN_WIDTH_CLASS}`}>
                <ApplyBar
                  open={applyOpen}
                  sets={sets}
                  genres={genres}
                  traits={traits}
                  onApply={(field, value) => setRows((rs) => applyToAll(rs, field, value as never))}
                  onNumber={(start) => setRows((rs) => numberFrom(rs, start))}
                />

                <div className={`hidden gap-2 px-3 text-xs font-bold uppercase tracking-wide text-marca-noche/60 lg:grid ${COLUMNS_CLASS}`}>
                  {HEADERS.map((h, i) => (
                    <span key={i}>{h}</span>
                  ))}
                </div>

                {rows.map((row, index) => (
                  <BulkRowView
                    key={row.key}
                    row={row}
                    index={index}
                    preview={previews[row.key] ?? null}
                    width={widths[row.key] ?? null}
                    errors={errorsByKey.get(row.key) ?? {}}
                    sets={sets}
                    genres={genres}
                    traits={traits}
                    baseCards={baseCards}
                    onChange={patchRow}
                    onName={onName}
                    onPickBase={onPickBase}
                    onCopyPrevious={onCopyPrevious}
                    onRemove={removeRow}
                  />
                ))}
              </div>
            </div>
          </fieldset>

          <div className="flex flex-col gap-3 rounded-lg border border-marca-noche/10 bg-white p-4">
            {phase === "saving" && progress ? (
              <div className="flex flex-wrap items-center gap-4" role="status" aria-live="polite">
                <p className="text-sm font-semibold text-marca-noche">
                  Subiendo {progress.current} de {progress.total}…
                </p>
                <div className="h-2 w-48 overflow-hidden rounded-full bg-marca-noche/10">
                  <div
                    className="h-full bg-marca-violeta transition-all"
                    style={{ width: `${(progress.current / progress.total) * 100}%` }}
                  />
                </div>
                <button
                  type="button"
                  onClick={() => {
                    stopRef.current = true;
                  }}
                  className="rounded border border-marca-rojo px-3 py-1.5 text-sm font-semibold text-marca-rojo hover:bg-marca-rojo/5"
                >
                  Detener
                </button>
                <span className="text-xs text-marca-noche/60">
                  «Detener» termina la carta en curso y deja las demás sin subir.
                </span>
              </div>
            ) : phase === "confirming" ? (
              <div className="flex flex-col gap-3" role="alertdialog" aria-label="Confirmar la subida">
                <p className="text-sm font-semibold text-marca-noche">
                  {inactiveCount === 0
                    ? `Se van a crear ${rows.length} ${rows.length === 1 ? "carta activa" : "cartas activas"}.`
                    : `Se van a crear ${rows.length} cartas: ${activeCount} ${activeCount === 1 ? "activa" : "activas"} y ${inactiveCount} ${inactiveCount === 1 ? "inactiva" : "inactivas"}.`}
                </p>
                <div className="flex gap-3">
                  <button
                    type="button"
                    onClick={() => void run()}
                    className="rounded bg-marca-rojo px-4 py-2 text-sm font-semibold text-marca-claro hover:opacity-90"
                  >
                    Crear {rows.length === 1 ? "la carta" : `las ${rows.length} cartas`}
                  </button>
                  <button
                    type="button"
                    onClick={() => setPhase("editing")}
                    className="text-sm text-marca-noche/60 hover:underline"
                  >
                    Cancelar
                  </button>
                </div>
              </div>
            ) : (
              <div className="flex flex-wrap items-center gap-4">
                <button
                  type="button"
                  disabled={!canSave}
                  onClick={() => setPhase("confirming")}
                  className="rounded bg-marca-rojo px-4 py-2 text-sm font-semibold text-marca-claro transition-opacity hover:opacity-90 disabled:cursor-not-allowed disabled:opacity-60"
                >
                  Guardar {rows.length} {rows.length === 1 ? "carta" : "cartas"}
                </button>
                <p className="text-sm text-marca-noche/70">
                  {invalidCount > 0
                    ? `Faltan datos o hay errores en ${invalidCount} ${invalidCount === 1 ? "fila" : "filas"}: están marcadas en rojo.`
                    : "Todo listo para guardar."}
                </p>
              </div>
            )}
          </div>
        </>
      )}
    </div>
  );
}

function SummaryBox({ summary }: { summary: Summary }) {
  const { created, failed, stopped, remaining } = summary;
  return (
    <div className="flex flex-col gap-2 rounded-lg border border-marca-noche/10 bg-white p-4" role="status">
      <p className="text-sm font-semibold text-marca-noche">
        {created === 0 ? "No se creó ninguna carta." : `Se ${created === 1 ? "creó 1 carta" : `crearon ${created} cartas`}.`}
        {failed.length > 0 && ` ${failed.length === 1 ? "Falló 1" : `Fallaron ${failed.length}`}.`}
      </p>
      {stopped && (
        <p className="text-sm text-marca-noche/70">
          Detuviste la subida: {remaining === 1 ? "queda 1 fila" : `quedan ${remaining} filas`} sin subir.
        </p>
      )}
      {failed.length > 0 && (
        <ul className="flex flex-col gap-1 text-sm">
          {failed.map((f) => (
            <li key={f.n} className="text-marca-rojo">
              <span className="font-semibold">
                #{f.n}
                {f.name ? ` ${f.name}` : ""}:
              </span>{" "}
              {f.error}
            </li>
          ))}
        </ul>
      )}
      {failed.length > 0 && (
        <p className="text-xs text-marca-noche/60">
          Las que fallaron siguen en la tabla con su error: corrígelas y vuelve a guardar. Las creadas ya salieron.
        </p>
      )}
      <Link href={ADMIN.cartas} className="self-start text-sm font-semibold text-marca-violeta hover:underline">
        Ir a Cartas
      </Link>
    </div>
  );
}

// «Aplicar a todas»: en pantalla ancha va alineada con las columnas; en celular es un panel que se abre.
function ApplyBar({
  open,
  sets,
  genres,
  traits,
  onApply,
  onNumber,
}: {
  open: boolean;
  sets: Option[];
  genres: Option[];
  traits: Option[];
  onApply: (field: ApplyAllField, value: string | boolean) => void;
  onNumber: (start: number) => void;
}) {
  const [v, setV] = useState({
    set_id: "", rarity: "", genre_id: "", trait_id: "", power: "", score: "", artist: "", released_at: "",
    start: "0", is_active: true, is_fandom: false, is_secret: false,
  });
  const set = (patch: Partial<typeof v>) => setV((p) => ({ ...p, ...patch }));

  const apply = (field: ApplyAllField, value: string | boolean, disabled = false) => (
    <button
      type="button"
      disabled={disabled}
      onClick={() => onApply(field, value)}
      className="rounded border border-marca-violeta px-2 py-1 text-xs font-semibold text-marca-violeta hover:bg-marca-violeta/5 disabled:cursor-not-allowed disabled:opacity-40"
      title="Aplicar a todas las filas"
    >
      Aplicar
    </button>
  );

  const select = (
    label: string,
    field: "set_id" | "genre_id" | "trait_id",
    options: Option[],
  ) => (
    <div className="flex min-w-0 flex-col gap-1">
      <span className="text-xs font-semibold text-marca-noche/70 lg:sr-only">{label}</span>
      <select value={v[field]} onChange={(e) => set({ [field]: e.target.value })} className={inputClass(false)}>
        <option value="">—</option>
        {options.map((o) => (
          <option key={o.id} value={o.id}>
            {o.name}
          </option>
        ))}
      </select>
      {apply(field, v[field], v[field] === "")}
    </div>
  );

  const text = (
    label: string,
    field: "power" | "score" | "artist" | "released_at",
    props: { type: string; min?: number; max?: number; step?: number },
  ) => (
    <div className="flex min-w-0 flex-col gap-1">
      <span className="text-xs font-semibold text-marca-noche/70 lg:sr-only">{label}</span>
      <input {...props} value={v[field]} onChange={(e) => set({ [field]: e.target.value })} className={inputClass(false)} />
      {apply(field, v[field], field !== "score" && field !== "artist" && v[field] === "")}
    </div>
  );

  const check = (label: string, field: "is_active" | "is_fandom" | "is_secret") => (
    <div className="flex min-w-0 flex-col items-start gap-1 lg:items-center">
      <label className="flex items-center gap-2 text-xs font-semibold text-marca-noche/70">
        <input
          type="checkbox"
          checked={v[field]}
          onChange={(e) => set({ [field]: e.target.checked })}
          className="h-4 w-4 rounded border-marca-noche/30 text-marca-violeta focus:ring-marca-violeta"
        />
        <span className="lg:sr-only">{label}</span>
      </label>
      {apply(field, v[field])}
    </div>
  );

  const empty = <div className="hidden lg:block" />;

  return (
    <div
      className={`${open ? "grid" : "hidden"} grid-cols-2 gap-3 rounded-lg border border-dashed border-marca-violeta/40 bg-marca-violeta/5 p-3 lg:grid lg:gap-2 ${COLUMNS_CLASS}`}
    >
      <div className="col-span-2 self-center text-xs font-bold uppercase tracking-wide text-marca-violeta lg:col-span-1">
        Aplicar a todas
      </div>
      {empty}
      {empty}
      {select("Expansión", "set_id", sets)}
      <div className="flex min-w-0 flex-col gap-1">
        <span className="text-xs font-semibold text-marca-noche/70 lg:sr-only">Rareza</span>
        <select value={v.rarity} onChange={(e) => set({ rarity: e.target.value })} className={inputClass(false)}>
          <option value="">—</option>
          {RARITIES.map((r) => (
            <option key={r} value={r}>
              {RARITY_LABELS[r]}
            </option>
          ))}
        </select>
        {apply("rarity", v.rarity, v.rarity === "")}
      </div>
      {select("Género", "genre_id", genres)}
      {select("Rasgo", "trait_id", traits)}
      {text("Poder", "power", { type: "number", min: 0, max: 10, step: 1 })}
      {text("Puntaje", "score", { type: "number", min: 0, max: 10, step: 0.1 })}
      {text("Artista", "artist", { type: "text" })}
      {text("Fecha de lanzamiento", "released_at", { type: "date" })}
      <div className="flex min-w-0 flex-col gap-1">
        <span className="text-xs font-semibold text-marca-noche/70 lg:sr-only">Orden: numerar desde</span>
        <input
          type="number"
          value={v.start}
          onChange={(e) => set({ start: e.target.value })}
          aria-label="Numerar desde"
          className={inputClass(false)}
        />
        <button
          type="button"
          disabled={v.start.trim() === "" || !Number.isFinite(Number(v.start))}
          onClick={() => onNumber(Number(v.start))}
          className="rounded border border-marca-violeta px-2 py-1 text-xs font-semibold text-marca-violeta hover:bg-marca-violeta/5 disabled:cursor-not-allowed disabled:opacity-40"
          title="Orden N, N+1, N+2… en el orden de las filas"
        >
          Numerar
        </button>
      </div>
      {check("Activa", "is_active")}
      {check("Fandom", "is_fandom")}
      {check("Secreta", "is_secret")}
      {empty}
      {empty}
    </div>
  );
}

