"use client";

import { useState, useTransition, type FormEvent } from "react";
import { FormField, fieldInputClass } from "@/components/admin/form-field";
import { parseDrawWeights } from "@/lib/packs/draw-weights";
import { updatePackDrawWeights } from "./actions";

// Pesos del sorteo de sobres DENTRO de cada rareza. No cambian las probabilidades entre rarezas (esas salen del tipo
// de sobre). Los lee open_pack_for_user al abrir cada sobre: vale desde el siguiente sobre que se abra.
export function PackDrawWeightsForm({
  initialVariantWeight,
  initialWeeklyMultiplier,
}: {
  initialVariantWeight: number;
  initialWeeklyMultiplier: number;
}) {
  const [variant, setVariant] = useState(String(initialVariantWeight));
  const [weekly, setWeekly] = useState(String(initialWeeklyMultiplier));
  const [pending, startTransition] = useTransition();
  const [error, setError] = useState<string | null>(null);
  const [success, setSuccess] = useState(false);

  const handleSubmit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setError(null);
    setSuccess(false);
    const parsed = parseDrawWeights(variant, weekly);
    if (!parsed.ok) {
      setError(parsed.error);
      return;
    }
    startTransition(async () => {
      try {
        const result = await updatePackDrawWeights(variant, weekly);
        if ("error" in result) setError(result.error);
        else setSuccess(true);
      } catch {
        setError("No se pudieron guardar los pesos del sorteo. Intenta de nuevo.");
      }
    });
  };

  return (
    <section aria-labelledby="ajuste-sorteo-titulo" className="flex max-w-lg flex-col gap-4">
      <h2 id="ajuste-sorteo-titulo" className="text-xl">
        Sorteo de sobres
      </h2>
      <p className="text-sm text-marca-noche/70">
        Estos dos valores reparten el sorteo dentro de cada rareza. No cambian la probabilidad de cada rareza. Los dos
        en 1 dejan el sorteo parejo, como antes.
      </p>
      <form onSubmit={handleSubmit} className="flex flex-col gap-4">
        {error && (
          <p role="alert" className="rounded border border-marca-rojo/40 bg-marca-rojo/10 px-3 py-2 text-sm text-marca-rojo">
            {error}
          </p>
        )}
        {success && (
          <p className="rounded border border-marca-violeta/40 bg-marca-violeta/10 px-3 py-2 text-sm text-marca-violeta">
            Pesos del sorteo actualizados.
          </p>
        )}
        <FormField
          label="Peso de una variante en el sorteo de sobres"
          hint="Entre 0 y 1: 1 es igual que una carta normal, 0 es que no salen en sobres. Con 0,2 una variante sale unas cinco veces menos que una carta normal de su rareza."
        >
          <input
            type="number"
            min={0}
            max={1}
            step="any"
            inputMode="decimal"
            value={variant}
            onChange={(e) => {
              setVariant(e.target.value);
              setSuccess(false);
            }}
            className={`${fieldInputClass} max-w-32`}
          />
        </FormField>
        <FormField
          label="Cuántas veces más sale la carta de la semana"
          hint="Entre 1 y 10: 1 lo desactiva. Con 3 la carta de la semana sale tres veces más que otra carta de su rareza."
        >
          <input
            type="number"
            min={1}
            max={10}
            step="any"
            inputMode="decimal"
            value={weekly}
            onChange={(e) => {
              setWeekly(e.target.value);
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
