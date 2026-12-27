"use client";

import { useState, type ReactNode } from "react";
import { useRouter } from "next/navigation";

// Botón «Crear códigos nuevos» que muestra el formulario de creación de siempre
// (sin cambiarlo). Al cerrarlo se recarga la lista para que aparezca el lote nuevo.
export function CreateCodesToggle({ children }: { children: ReactNode }) {
  const router = useRouter();
  const [open, setOpen] = useState(false);

  if (!open) {
    return (
      <div>
        <button
          type="button"
          onClick={() => setOpen(true)}
          className="rounded bg-marca-rojo px-4 py-2 text-sm font-semibold text-marca-claro transition-opacity hover:opacity-90"
        >
          Crear códigos nuevos
        </button>
      </div>
    );
  }

  return (
    <section aria-labelledby="crear-codigos" className="flex flex-col gap-3 rounded-lg border border-marca-noche/10 bg-white p-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h2 id="crear-codigos" className="text-lg">
          Crear códigos nuevos
        </h2>
        <button
          type="button"
          onClick={() => {
            setOpen(false);
            router.refresh();
          }}
          className="rounded border border-marca-noche/20 px-3 py-1.5 text-sm font-semibold text-marca-noche hover:bg-marca-noche/5"
        >
          Cerrar
        </button>
      </div>
      {children}
    </section>
  );
}
