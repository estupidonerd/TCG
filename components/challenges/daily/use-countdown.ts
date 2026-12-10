"use client";

import { useEffect, useRef, useState } from "react";

// Cuenta regresiva hasta `deadline` (milisegundos de Date.now(), no de un reloj que
// se pause: si el celular duerme la pestaña, al volver el tiempo ya pasó). El reloj
// de verdad es el de la base; esto solo lo muestra y avisa UNA vez cuando llega a 0.
// Devuelve los segundos que quedan (con decimales), o null si no hay límite.
export function useCountdown(deadline: number | null, onExpire: () => void): number | null {
  const [left, setLeft] = useState<number | null>(deadline === null ? null : Math.max(0, (deadline - Date.now()) / 1000));
  const expireRef = useRef(onExpire);
  useEffect(() => {
    expireRef.current = onExpire;
  });

  useEffect(() => {
    if (deadline === null) {
      setLeft(null);
      return;
    }
    let fired = false;
    const tick = () => {
      const remaining = Math.max(0, (deadline - Date.now()) / 1000);
      setLeft(remaining);
      if (remaining <= 0 && !fired) {
        fired = true;
        expireRef.current();
      }
    };
    tick();
    const id = window.setInterval(tick, 200);
    // Al volver a la pestaña se recalcula de una vez, sin esperar al siguiente tick.
    const onVisible = () => {
      if (document.visibilityState === "visible") tick();
    };
    document.addEventListener("visibilitychange", onVisible);
    return () => {
      window.clearInterval(id);
      document.removeEventListener("visibilitychange", onVisible);
    };
  }, [deadline]);

  return left;
}
