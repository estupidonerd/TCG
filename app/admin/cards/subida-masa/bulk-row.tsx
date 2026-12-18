"use client";

import { memo, useState } from "react";
import { CardPickerField } from "@/components/admin/card-picker-field";
import { CHAPTER_INFO_MAX_LENGTH, RARITIES, RARITY_LABELS, type BaseCardOption } from "@/lib/supabase/types";
import { HEAVY_IMAGE_BYTES, HEAVY_IMAGE_WARNING, type BulkRow, type RowErrors } from "@/lib/cards/bulk-rows";
import { PRINT_MIN_WIDTH_CARD } from "@/lib/utils/image-size";
import { COLUMNS_CLASS, inputClass } from "./columns";

type Option = { id: string; name: string };

export type RowProps = {
  row: BulkRow;
  index: number;
  preview: string | null;
  width: number | null;
  errors: RowErrors;
  sets: Option[];
  genres: Option[];
  traits: Option[];
  baseCards: BaseCardOption[];
  onChange: (key: string, patch: Partial<BulkRow>) => void;
  onName: (key: string, name: string) => void;
  onPickBase: (key: string, baseId: string) => void;
  onCopyPrevious: (key: string) => void;
  onRemove: (key: string) => void;
};

const FIELD_LABELS: Record<string, string> = {
  image: "Imagen",
  name: "Nombre",
  slug: "Slug",
  set_id: "Expansión",
  rarity: "Rareza",
  genre_id: "Género",
  trait_id: "Rasgo",
  power: "Poder",
  score: "Puntaje",
  sort_order: "Orden",
  variant_of: "Es variante de",
  chapter_info: "Texto de capítulo",
  name_shadow_intensity: "Sombra",
  name_font_size: "Tamaño del nombre",
  name_line_height: "Interlineado del nombre",
};

// Etiqueta de cada campo: se ve en celular (cada fila es una tarjeta) y solo la lee el lector de pantalla en
// pantalla ancha, donde los títulos van arriba de la tabla.
function Cell({
  label,
  className = "",
  children,
}: {
  label: string;
  className?: string;
  children: React.ReactNode;
}) {
  return (
    <label className={`flex min-w-0 flex-col gap-1 ${className}`}>
      <span className="text-xs font-semibold text-marca-noche/70 lg:sr-only">{label}</span>
      {children}
    </label>
  );
}

function RowView({
  row,
  index,
  preview,
  width,
  errors,
  sets,
  genres,
  traits,
  baseCards,
  onChange,
  onName,
  onPickBase,
  onCopyPrevious,
  onRemove,
}: RowProps) {
  const [open, setOpen] = useState(false);
  const set = (patch: Partial<BulkRow>) => onChange(row.key, patch);
  const bad = (f: keyof RowErrors) => Boolean(errors[f]);

  // Lo obligatorio que está vacío se resume en una sola línea; el resto de errores lleva su mensaje.
  const missing: string[] = [];
  const messages: string[] = [];
  for (const [f, m] of Object.entries(errors)) {
    const label = FIELD_LABELS[f] ?? f;
    const emptyRequired =
      (f === "name" || f === "set_id" || f === "rarity" || f === "genre_id" || f === "trait_id") ||
      (f === "power" && row.power.trim() === "");
    if (emptyRequired) missing.push(label);
    else messages.push(`${label}: ${m}`);
  }
  if (missing.length > 0) messages.unshift(`Falta: ${missing.join(", ")}.`);
  const warnings: string[] = [];
  if (row.file.size > HEAVY_IMAGE_BYTES) warnings.push(HEAVY_IMAGE_WARNING);
  if (width !== null && width < PRINT_MIN_WIDTH_CARD) {
    warnings.push("Esta imagen es pequeña para imprimir una carta.");
  }

  const select = (
    label: string,
    field: "set_id" | "genre_id" | "trait_id",
    options: Option[],
    placeholder: string,
  ) => (
    <Cell label={label}>
      <select
        value={row[field]}
        onChange={(e) => set({ [field]: e.target.value })}
        aria-invalid={bad(field)}
        className={inputClass(bad(field))}
      >
        <option value="">{placeholder}</option>
        {options.map((o) => (
          <option key={o.id} value={o.id}>
            {o.name}
          </option>
        ))}
      </select>
    </Cell>
  );

  const check = (label: string, field: "is_active" | "is_fandom" | "is_secret") => (
    <label className="flex items-center gap-2 text-xs font-semibold text-marca-noche/70 lg:justify-center lg:pt-2">
      <input
        type="checkbox"
        checked={row[field]}
        onChange={(e) => set({ [field]: e.target.checked })}
        className="h-4 w-4 rounded border-marca-noche/30 text-marca-violeta focus:ring-marca-violeta"
      />
      <span className="lg:sr-only">{label}</span>
    </label>
  );

  return (
    <div
      className={`rounded-lg border bg-white p-3 ${
        messages.length > 0 || row.error ? "border-marca-rojo/50" : "border-marca-noche/10"
      }`}
    >
      <div className={`grid grid-cols-2 gap-3 lg:gap-2 ${COLUMNS_CLASS}`}>
        <div className="relative col-span-2 flex items-start gap-3 bg-white lg:sticky lg:left-0 lg:z-10 lg:col-span-1 lg:block">
          <div
            className={`relative h-[90px] w-16 shrink-0 overflow-hidden rounded border ${
              bad("image") ? "border-marca-rojo" : "border-marca-noche/20"
            } bg-marca-noche/5`}
          >
            {preview && (
              // eslint-disable-next-line @next/next/no-img-element -- miniatura de un archivo local (object URL)
              <img src={preview} alt="" loading="lazy" decoding="async" className="h-full w-full object-cover" />
            )}
            <span className="absolute left-0 top-0 rounded-br bg-marca-noche/70 px-1 text-[10px] font-bold text-white">
              #{row.n}
            </span>
          </div>
          <div className="flex min-w-0 flex-1 flex-col gap-1 lg:mt-1">
            <span className="truncate text-[11px] text-marca-noche/60" title={row.file.name}>
              {row.file.name}
            </span>
            <button
              type="button"
              onClick={() => onRemove(row.key)}
              className="self-start text-xs font-semibold text-marca-rojo hover:underline"
              aria-label={`Quitar la fila ${row.n}`}
            >
              Quitar
            </button>
          </div>
        </div>

        <Cell label="Nombre" className="col-span-2 bg-white lg:sticky lg:left-[96px] lg:z-10 lg:col-span-1">
          <input
            type="text"
            value={row.name}
            onChange={(e) => onName(row.key, e.target.value)}
            aria-invalid={bad("name")}
            className={inputClass(bad("name"))}
          />
        </Cell>

        <Cell label="Slug" className="col-span-2 lg:col-span-1">
          <input
            type="text"
            value={row.slug}
            onChange={(e) => set({ slug: e.target.value, slugTouched: true })}
            aria-invalid={bad("slug")}
            placeholder="(del nombre)"
            className={inputClass(bad("slug"))}
          />
        </Cell>

        {select("Expansión", "set_id", sets, "Elige…")}

        <Cell label="Rareza">
          <select
            value={row.rarity}
            onChange={(e) => set({ rarity: e.target.value })}
            aria-invalid={bad("rarity")}
            className={inputClass(bad("rarity"))}
          >
            <option value="">Elige…</option>
            {RARITIES.map((r) => (
              <option key={r} value={r}>
                {RARITY_LABELS[r]}
              </option>
            ))}
          </select>
        </Cell>

        {select("Género", "genre_id", genres, "Elige…")}
        {select("Rasgo", "trait_id", traits, "Elige…")}

        <Cell label="Poder (0 a 10)">
          <input
            type="number"
            min={0}
            max={10}
            step={1}
            value={row.power}
            onChange={(e) => set({ power: e.target.value })}
            aria-invalid={bad("power")}
            className={inputClass(bad("power"))}
          />
        </Cell>

        <Cell label="Puntaje">
          <input
            type="number"
            min={0}
            max={10}
            step={0.1}
            value={row.score}
            onChange={(e) => set({ score: e.target.value })}
            aria-invalid={bad("score")}
            className={inputClass(bad("score"))}
          />
        </Cell>

        <Cell label="Artista">
          <input
            type="text"
            value={row.artist}
            onChange={(e) => set({ artist: e.target.value })}
            className={inputClass(false)}
          />
        </Cell>

        <Cell label="Fecha de lanzamiento">
          <input
            type="date"
            value={row.released_at}
            onChange={(e) => set({ released_at: e.target.value })}
            className={inputClass(false)}
          />
        </Cell>

        <Cell label="Orden">
          <input
            type="number"
            value={row.sort_order}
            onChange={(e) => set({ sort_order: e.target.value })}
            aria-invalid={bad("sort_order")}
            className={inputClass(bad("sort_order"))}
          />
        </Cell>

        {check("Activa", "is_active")}
        {check("Fandom", "is_fandom")}
        {check("Secreta", "is_secret")}

        <div className="col-span-2 flex min-w-0 flex-col gap-1 lg:col-span-1">
          <label className="flex items-center gap-2 text-xs font-semibold text-marca-noche/70">
            <input
              type="checkbox"
              checked={row.is_variant}
              onChange={(e) =>
                set(e.target.checked ? { is_variant: true } : { is_variant: false, variant_of: "" })
              }
              className="h-4 w-4 rounded border-marca-noche/30 text-marca-violeta focus:ring-marca-violeta"
            />
            Es variante de otra carta
          </label>
          {row.is_variant && (
            <div className={bad("variant_of") ? "rounded ring-1 ring-marca-rojo" : ""}>
              <CardPickerField
                cards={baseCards}
                value={row.variant_of}
                onChange={(id) => onPickBase(row.key, id)}
                placeholder="Buscar la carta base…"
              />
            </div>
          )}
        </div>

        <div className="col-span-2 flex flex-wrap items-start gap-3 lg:col-span-1 lg:flex-col lg:gap-1">
          <button
            type="button"
            disabled={index === 0}
            onClick={() => onCopyPrevious(row.key)}
            className="text-left text-xs font-semibold text-marca-violeta hover:underline disabled:cursor-not-allowed disabled:text-marca-noche/30 disabled:no-underline"
            title="Copia todo menos la imagen, el nombre y el slug"
          >
            Copiar de la anterior
          </button>
          <button
            type="button"
            onClick={() => setOpen((o) => !o)}
            aria-expanded={open}
            className="text-left text-xs font-semibold text-marca-violeta hover:underline"
          >
            {open ? "Menos campos ▴" : "Más campos ▾"}
          </button>
        </div>
      </div>

      {open && (
        <div className="mt-3 grid gap-3 border-t border-marca-noche/10 pt-3 sm:grid-cols-2 lg:grid-cols-3">
          <Cell label="Descripción / lore">
            <textarea
              rows={2}
              value={row.description}
              onChange={(e) => set({ description: e.target.value })}
              className={inputClass(false)}
            />
          </Cell>

          <Cell label="Texto de capítulo">
            <textarea
              rows={2}
              maxLength={CHAPTER_INFO_MAX_LENGTH}
              value={row.chapter_info}
              onChange={(e) => set({ chapter_info: e.target.value })}
              aria-invalid={bad("chapter_info")}
              className={inputClass(bad("chapter_info"))}
            />
            <span className="self-end text-xs text-marca-noche/50">
              {row.chapter_info.length}/{CHAPTER_INFO_MAX_LENGTH}
            </span>
          </Cell>

          <div className="flex flex-col gap-2">
            <label className="flex items-center gap-2 text-sm font-semibold text-marca-noche">
              <input
                type="checkbox"
                checked={row.use_card_name_as_display}
                onChange={(e) =>
                  set({
                    use_card_name_as_display: e.target.checked,
                    ...(!e.target.checked &&
                    !row.display_line_1 &&
                    !row.display_line_2 &&
                    !row.display_line_3
                      ? { display_line_1: row.name }
                      : {}),
                  })
                }
                className="h-4 w-4 rounded border-marca-noche/30 text-marca-violeta focus:ring-marca-violeta"
              />
              Usar el nombre como texto del arte
            </label>
            <label className="flex items-center gap-2 text-sm font-semibold text-marca-noche">
              <input
                type="checkbox"
                checked={row.apply_art_template}
                onChange={(e) => set({ apply_art_template: e.target.checked })}
                className="h-4 w-4 rounded border-marca-noche/30 text-marca-violeta focus:ring-marca-violeta"
              />
              Aplicar la plantilla de carta
            </label>
          </div>

          {!row.use_card_name_as_display && (
            <div className="grid gap-3 sm:col-span-2 lg:col-span-3 lg:grid-cols-3">
              <Cell label="Línea 1">
                <input type="text" value={row.display_line_1} onChange={(e) => set({ display_line_1: e.target.value })} className={inputClass(false)} />
              </Cell>
              <Cell label="Línea 2">
                <input type="text" value={row.display_line_2} onChange={(e) => set({ display_line_2: e.target.value })} className={inputClass(false)} />
              </Cell>
              <Cell label="Línea 3 (poco común)">
                <input type="text" value={row.display_line_3} onChange={(e) => set({ display_line_3: e.target.value })} className={inputClass(false)} />
              </Cell>
            </div>
          )}

          {(
            [
              ["name_shadow_intensity", "Sombra del texto", 0, 100, 1],
              ["name_font_size", "Tamaño del nombre", 2, 25, 0.5],
              ["name_line_height", "Interlineado del nombre", 50, 200, 5],
            ] as const
          ).map(([field, label, min, max, step]) => (
            <label key={field} className="flex flex-col gap-1">
              <span className="flex items-center justify-between text-sm font-semibold text-marca-noche">
                {label}
                <span className="font-normal text-marca-noche/60">{row[field]}</span>
              </span>
              <input
                type="range"
                min={min}
                max={max}
                step={step}
                value={Number(row[field]) || min}
                onChange={(e) => set({ [field]: e.target.value })}
                className="w-full accent-marca-violeta"
              />
            </label>
          ))}
        </div>
      )}

      {(messages.length > 0 || row.error || warnings.length > 0) && (
        <ul className="mt-2 flex flex-col gap-0.5 text-xs" aria-live="polite">
          {row.error && <li className="font-semibold text-marca-rojo">No se pudo crear: {row.error}</li>}
          {messages.map((m) => (
            <li key={m} className="text-marca-rojo">
              {m}
            </li>
          ))}
          {warnings.map((w) => (
            <li key={w} className="text-marca-noche/70">
              {w}
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}

export const BulkRowView = memo(RowView);
