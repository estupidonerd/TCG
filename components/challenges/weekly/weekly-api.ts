"use client";

import { createClient } from "@/lib/supabase/client";
import type { WeekState } from "@/lib/challenges/weekly/types";

// Llamadas a las funciones de la semana. Todo se decide en la base (los escudos se usan solos al
// pedir la semana); aquí solo se separa el dato del error.
type Result<T> = { data: T; error: null } | { data: null; error: string };

async function call<T>(name: string, args?: Record<string, unknown>): Promise<Result<T>> {
  const { data, error } = await createClient().rpc(name, args);
  if (error) return { data: null, error: error.message || error.code || "error" };
  return { data: data as T, error: null };
}

export const getMyWeek = () => call<WeekState>("get_my_week");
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

// Los días que un escudo cubrió (las propias filas, por RLS) desde un día en adelante, del más
// viejo al más nuevo. Si no se pueden leer, la lista queda vacía.
export async function listShieldDays(fromDay: string): Promise<string[]> {
  const { data, error } = await createClient()
    .from("shield_uses")
    .select("day")
    .gte("day", fromDay)
    .order("day");
  if (error || !data) return [];
  return data.map((row) => String(row.day));
}
