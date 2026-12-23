"use client";

import { useRef, useState, useTransition, type FormEvent } from "react";
import { ErrorMessage, SubmitButton } from "@/components/admin/submit-button";
import { GrayMedalTile } from "@/components/medals/medal-icon";
import { saveGenericIcon } from "./actions";

// El ícono que se usa en Medallas para las que no tienen uno propio. Se ve en gris, como en «Por conseguir».
export function GenericIconForm({ iconUrl }: { iconUrl: string | null }) {
  const [pending, startTransition] = useTransition();
  const [error, setError] = useState<string | null>(null);
  const formRef = useRef<HTMLFormElement>(null);

  const send = (formData: FormData) => {
    setError(null);
    startTransition(async () => {
      try {
        const result = await saveGenericIcon(formData);
        if (result.ok) formRef.current?.reset();
        else setError(result.error);
      } catch {
        setError("No se pudo guardar. Intenta de nuevo.");
      }
    });
  };

  const handleSubmit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    send(new FormData(event.currentTarget));
  };

  return (
    <section aria-labelledby="generica-titulo" className="flex max-w-3xl flex-col gap-3 rounded border border-marca-noche/20 bg-white p-4">
      <h2 id="generica-titulo" className="text-lg">
        Ícono genérico
      </h2>
      <p className="text-sm text-marca-noche/70">
        Se usa en Medallas para las que no tienen ícono propio. Sin archivo, se usa el dibujo de la app. PNG, JPG o WebP de
        hasta 3 MB.
      </p>
      <div className="flex flex-wrap items-center gap-4">
        <GrayMedalTile src={iconUrl} label={iconUrl ? "Ícono genérico actual" : "Dibujo de la app"} className="h-20 w-20" />
        <form ref={formRef} onSubmit={handleSubmit} className="flex flex-col gap-2">
          <input
            type="file"
            name="icon"
            required
            aria-label="Archivo del ícono genérico"
            accept="image/png,image/jpeg,image/webp"
            className="text-sm text-marca-noche file:mr-2 file:rounded file:border-0 file:bg-marca-violeta file:px-3 file:py-1.5 file:text-sm file:font-semibold file:text-white"
          />
          <div className="flex flex-wrap gap-2">
            <SubmitButton pending={pending}>Guardar ícono genérico</SubmitButton>
            {iconUrl && (
              <button
                type="button"
                disabled={pending}
                onClick={() => {
                  const formData = new FormData();
                  formData.set("remove", "on");
                  send(formData);
                }}
                className="rounded border border-marca-noche/30 px-4 py-2 text-sm font-semibold text-marca-noche disabled:opacity-40"
              >
                Quitar
              </button>
            )}
          </div>
        </form>
      </div>
      <ErrorMessage message={error} />
    </section>
  );
}
