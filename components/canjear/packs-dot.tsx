"use client";

import { usePacksPending } from "@/components/challenges/use-pending";

// Los punticos rojos de «Colección» (menú) y «Canjear» (su subpestaña) cuando hay un sobre automático listo. Comparten
// la consulta con usePending.
export function PacksDot({ small = false }: { small?: boolean }) {
  if (!usePacksPending(true)) return null;
  return (
    <span
      role="img"
      aria-label="Tienes sobres listos para abrir"
      className={`ml-1.5 inline-block rounded-full bg-primary ${small ? "h-2 w-2 align-middle" : "h-2.5 w-2.5"}`}
    />
  );
}
