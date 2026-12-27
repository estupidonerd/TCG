"use client";

import { useState } from "react";
import { fieldInputClass } from "@/components/admin/form-field";
import { formatColombiaDay, colombiaDayEndIso } from "@/lib/utils/colombia-time";
import { updateCodes, type CodeEditFields } from "./actions";
import { mergeMessage, type MergeInfo } from "./merge-message";

type FieldKey = "expires" | "max_uses" | "one_per_user" | "is_active" | "batch_label";

const FIELD_LABEL: Record<FieldKey, string> = {
  expires: "Vencimiento",
  max_uses: "Usos máximos",
  one_per_user: "Uno por jugador",
  is_active: "Activo / Desactivado",
  batch_label: "Etiqueta del lote",
};

// Edición en masa: solo se aplican los campos marcados; los demás quedan
// intactos en cada código. El texto del código y el tipo de sobre no se editan
// aquí (solo de a un código, en «Editar»).
// Después de aplicar, el panel se vuelve a montar limpio (lo decide quien lo
// usa): así los campos marcados para una operación nunca se cuelan en la
// siguiente.
export function CodesBulkPanel({ ids, onApplied }: { ids: string[]; onApplied: (message: string) => void }) {
  const [enabled, setEnabled] = useState<Record<FieldKey, boolean>>({
    expires: false,
    max_uses: false,
    one_per_user: false,
    is_active: false,
    batch_label: false,
  });
  const [expiresDay, setExpiresDay] = useState("");
  const [noExpiry, setNoExpiry] = useState(false);
  const [maxUses, setMaxUses] = useState("1");
  const [onePerUser, setOnePerUser] = useState<"" | "si" | "no">("");
  const [isActive, setIsActive] = useState<"" | "activo" | "desactivado">("");
  const [label, setLabel] = useState("");
  const [step, setStep] = useState<"edit" | "confirm" | "merge">("edit");
  const [merge, setMerge] = useState<MergeInfo | null>(null);
  const [pending, setPending] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const marked = (Object.keys(enabled) as FieldKey[]).filter((k) => enabled[k]);
  const count = ids.length;
  const countLabel = `${count} ${count === 1 ? "código" : "códigos"}`;

  // Valida y arma los campos; devuelve un texto si falta algo.
  const build = (): CodeEditFields | string => {
    const fields: CodeEditFields = {};
    if (enabled.expires) {
      if (!noExpiry && !expiresDay) return "Elige la fecha de vencimiento o marca «Sin vencimiento».";
      fields.expires_day = noExpiry ? "" : expiresDay;
    }
    if (enabled.max_uses) {
      const max = Number(maxUses);
      if (!Number.isInteger(max) || max < 1) return "Los usos máximos tienen que ser un entero mayor o igual a 1.";
      fields.max_uses = max;
    }
    if (enabled.one_per_user) {
      if (!onePerUser) return "Elige sí o no en «Uno por jugador».";
      fields.one_per_user = onePerUser === "si";
    }
    if (enabled.is_active) {
      if (!isActive) return "Elige activo o desactivado.";
      fields.is_active = isActive === "activo";
    }
    if (enabled.batch_label) fields.batch_label = label.trim();
    return fields;
  };

  const summary = () =>
    marked
      .map((k) => {
        if (k === "expires") {
          const iso = noExpiry ? null : colombiaDayEndIso(expiresDay);
          return `Vencimiento: ${iso ? `${formatColombiaDay(iso)} (todo el día, hora de Colombia)` : "sin vencimiento"}`;
        }
        if (k === "max_uses") return `Usos máximos: ${maxUses}`;
        if (k === "one_per_user") return `Uno por jugador: ${onePerUser === "si" ? "sí" : "no"}`;
        if (k === "is_active") return isActive === "activo" ? "Activos" : "Desactivados";
        return `Lote: ${label.trim() || "sin etiqueta"}`;
      })
      .join(" · ");

  const run = async (allowMerge: boolean) => {
    const fields = build();
    if (typeof fields === "string") {
      setError(fields);
      setStep("edit");
      return;
    }
    setPending(true);
    setError(null);
    try {
      const result = await updateCodes(ids, fields, allowMerge);
      if ("error" in result) {
        setError(result.error);
        setStep("edit");
      } else if ("needsMergeConfirmation" in result) {
        setMerge(result.needsMergeConfirmation);
        setStep("merge");
      } else {
        onApplied(`Listo: se actualizaron ${result.updated} ${result.updated === 1 ? "código" : "códigos"}.`);
      }
    } catch {
      setError("No se pudo aplicar el cambio. Intenta de nuevo.");
      setStep("edit");
    } finally {
      setPending(false);
    }
  };

  const askConfirm = () => {
    const fields = build();
    if (typeof fields === "string") {
      setError(fields);
      return;
    }
    setError(null);
    setStep("confirm");
  };

  const touch = () => setStep("edit");

  return (
    <section
      id="edicion-masa-codigos"
      aria-labelledby="edicion-masa-codigos-titulo"
      className="flex scroll-mt-4 flex-col gap-3 rounded-lg border border-marca-violeta/40 bg-white p-4"
    >
      <h2 id="edicion-masa-codigos-titulo" className="text-lg">
        Editar {countLabel} a la vez
      </h2>
      <p className="text-xs text-marca-noche/60">
        Marca los campos que quieres cambiar. Los que no marques quedan como están en cada código. El
        texto del código y el tipo de sobre se editan de a un código, con «Editar».
      </p>

      {/* Los 5 campos en una sola línea desde 1024 px. Entre 744 (iPad mini) y
          1023 px van 3 arriba y 2 abajo: en una línea el campo de fecha se
          cortaba y no se leía entero. Más estrecho, 2 columnas y luego 1. */}
      <div className="grid gap-3 min-[640px]:grid-cols-2 min-[744px]:grid-cols-3 min-[1024px]:grid-cols-5">
        {(Object.keys(FIELD_LABEL) as FieldKey[]).map((key) => (
          <div key={key} className="flex min-w-0 flex-col gap-2 rounded border border-marca-noche/10 p-3">
            <label className="flex cursor-pointer items-center gap-2 text-sm font-semibold text-marca-noche">
              <input
                type="checkbox"
                checked={enabled[key]}
                onChange={(e) => {
                  setEnabled((prev) => ({ ...prev, [key]: e.target.checked }));
                  touch();
                }}
                className="h-4 w-4 accent-marca-violeta"
              />
              {FIELD_LABEL[key]}
            </label>

            {enabled[key] && key === "expires" && (
              <div className="flex flex-wrap items-center gap-3">
                <input
                  type="date"
                  value={expiresDay}
                  onChange={(e) => {
                    setExpiresDay(e.target.value);
                    touch();
                  }}
                  disabled={noExpiry}
                  aria-label="Nueva fecha de vencimiento"
                  className={`${fieldInputClass} disabled:opacity-50`}
                />
                <label className="flex items-center gap-2 text-sm">
                  <input
                    type="checkbox"
                    checked={noExpiry}
                    onChange={(e) => {
                      setNoExpiry(e.target.checked);
                      touch();
                    }}
                    className="h-4 w-4 accent-marca-violeta"
                  />
                  Sin vencimiento
                </label>
                <span className="w-full text-xs text-marca-noche/60">
                  Cuenta el día completo, hasta las 23:59 de Colombia.
                </span>
              </div>
            )}
            {enabled[key] && key === "max_uses" && (
              <input
                type="number"
                min={1}
                value={maxUses}
                onChange={(e) => {
                  setMaxUses(e.target.value);
                  touch();
                }}
                aria-label="Nuevos usos máximos"
                className={fieldInputClass}
              />
            )}
            {enabled[key] && key === "one_per_user" && (
              <select
                value={onePerUser}
                onChange={(e) => {
                  setOnePerUser(e.target.value as "" | "si" | "no");
                  touch();
                }}
                aria-label="Uno por jugador"
                className={fieldInputClass}
              >
                <option value="">Elige…</option>
                <option value="si">Sí</option>
                <option value="no">No</option>
              </select>
            )}
            {enabled[key] && key === "is_active" && (
              <select
                value={isActive}
                onChange={(e) => {
                  setIsActive(e.target.value as "" | "activo" | "desactivado");
                  touch();
                }}
                aria-label="Activo o desactivado"
                className={fieldInputClass}
              >
                <option value="">Elige…</option>
                <option value="activo">Activo</option>
                <option value="desactivado">Desactivado</option>
              </select>
            )}
            {enabled[key] && key === "batch_label" && (
              <input
                type="text"
                value={label}
                maxLength={120}
                onChange={(e) => {
                  setLabel(e.target.value);
                  touch();
                }}
                placeholder="Vacía = sin etiqueta"
                aria-label="Nueva etiqueta del lote"
                className={fieldInputClass}
              />
            )}
          </div>
        ))}
      </div>

      {error && (
        <p role="alert" className="rounded border border-marca-rojo/40 bg-marca-rojo/10 px-3 py-2 text-sm text-marca-rojo">
          {error}
        </p>
      )}

      {step === "confirm" && (
        <div className="flex flex-col gap-2 rounded border border-marca-rojo/40 bg-marca-rojo/10 p-3">
          <p className="text-sm font-semibold text-marca-rojo">
            Vas a cambiar {countLabel}. {summary()}. ¿Seguro?
          </p>
          <div className="flex flex-wrap gap-2">
            <button
              type="button"
              onClick={() => void run(false)}
              disabled={pending}
              className="rounded bg-marca-rojo px-4 py-2 text-sm font-semibold text-marca-claro disabled:opacity-60"
            >
              {pending ? "Aplicando…" : "Sí, aplicar"}
            </button>
            <button
              type="button"
              onClick={() => setStep("edit")}
              disabled={pending}
              className="rounded border border-marca-noche/20 px-4 py-2 text-sm font-semibold"
            >
              Cancelar
            </button>
          </div>
        </div>
      )}

      {step === "merge" && merge && (
        <div className="flex flex-col gap-2 rounded border border-marca-rojo/40 bg-marca-rojo/10 p-3">
          <p className="text-sm font-semibold text-marca-rojo">{mergeMessage(merge)}</p>
          <div className="flex flex-wrap gap-2">
            <button
              type="button"
              onClick={() => void run(true)}
              disabled={pending}
              className="rounded bg-marca-rojo px-4 py-2 text-sm font-semibold text-marca-claro disabled:opacity-60"
            >
              {pending ? "Aplicando…" : "Continuar"}
            </button>
            <button
              type="button"
              onClick={() => setStep("edit")}
              disabled={pending}
              className="rounded border border-marca-noche/20 px-4 py-2 text-sm font-semibold"
            >
              Cancelar
            </button>
          </div>
        </div>
      )}

      {step === "edit" && (
        <div className="flex flex-wrap items-center gap-3">
          <button
            type="button"
            onClick={askConfirm}
            disabled={pending || marked.length === 0}
            className="rounded bg-marca-rojo px-4 py-2 text-sm font-semibold text-marca-claro transition-opacity hover:opacity-90 disabled:cursor-not-allowed disabled:opacity-50"
          >
            Aplicar
          </button>
          {marked.length === 0 && <span className="text-xs text-marca-noche/60">Marca al menos un campo.</span>}
        </div>
      )}
    </section>
  );
}
