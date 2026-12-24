"use client";

import { useState } from "react";
import { FormField, fieldInputClass } from "@/components/admin/form-field";
import type { Cadence, FirstPack, ScheduleForm } from "@/lib/packs/auto-admin";
import type { PackTypeOption } from "./data";
import { HELP } from "./help";

export const primaryButton =
  "rounded bg-marca-rojo px-4 py-2 text-sm font-semibold text-marca-claro transition-opacity hover:opacity-90 disabled:cursor-not-allowed disabled:opacity-60";
export const secondaryButton =
  "rounded border border-marca-violeta px-3 py-1.5 text-sm font-semibold text-marca-violeta hover:bg-marca-violeta/10 disabled:cursor-not-allowed disabled:opacity-60";
export const dangerButton =
  "rounded border border-marca-rojo/50 px-3 py-1.5 text-sm font-semibold text-marca-rojo hover:bg-marca-rojo hover:text-white disabled:cursor-not-allowed disabled:opacity-60";

// Los tipos que se pueden elegir: los que no están archivados. keep: el que ya tiene lo que se está editando, para no
// obligar a cambiarlo si se archivó después.
export function PackTypeSelect({
  value,
  onChange,
  packTypes,
  keep,
  className = fieldInputClass,
  ariaLabel,
}: {
  value: string;
  onChange: (id: string) => void;
  packTypes: PackTypeOption[];
  keep?: string;
  className?: string;
  ariaLabel?: string;
}) {
  return (
    <select value={value} onChange={(e) => onChange(e.target.value)} className={className} aria-label={ariaLabel}>
      <option value="">Elige un tipo</option>
      {packTypes
        .filter((p) => !p.archived || p.id === keep)
        .map((p) => (
          <option key={p.id} value={p.id}>
            {p.archived ? `${p.name} (archivado, se conserva)` : p.name}
          </option>
        ))}
    </select>
  );
}

export function CadenceSelect({ value, onChange, className = fieldInputClass }: { value: Cadence; onChange: (c: Cadence) => void; className?: string }) {
  return (
    <select value={value} onChange={(e) => onChange(e.target.value as Cadence)} className={className} aria-label="Cadencia">
      <option value="monthly">Un día fijo de cada mes</option>
      <option value="every_days">Cada cierta cantidad de días</option>
    </select>
  );
}

// Tipo de sobre, cadencia y su valor, cantidad y máximo: lo mismo para reglas, personalizadas y masivo.
export function ScheduleFields({
  value,
  onChange,
  packTypes,
  keep,
  minQuantity = 1,
}: {
  value: ScheduleForm;
  onChange: (patch: Partial<ScheduleForm>) => void;
  packTypes: PackTypeOption[];
  keep?: string;
  // 0 solo en las reglas de un nivel de Patreon.
  minQuantity?: number;
}) {
  const lastDay = value.day === "0";
  return (
    <div className="grid gap-4 sm:grid-cols-2">
      <FormField label="Tipo de sobre" hint={HELP.packType}>
        <PackTypeSelect value={value.packTypeId} onChange={(packTypeId) => onChange({ packTypeId })} packTypes={packTypes} keep={keep} />
      </FormField>
      <FormField label="Cadencia" hint={HELP.cadence}>
        <CadenceSelect value={value.cadence} onChange={(cadence) => onChange({ cadence })} />
      </FormField>
      {value.cadence === "monthly" ? (
        <div className="flex flex-col gap-1">
          <span className="text-sm font-semibold text-marca-noche">Día del mes</span>
          <div className="flex items-center gap-3">
            <label className="flex shrink-0 items-center gap-2 text-sm">
              <input type="checkbox" checked={lastDay} onChange={(e) => onChange({ day: e.target.checked ? "0" : "1" })} className="h-4 w-4" />
              Último día
            </label>
            <input
              type="number"
              min={1}
              max={28}
              value={lastDay ? "" : value.day}
              disabled={lastDay}
              onChange={(e) => onChange({ day: e.target.value })}
              aria-label="Día del mes"
              className={`${fieldInputClass} disabled:opacity-50`}
            />
          </div>
          <span className="text-xs text-marca-noche/60">{HELP.day}</span>
        </div>
      ) : (
        <FormField label="Cada cuántos días" hint={HELP.every}>
          <input type="number" min={1} max={3650} value={value.every} onChange={(e) => onChange({ every: e.target.value })} className={fieldInputClass} />
        </FormField>
      )}
      <FormField label="Sobres por vez" hint={HELP.quantity}>
        <input type="number" min={minQuantity} max={1000} value={value.quantity} onChange={(e) => onChange({ quantity: e.target.value })} className={fieldInputClass} />
      </FormField>
      <div className="flex flex-col gap-1">
        <span className="text-sm font-semibold text-marca-noche">Máximo acumulado</span>
        <div className="flex items-center gap-3">
          <label className="flex shrink-0 items-center gap-2 text-sm">
            <input type="checkbox" checked={value.unlimited} onChange={(e) => onChange({ unlimited: e.target.checked })} className="h-4 w-4" />
            Sin límite
          </label>
          <input
            type="number"
            min={1}
            value={value.unlimited ? "" : value.max}
            disabled={value.unlimited}
            onChange={(e) => onChange({ max: e.target.value })}
            aria-label="Máximo de sobres sin abrir"
            className={`${fieldInputClass} disabled:opacity-50`}
          />
        </div>
        <span className="text-xs text-marca-noche/60">{HELP.max}</span>
      </div>
    </div>
  );
}

export function FirstPackFields({
  value,
  onChange,
  options,
}: {
  value: FirstPack;
  onChange: (patch: Partial<FirstPack>) => void;
  options: FirstPack["first"][];
}) {
  const labels = { schedule: "En la primera fecha de la cadencia", now: "De inmediato", days: "Dentro de N días" };
  return (
    <div className="grid gap-4 sm:grid-cols-2">
      <FormField label="Primer sobre" hint={HELP.first}>
        <select value={value.first} onChange={(e) => onChange({ first: e.target.value as FirstPack["first"] })} className={fieldInputClass}>
          {options.map((o) => (
            <option key={o} value={o}>
              {labels[o]}
            </option>
          ))}
        </select>
      </FormField>
      {value.first === "days" && (
        <FormField label="Dentro de cuántos días" hint={HELP.firstDays}>
          <input type="number" min={1} max={3650} value={value.firstDays} onChange={(e) => onChange({ firstDays: e.target.value })} className={fieldInputClass} />
        </FormField>
      )}
    </div>
  );
}

// Los correos sin cuenta, con su botón para copiarlos.
export function NotFoundList({ emails }: { emails: string[] }) {
  const [copied, setCopied] = useState(false);
  return (
    <div className="flex flex-col gap-2">
      <h3 className="text-sm font-bold">Correos sin cuenta ({emails.length})</h3>
      {emails.length > 0 && (
        <>
          <ul className="max-h-48 overflow-auto rounded border border-marca-noche/10 bg-white px-3 py-2 text-sm">
            {emails.map((e) => (
              <li key={e} className="break-all">
                {e}
              </li>
            ))}
          </ul>
          <button
            type="button"
            className={`${secondaryButton} self-start`}
            onClick={async () => {
              await navigator.clipboard.writeText(emails.join("\n"));
              setCopied(true);
            }}
          >
            {copied ? "Copiados" : "Copiar correos sin cuenta"}
          </button>
        </>
      )}
    </div>
  );
}
