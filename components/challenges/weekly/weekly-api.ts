"use client";

import { createClient } from "@/lib/supabase/client";
import type { UseShieldResult, WeekState } from "@/lib/challenges/weekly/types";

// Llamadas a las funciones de la semana. Todo se valida en la base (el navegador solo manda el
// día que se quiere cubrir); aquí solo se separa el dato del error.
type Result<T> = { data: T; error: null } | { data: null; error: string };

async function call<T>(name: string, args?: Record<string, unknown>): Promise<Result<T>> {
  const { data, error } = await createClient().rpc(name, args);
  if (error) return { data: null, error: error.message || error.code || "error" };
  return { data: data as T, error: null };
}

export const getMyWeek = () => call<WeekState>("get_my_week");
export const coverDayWithShield = (day: string) => call<UseShieldResult>("use_shield", { p_day: day });
export const markWeeklyRevealSeen = (weekStart: string) =>
  call<boolean>("mark_weekly_reveal_seen", { p_week_start: weekStart });

// ¿Hay alguna entrega sin revelar? Es una lectura barata de las propias filas (RLS): se usa
// para el puntico del menú y para decidir si vale la pena pedir la semana completa.
export async function countPendingReveals(): Promise<number> {
  const { count, error } = await createClient()
    .from("weekly_claims")
    .select("week_start", { count: "exact", head: true })
    .is("revealed_at", null);
  if (error) return 0;
  return count ?? 0;
}
