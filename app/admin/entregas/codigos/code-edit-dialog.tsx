"use client";

import { useEffect, useRef, useState } from "react";
import { fieldInputClass } from "@/components/admin/form-field";
import { isoToColombiaDay } from "@/lib/utils/colombia-time";
import { updateCodes, type CodeDetail, type CodeEditFields } from "./actions";
import { mergeMessage, type MergeInfo } from "./merge-message";

// Edición de un solo código. Solo se envían los campos que cambiaron.
export function CodeEditDialog({
  code,
  packTypes,
  onClose,
  onSaved,
}: {
  code: CodeDetail;
  packTypes: { id: string; name: string; archived?: boolean }[];
  onClose: () => void;
  onSaved: () => void;
}) {
  const used = code.uses_count > 0;
  const initialDay = isoToColombiaDay(code.expires_at);

  const [maxUses, setMaxUses] = useState(String(code.max_uses));
  const [onePerUser, setOnePerUser] = useState(code.one_per_user);
  const [noExpiry, setNoExpiry] = useState(!code.expires_at);
  const [expiresDay, setExpiresDay] = useState(initialDay);
  const [isActive, setIsActive] = useState(code.is_active);
  const [label, setLabel] = useState(code.batch_label ?? "");
  const [packTypeId, setPackTypeId] = useState(code.pack_type_id);
  const [text, setText] = useState(code.code);
  const [pending, setPending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [merge, setMerge] = useState<MergeInfo | null>(null);
  const closeRef = useRef<HTMLButtonElement>(null);

  useEffect(() => {
    closeRef.current?.focus();
    const onKey = (event: KeyboardEvent) => {
      if (event.key === "Escape" && !pending) onClose();
    };
    document.addEventListener("keydown", onKey);
    return () => document.removeEventListener("keydown", onKey);
  }, [onClose, pending]);

  const changedFields = (): CodeEditFields | string => {
    const fields: CodeEditFields = {};
    const max = Number(maxUses);
    if (!Number.isInteger(max) || max < 1) return "Los usos máximos tienen que ser un entero mayor o igual a 1.";
    if (max < code.uses_count) {
      return `No puede quedar por debajo de los usos ya hechos (${code.uses_count}).`;
    }
    if (max !== code.max_uses) fields.max_uses = max;
    if (onePerUser !== code.one_per_user) fields.one_per_user = onePerUser;
    const day = noExpiry ? "" : expiresDay;
    if (!noExpiry && !expiresDay) return "Elige la fecha de vencimiento o marca «Sin vencimiento».";
    if (day !== initialDay) fields.expires_day = day;
    if (isActive !== code.is_active) fields.is_active = isActive;
    if (label.trim() !== (code.batch_label ?? "")) fields.batch_label = label.trim();
    if (!used) {
      if (packTypeId !== code.pack_type_id) fields.pack_type_id = packTypeId;
      if (text.trim().toUpperCase() !== code.code) fields.code = text.trim();
    }
    if (Object.keys(fields).length === 0) return "No cambiaste nada.";
    return fields;
  };

  const save = async (allowMerge: boolean) => {
    const fields = changedFields();
    if (typeof fields === "string") {
      setError(fields);
      return;
    }
    setPending(true);
    setError(null);
    try {
      const result = await updateCodes([code.id], fields, allowMerge);
      if ("error" in result) setError(result.error);
      else if ("needsMergeConfirmation" in result) setMerge(result.needsMergeConfirmation);
      else onSaved();
    } catch {
      setError("No se pudo guardar. Intenta de nuevo.");
    } finally {
      setPending(false);
    }
  };

  return (
    <div
      className="fixed inset-0 z-50 flex items-end justify-center bg-marca-noche/60 sm:items-center sm:p-6"
      onClick={() => !pending && onClose()}
    >
      <div
        role="dialog"
        aria-modal="true"
        aria-labelledby="editar-codigo"
        onClick={(event) => event.stopPropagation()}
        className="flex max-h-[92svh] w-full max-w-lg flex-col overflow-hidden rounded-t-2xl bg-white shadow-xl sm:rounded-2xl"
      >
        <div className="flex items-start justify-between gap-3 border-b border-marca-noche/10 px-4 py-3 sm:px-5">
          <div className="min-w-0">
            <h2 id="editar-codigo" className="text-xl">
              Editar código
            </h2>
            <p className="font-mono text-sm tracking-wider text-marca-noche/70">{code.code}</p>
          </div>
          <button
            ref={closeRef}
            type="button"
            onClick={onClose}
            disabled={pending}
            className="rounded-full border border-marca-noche/20 px-4 py-2 text-sm font-semibold text-marca-noche hover:border-marca-violeta hover:text-marca-violeta"
          >
            Cerrar
          </button>
        </div>

        <div className="flex flex-col gap-4 overflow-y-auto px-4 py-4 sm:px-5">
          <label className="flex flex-col gap-1 text-sm font-semibold text-marca-noche">
            Usos máximos
            <input
              type="number"
              min={Math.max(1, code.uses_count)}
              value={maxUses}
              onChange={(e) => setMaxUses(e.target.value)}
              className={fieldInputClass}
            />
            <span className="text-xs font-normal text-marca-noche/60">
              Usos ya hechos: {code.uses_count}. No puede quedar por debajo de eso.
            </span>
          </label>

          <label className="flex items-center gap-2 text-sm font-semibold text-marca-noche">
            <input
              type="checkbox"
              checked={onePerUser}
              onChange={(e) => setOnePerUser(e.target.checked)}
              className="h-4 w-4 accent-marca-violeta"
            />
            Uno por jugador
          </label>

          <div className="flex flex-col gap-1 text-sm font-semibold text-marca-noche">
            Vencimiento (cuenta el día completo, hora de Colombia)
            <div className="flex flex-wrap items-center gap-3">
              <input
                type="date"
                value={expiresDay}
                onChange={(e) => setExpiresDay(e.target.value)}
                disabled={noExpiry}
                aria-label="Fecha de vencimiento"
                className={`${fieldInputClass} disabled:opacity-50`}
              />
              <label className="flex items-center gap-2 font-normal">
                <input
                  type="checkbox"
                  checked={noExpiry}
                  onChange={(e) => setNoExpiry(e.target.checked)}
                  className="h-4 w-4 accent-marca-violeta"
                />
                Sin vencimiento
              </label>
            </div>
          </div>

          <label className="flex items-center gap-2 text-sm font-semibold text-marca-noche">
            <input
              type="checkbox"
              checked={isActive}
              onChange={(e) => setIsActive(e.target.checked)}
              className="h-4 w-4 accent-marca-violeta"
            />
            Activo
          </label>

          <label className="flex flex-col gap-1 text-sm font-semibold text-marca-noche">
            Etiqueta del lote
            <input
              type="text"
              value={label}
              maxLength={120}
              onChange={(e) => setLabel(e.target.value)}
              className={fieldInputClass}
            />
            <span className="text-xs font-normal text-marca-noche/60">
              Cambiarla mueve el código a otro lote. Vacía = sin etiqueta.
            </span>
          </label>

          <fieldset className="flex flex-col gap-3 rounded-lg border border-marca-noche/10 p-3">
            {used && (
              <p className="rounded bg-marca-amarillo/30 px-3 py-2 text-xs font-semibold text-marca-noche">
                Este código ya se canjeó: el tipo de sobre y el texto del código no se pueden cambiar.
              </p>
            )}
            <label className="flex flex-col gap-1 text-sm font-semibold text-marca-noche">
              Tipo de sobre
              <select
                value={packTypeId}
                onChange={(e) => setPackTypeId(e.target.value)}
                disabled={used}
                className={`${fieldInputClass} disabled:opacity-50`}
              >
                {/* Los archivados no se ofrecen, salvo el sobre actual del código. */}
                {packTypes
                  .filter((p) => !p.archived || p.id === code.pack_type_id)
                  .map((p) => (
                    <option key={p.id} value={p.id}>
                      {p.name}
                      {p.archived ? " (archivado)" : ""}
                    </option>
                  ))}
              </select>
            </label>
            <label className="flex flex-col gap-1 text-sm font-semibold text-marca-noche">
              Texto del código
              <input
                type="text"
                value={text}
                onChange={(e) => setText(e.target.value)}
                disabled={used}
                autoComplete="off"
                spellCheck={false}
                className={`${fieldInputClass} font-mono uppercase tracking-wider disabled:opacity-50`}
              />
              <span className="text-xs font-normal text-marca-noche/60">
                12 letras o números, formato XXXX-XXXX-XXXX. Tiene que ser único.
              </span>
            </label>
          </fieldset>

          {error && (
            <p role="alert" className="rounded border border-marca-rojo/40 bg-marca-rojo/10 px-3 py-2 text-sm text-marca-rojo">
              {error}
            </p>
          )}

          {merge ? (
            <div className="flex flex-col gap-2 rounded border border-marca-rojo/40 bg-marca-rojo/10 p-3">
              <p className="text-sm font-semibold text-marca-rojo">{mergeMessage(merge)}</p>
              <div className="flex flex-wrap gap-2">
                <button
                  type="button"
                  onClick={() => void save(true)}
                  disabled={pending}
                  className="rounded bg-marca-rojo px-4 py-2 text-sm font-semibold text-marca-claro disabled:opacity-60"
                >
                  {pending ? "Guardando…" : "Continuar"}
                </button>
                <button
                  type="button"
                  onClick={() => setMerge(null)}
                  disabled={pending}
                  className="rounded border border-marca-noche/20 px-4 py-2 text-sm font-semibold"
                >
                  Cancelar
                </button>
              </div>
            </div>
          ) : (
            <div>
              <button
                type="button"
                onClick={() => void save(false)}
                disabled={pending}
                className="rounded bg-marca-rojo px-4 py-2 text-sm font-semibold text-marca-claro transition-opacity hover:opacity-90 disabled:opacity-60"
              >
                {pending ? "Guardando…" : "Guardar cambios"}
              </button>
            </div>
          )}
        </div>
      </div>
    </div>
  );
}
