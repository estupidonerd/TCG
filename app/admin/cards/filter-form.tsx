"use client";

import type { ChangeEvent, ReactNode } from "react";

// Formulario de filtros del listado: al cambiar cualquier lista desplegable se
// aplica solo (además del botón «Filtrar»). El buscador de texto no se aplica
// al escribir (recargaría con cada letra): se aplica con Enter o con «Filtrar».
export function AutoFilterForm({ className, children }: { className?: string; children: ReactNode }) {
  const handleChange = (event: ChangeEvent<HTMLFormElement>) => {
    if (event.target instanceof HTMLSelectElement) {
      event.currentTarget.requestSubmit();
    }
  };

  return (
    <form method="get" className={className} onChange={handleChange}>
      {children}
    </form>
  );
}
