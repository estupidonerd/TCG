"use client";

import { useState, useTransition, type FormEvent } from "react";
import { WEEKLY_BONUS_LIMITS } from "@/lib/challenges/weekly/admin";
import { saveWeeklyBonus } from "./actions";

const inputClass =
  "w-full max-w-40 rounded border border-line-strong bg-surface px-3 py-2 text-sm text-fg focus:border-accent focus:outline-none";
const primaryButton =
  "min-h-11 rounded bg-primary px-4 py-2 text-sm font-semibold text-on-primary-soft transition-opacity hover:opacity-90 disabled:cursor-not-allowed disabled:opacity-50";

// El bono de monedas que acompaña a la carta de la semana.
export function BonusForm({ initial }: { initial: number }) {
  const [value, setValue] = useState(String(initial));
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();

  const handleSubmit = (event: FormEvent) => {
    event.preventDefault();
    if (pending) return;
    setError(null);
    setNotice(null);
    startTransition(async () => {
      try {
        const result = await saveWeeklyBonus(value.trim() === "" ? Number.NaN : Number(value));
        if (!result.ok) {
          setError(result.error);
          return;
        }
        setNotice("Guardado. Vale para las entregas que se hagan desde ahora.");
      } catch {
        setError("No se pudo guardar. Intenta de nuevo.");
      }
    });
  };

  return (
    <form onSubmit={handleSubmit} className="flex flex-col gap-3 rounded-lg border border-line bg-surface p-4">
      <label className="flex flex-col gap-1">
        <span className="text-sm font-semibold text-fg">Bono semanal (monedas)</span>
        <input
          type="number"
          inputMode="numeric"
          step={1}
          min={WEEKLY_BONUS_LIMITS.min}
          max={WEEKLY_BONUS_LIMITS.max}
          value={value}
          onChange={(e) => setValue(e.target.value)}
          required
          disabled={pending}
          className={inputClass}
        />
        <span className="text-xs text-muted">
          Se entrega junto con la carta al completar los 7 días. De {WEEKLY_BONUS_LIMITS.min} a{" "}
          {WEEKLY_BONUS_LIMITS.max}; 0 = solo la carta.
        </span>
      </label>
      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" disabled={pending} className={primaryButton}>
          {pending ? "Guardando…" : "Guardar"}
        </button>
        {notice && (
          <p role="status" className="text-sm text-fg">
            {notice}
          </p>
        )}
        {error && (
          <p role="alert" className="text-sm text-danger">
            {error}
          </p>
        )}
      </div>
    </form>
  );
}
