"use client";

import { useState, useTransition, type FormEvent } from "react";
import { FormField, fieldInputClass } from "@/components/admin/form-field";
import { updateMaxDecks } from "./actions";

// Máximo de mazos que un jugador puede crear. El límite lo aplica save_deck
// en el servidor; bajarlo no borra nada: quien ya tenga más mazos los
// conserva, solo no puede crear otro.
export function DeckLimitForm({ initialMax }: { initialMax: number }) {
  const [value, setValue] = useState(String(initialMax));
  const [pending, startTransition] = useTransition();
  const [error, setError] = useState<string | null>(null);
  const [success, setSuccess] = useState(false);

  const handleSubmit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setError(null);
    setSuccess(false);
    const max = Number(value);
    if (!Number.isInteger(max) || max < 1) {
      setError("El máximo de mazos tiene que ser un número entero mayor o igual a 1.");
      return;
    }
    startTransition(async () => {
      try {
        const result = await updateMaxDecks(max);
        if ("error" in result) setError(result.error);
        else setSuccess(true);
      } catch {
        setError("No se pudo guardar el máximo de mazos. Intenta de nuevo.");
      }
    });
  };

  return (
    <section aria-labelledby="ajuste-mazos-titulo" className="flex max-w-lg flex-col gap-4">
      <h2 id="ajuste-mazos-titulo" className="text-xl">
        Mazos
      </h2>
      <form onSubmit={handleSubmit} className="flex flex-col gap-4">
        {error && (
          <p role="alert" className="rounded border border-marca-rojo/40 bg-marca-rojo/10 px-3 py-2 text-sm text-marca-rojo">
            {error}
          </p>
        )}
        {success && (
          <p className="rounded border border-marca-violeta/40 bg-marca-violeta/10 px-3 py-2 text-sm text-marca-violeta">
            Máximo de mazos actualizado.
          </p>
        )}
        <FormField
          label="Máximo de mazos por jugador"
          hint="Si lo bajas, nadie pierde mazos: quien ya tenga más los conserva, pero no puede crear otro mientras esté en el límite o por encima."
        >
          <input
            type="number"
            min={1}
            step={1}
            inputMode="numeric"
            value={value}
            onChange={(e) => {
              setValue(e.target.value);
              setSuccess(false);
            }}
            className={`${fieldInputClass} max-w-32`}
          />
        </FormField>
        <button
          type="submit"
          disabled={pending}
          className="self-start rounded bg-marca-rojo px-4 py-2 text-sm font-semibold text-marca-claro transition-opacity hover:opacity-90 disabled:opacity-60"
        >
          {pending ? "Guardando…" : "Guardar"}
        </button>
      </form>
    </section>
  );
}
