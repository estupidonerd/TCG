"use client";

import { useSeasonPending } from "./use-season-pending";

// El puntico rojo de la subpestaña Temporada (en el segundo renglón del menú de Arcade).
export function SeasonDot() {
  const pending = useSeasonPending(true);
  if (!pending) return null;
  return (
    <span
      role="img"
      aria-label="Tienes novedades de la temporada"
      className="ml-1.5 inline-block h-2 w-2 rounded-full bg-primary align-middle"
    />
  );
}
