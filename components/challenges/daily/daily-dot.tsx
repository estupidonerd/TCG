"use client";

import { useSeasonPending } from "@/components/challenges/seasons/use-season-pending";
import { useDailyPending, useWeeklyPending } from "@/components/challenges/use-pending";

// El puntico rojo del menú «Retos»: se enciende mientras el reto de hoy no esté completo
// (si la pestaña Diario está activa) o mientras haya una entrega de la semana por revelar
// (si lo está la pestaña Semanal) o novedades de la temporada. Lo del diario y la semana se
// comparte con los punticos de sus subpestañas (ver use-pending). Si hoy no hay reto, el
// diario no lo enciende.
export function RetosDot({ daily, weekly, season = false }: { daily: boolean; weekly: boolean; season?: boolean }) {
  const dailyPending = useDailyPending(daily);
  const weeklyPending = useWeeklyPending(weekly);
  // Tercer motivo: la temporada (premio sin ver o ventana de fin sin ver). Convive con los otros dos: el punto es uno solo.
  const seasonNews = useSeasonPending(season);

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
