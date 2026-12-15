"use client";

import { useEffect, useState } from "react";
import { useUser } from "@/components/providers/user-provider";
import { countPendingReveals } from "@/components/challenges/weekly/weekly-api";
import { WEEKLY_STATUS_EVENT } from "@/components/challenges/weekly/weekly-events";
import { useSeasonPending } from "@/components/challenges/seasons/use-season-pending";
import { getDailyRound } from "./daily-api";
import { DAILY_STATUS_EVENT } from "./daily-events";

const RECHECK_MS = 10 * 60 * 1000;

// El puntico rojo del menú «Retos»: se enciende mientras el reto de hoy no esté completo
// (si la pestaña Diario está activa) o mientras haya una entrega de la semana por revelar
// (si lo está la pestaña Semanal). Consulta al montar, al volver a la pestaña y cada 10
// minutos (por si cambia el día con la página abierta); y las pantallas le avisan en vivo
// cuando algo cambia. Si hoy no hay reto, el diario no lo enciende.
export function RetosDot({ daily, weekly, season = false }: { daily: boolean; weekly: boolean; season?: boolean }) {
  const { user } = useUser();
  const userId = user?.id ?? null;
  const [dailyPending, setDailyPending] = useState(false);
  const [weeklyPending, setWeeklyPending] = useState(false);
  // Tercer motivo: la temporada (premio sin ver o ventana de fin sin ver). Convive con los otros dos: el punto es uno solo.
  const seasonNews = useSeasonPending(season);

  useEffect(() => {
    if (!userId) {
      setDailyPending(false);
      setWeeklyPending(false);
      return;
    }
    let cancelled = false;
    async function check() {
      if (daily) {
        const result = await getDailyRound();
        if (cancelled) return;
        const status = result.data?.status;
        setDailyPending(status === "not_started" || status === "in_progress");
      }
      if (weekly) {
        const pending = await countPendingReveals();
        if (cancelled) return;
        setWeeklyPending(pending > 0);
      }
    }
    void check();
    const onVisible = () => {
      if (document.visibilityState === "visible") void check();
    };
    const onDaily = (event: Event) =>
      setDailyPending(Boolean((event as CustomEvent<{ pending: boolean }>).detail?.pending));
    const onWeekly = (event: Event) =>
      setWeeklyPending(Boolean((event as CustomEvent<{ pending: boolean }>).detail?.pending));
    document.addEventListener("visibilitychange", onVisible);
    window.addEventListener(DAILY_STATUS_EVENT, onDaily);
    window.addEventListener(WEEKLY_STATUS_EVENT, onWeekly);
    const id = window.setInterval(check, RECHECK_MS);
    return () => {
      cancelled = true;
      document.removeEventListener("visibilitychange", onVisible);
      window.removeEventListener(DAILY_STATUS_EVENT, onDaily);
      window.removeEventListener(WEEKLY_STATUS_EVENT, onWeekly);
      window.clearInterval(id);
    };
  }, [userId, daily, weekly]);

  const showDaily = daily && dailyPending;
  const showWeekly = weekly && weeklyPending;
  if (!showDaily && !showWeekly && !seasonNews) return null;
  return (
    <span
      role="img"
      aria-label={
        showDaily
          ? "Tienes el reto de hoy sin completar"
          : showWeekly
            ? "Tienes la carta de la semana por revelar"
            : "Tienes novedades de la temporada"
      }
      className="ml-1.5 inline-block h-2.5 w-2.5 rounded-full bg-primary"
    />
  );
}
