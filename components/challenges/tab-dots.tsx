"use client";

import { useDailyPending, useWeeklyPending } from "./use-pending";

// Los punticos rojos de las subpestañas Diario y Semanal (el segundo renglón del menú de Arcade), con las mismas
// condiciones que encienden el del menú.
function TabDot({ label }: { label: string }) {
  return <span role="img" aria-label={label} className="ml-1.5 inline-block h-2 w-2 rounded-full bg-primary align-middle" />;
}

export function DailyTabDot() {
  return useDailyPending(true) ? <TabDot label="Tienes el reto de hoy sin completar" /> : null;
}

export function WeeklyTabDot() {
  return useWeeklyPending(true) ? <TabDot label="Tienes la carta de la semana por revelar" /> : null;
}
