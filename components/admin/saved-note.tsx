"use client";

import { useCallback, useEffect, useRef, useState } from "react";

// Para lo que se guarda al tocarlo (interruptores, sin botón): «Guardado» un momento. El error se muestra aparte.
export function useSavedNote() {
  const [saved, setSaved] = useState(false);
  const timer = useRef<number | null>(null);

  useEffect(() => () => {
    if (timer.current !== null) window.clearTimeout(timer.current);
  }, []);

  const flash = useCallback(() => {
    setSaved(true);
    if (timer.current !== null) window.clearTimeout(timer.current);
    timer.current = window.setTimeout(() => setSaved(false), 2500);
  }, []);

  return { saved, flash, clear: useCallback(() => setSaved(false), []) };
}

// Siempre está en la página (vacío) para que un lector de pantalla anuncie el cambio.
export function SavedNote({ show }: { show: boolean }) {
  return (
    <span role="status" className="text-xs font-bold text-marca-violeta">
      {show ? "Guardado" : ""}
    </span>
  );
}
