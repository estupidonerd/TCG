"use client";

import { useState, useTransition, type FormEvent } from "react";
import { FormField, fieldInputClass } from "@/components/admin/form-field";
import { updateMedalsCountSince } from "./actions";

// Desde cuándo cuenta el historial para las medallas. El valor va y vuelve en hora de Colombia.
export function MedalsSinceForm({ initialValue }: { initialValue: string }) {
  const [value, setValue] = useState(initialValue);
  const [pending, startTransition] = useTransition();
  const [error, setError] = useState<string | null>(null);
  const [success, setSuccess] = useState(false);

  const save = (next: string) => {
    setError(null);
    setSuccess(false);
    startTransition(async () => {
      try {
        const result = await updateMedalsCountSince(next);
        if ("error" in result) setError(result.error);
        else setSuccess(true);
      } catch {
        setError("No se pudo guardar la fecha. Intenta de nuevo.");
      }
    });
  };

  const handleSubmit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    save(value);
  };

  return (
    <section aria-labelledby="ajuste-medallas-titulo" className="flex max-w-lg flex-col gap-4">
      <h2 id="ajuste-medallas-titulo" className="text-xl">
        Medallas
      </h2>
      <form onSubmit={handleSubmit} className="flex flex-col gap-4">
        {error && (
          <p role="alert" className="rounded border border-marca-rojo/40 bg-marca-rojo/10 px-3 py-2 text-sm text-marca-rojo">
            {error}
          </p>
        )}
        {success && (
          <p role="status" className="rounded border border-marca-violeta/40 bg-marca-violeta/10 px-3 py-2 text-sm text-marca-violeta">
            Fecha guardada.
          </p>
        )}
        <FormField
          label="Contar el historial desde (hora de Colombia)"
          hint="Forjas, intercambios, monedas, compras, retos y temporadas anteriores a esta fecha no cuentan para las medallas. Si la dejas vacía, cuenta todo. La racha, los sobres y las cartas no dependen de ella, y lo ya entregado no se quita."
        >
          <input
            type="datetime-local"
            value={value}
            onChange={(e) => {
              setValue(e.target.value);
              setSuccess(false);
            }}
            className={`${fieldInputClass} max-w-64`}
          />
        </FormField>
        <div className="flex flex-wrap gap-2">
          <button
            type="submit"
            disabled={pending}
            className="rounded bg-marca-rojo px-4 py-2 text-sm font-semibold text-marca-claro transition-opacity hover:opacity-90 disabled:opacity-60"
          >
            {pending ? "Guardando…" : "Guardar"}
          </button>
          <button
            type="button"
            disabled={pending || value === ""}
            onClick={() => {
              setValue("");
              save("");
            }}
            className="rounded border border-marca-noche/30 px-4 py-2 text-sm font-semibold text-marca-noche disabled:opacity-40"
          >
            Quitar la fecha
          </button>
        </div>
      </form>
    </section>
  );
}
