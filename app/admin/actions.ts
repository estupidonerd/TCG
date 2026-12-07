"use server";

import { requireAdmin } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";

export type AdminStats = {
  totalUsers: number;
  // Detalle de la tarjeta "Jugadores registrados" (todo con conteos, sin
  // descargar filas):
  newUsersLast7Days: number; // profiles.created_at en los últimos 7 días
  bannedUsers: number; // baneadas hoy (incluidas en totalUsers: su perfil existe)
  deletedAccounts: number; // filas de account_deletions (ya no están en totalUsers)
  totalCodes: number;
  redeemedCodes: number;
  cardsInCirculation: number;
  savedDecks: number;
  completedTrades: number;
};

// Todas las consultas son de conteo (o una suma calculada en la base): ninguna tabla nueva, solo lectura agregada vía
// service_role para no depender de qué políticas de RLS ve cada admin.
export async function getAdminStats(): Promise<AdminStats> {
  await requireAdmin();
  const admin = createAdminClient();

  const sevenDaysAgo = new Date(Date.now() - 7 * 24 * 60 * 60 * 1000).toISOString();
  // Misma regla que is_banned() en la base: baneada mientras current_date (UTC)
  // sea anterior a banned_until.
  const todayUtc = new Date().toISOString().slice(0, 10);

  const [
    { count: totalUsers },
    { count: totalCodes },
    { count: redeemedCodes },
    { data: cardsInCirculationRaw, error: circulationError },
    { count: savedDecks },
    { count: completedTrades },
    { count: newUsersLast7Days },
    { count: bannedUsers },
    { count: deletedAccounts },
  ] = await Promise.all([
    admin.from("profiles").select("*", { count: "exact", head: true }),
    admin.from("codes").select("*", { count: "exact", head: true }),
    admin.from("codes").select("*", { count: "exact", head: true }).gt("uses_count", 0),
    // Suma en la base (no descarga filas: Supabase entrega como máximo 1000).
    admin.rpc("admin_cards_in_circulation"),
    admin.from("decks").select("*", { count: "exact", head: true }),
    admin
      .from("trades")
      .select("*", { count: "exact", head: true })
      .eq("status", "aceptado"),
    admin
      .from("profiles")
      .select("*", { count: "exact", head: true })
      .gte("created_at", sevenDaysAgo),
    admin
      .from("profiles")
      .select("*", { count: "exact", head: true })
      .gt("banned_until", todayUtc),
    admin.from("account_deletions").select("*", { count: "exact", head: true }),
  ]);

  if (circulationError) {
    console.error("[admin] admin_cards_in_circulation:", circulationError.message);
  }
  const cardsInCirculation = Number(cardsInCirculationRaw ?? 0);

  return {
    totalUsers: totalUsers ?? 0,
    newUsersLast7Days: newUsersLast7Days ?? 0,
    bannedUsers: bannedUsers ?? 0,
    deletedAccounts: deletedAccounts ?? 0,
    totalCodes: totalCodes ?? 0,
    redeemedCodes: redeemedCodes ?? 0,
    cardsInCirculation,
    savedDecks: savedDecks ?? 0,
    completedTrades: completedTrades ?? 0,
  };
}
