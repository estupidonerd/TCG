"use client";

import { useState, useTransition } from "react";
import { regenerateDailyRound } from "./actions";

const buttonClass =
  "min-h-11 rounded border border-line-strong bg-surface px-4 py-2 text-sm font-semibold text-fg transition-colors hover:border-accent hover:text-accent disabled:cursor-not-allowed disabled:opacity-50";

// Genera la ronda de un día que no existe, o la vuelve a armar (con otras preguntas)
// mientras nadie la haya empezado.
export function RegenerateButton({ day, exists }: { day: string; exists: boolean }) {
  const [pending, startTransition] = useTransition();
  const [error, setError] = useState<string | null>(null);

  const run = () => {
    if (pending) return;
    if (exists && !window.confirm("Se reemplazan las preguntas de este día por otras nuevas. ¿Seguimos?")) return;
    setError(null);
    startTransition(async () => {
      try {
        const result = await regenerateDailyRound(day);
        if (!result.ok) setError(result.error);
      } catch {
        setError("No se pudo completar. Intenta de nuevo.");
      }
    });
  };

  return (
    <div className="flex flex-col items-start gap-2">
      <button type="button" onClick={run} disabled={pending} className={buttonClass}>
        {pending ? "Armando…" : exists ? "Regenerar ronda" : "Generar ronda"}
      </button>
      {error && (
        <p role="alert" className="text-sm text-danger">
          {error}
        </p>
      )}
    </div>
  );
}
