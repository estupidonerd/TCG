"use client";

import { useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { setQuoteActive } from "../actions";

// Interruptor de una frase: activa = puede salir en el juego; apagada = no.
export function QuoteToggle({ id, active, label }: { id: string; active: boolean; label: string }) {
  const router = useRouter();
  const [on, setOn] = useState(active);
  const [error, setError] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();

  const toggle = () => {
    const next = !on;
    setOn(next); // se ve al instante; si falla, se devuelve
    setError(null);
    startTransition(async () => {
      try {
        const result = await setQuoteActive(id, next);
        if (!result.ok) {
          setOn(!next);
          setError(result.error);
          return;
        }
        router.refresh();
      } catch {
        setOn(!next);
        setError("No se pudo cambiar la frase. Intenta de nuevo.");
      }
    });
  };

  return (
    <div className="flex shrink-0 flex-col items-end gap-1">
      <button
        type="button"
        role="switch"
        aria-checked={on}
        aria-label={`${on ? "Desactivar" : "Activar"}: ${label}`}
        onClick={toggle}
        disabled={pending}
        className="flex min-h-11 min-w-11 touch-manipulation items-center justify-center disabled:opacity-60"
      >
        <span
          aria-hidden="true"
          className={`flex h-6 w-11 items-center rounded-full p-0.5 transition-colors motion-reduce:transition-none ${on ? "bg-accent" : "bg-line-strong"}`}
        >
          <span
            className={`h-5 w-5 rounded-full bg-surface shadow transition-transform motion-reduce:transition-none ${on ? "translate-x-5" : ""}`}
          />
        </span>
      </button>
      {error && (
        <span role="alert" className="max-w-40 text-right text-xs text-danger">
          {error}
        </span>
      )}
    </div>
  );
}
