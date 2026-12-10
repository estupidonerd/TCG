"use client";

import { useEffect, useState } from "react";
import { useUser } from "@/components/providers/user-provider";
import { getDailyRound } from "./daily-api";
import { DAILY_STATUS_EVENT } from "./daily-events";

const RECHECK_MS = 10 * 60 * 1000;

// El puntico rojo del menú «Retos»: se enciende mientras el reto de hoy no esté
// completo. Consulta get_daily_round al montar, al volver a la pestaña y cada 10
// minutos (por si cambia el día con la página abierta); y la pantalla del reto le
// avisa en vivo cuando el jugador avanza o termina. Si hoy no hay reto, no se enciende.
export function DailyDot() {
  const { user } = useUser();
  const userId = user?.id ?? null;
  const [pending, setPending] = useState(false);

  useEffect(() => {
    if (!userId) {
      setPending(false);
      return;
    }
    let cancelled = false;
    async function check() {
      const result = await getDailyRound();
      if (cancelled) return;
      const status = result.data?.status;
      setPending(status === "not_started" || status === "in_progress");
    }
    void check();
    const onVisible = () => {
      if (document.visibilityState === "visible") void check();
    };
    const onStatus = (event: Event) => setPending(Boolean((event as CustomEvent<{ pending: boolean }>).detail?.pending));
    document.addEventListener("visibilitychange", onVisible);
    window.addEventListener(DAILY_STATUS_EVENT, onStatus);
    const id = window.setInterval(check, RECHECK_MS);
    return () => {
      cancelled = true;
      document.removeEventListener("visibilitychange", onVisible);
      window.removeEventListener(DAILY_STATUS_EVENT, onStatus);
      window.clearInterval(id);
    };
  }, [userId]);

  if (!pending) return null;
  return (
    <span
      role="img"
      aria-label="Tienes el reto de hoy sin completar"
      className="ml-1.5 inline-block h-2.5 w-2.5 rounded-full bg-primary"
    />
  );
}
