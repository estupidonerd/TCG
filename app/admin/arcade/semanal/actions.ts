"use server";

import { ADMIN } from "@/lib/admin/routes";
import { revalidatePath } from "next/cache";
import { arcadePath } from "@/lib/challenges/routes";
import { requireAdmin } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { adminWeeklyError, parseCardId, parseWeekStart, parseWeeklyBonus } from "@/lib/challenges/weekly/admin";

export type WeeklyActionResult = { ok: true } | { ok: false; error: string };

// Guarda el bono de monedas que acompaña a la carta de la semana (0 = solo la carta). Vale para
// las entregas que se hagan desde ahora.
export async function saveWeeklyBonus(value: unknown): Promise<WeeklyActionResult> {
  await requireAdmin();
  const parsed = parseWeeklyBonus(value);
  if (!parsed.ok) return { ok: false, error: parsed.error };

  const admin = createAdminClient();
  const { error } = await admin
    .from("game_settings")
    .update({ weekly_streak_bonus_credits: parsed.bonus })
    .eq("id", true);
  if (error) return { ok: false, error: "No se pudo guardar. Intenta de nuevo." };

  revalidatePath(ADMIN.semanal);
  revalidatePath(arcadePath("semanal"));
  return { ok: true };
}

// Fija la carta de una semana, o la vuelve a elegir al azar (cardId nulo). La base rechaza
// semanas pasadas, semanas que ya tienen entregas, variantes y cartas ocultas.
export async function setWeeklyCard(week: unknown, cardId: unknown): Promise<WeeklyActionResult> {
  await requireAdmin();
  const weekStart = parseWeekStart(week);
  if (!weekStart) return { ok: false, error: "Esa semana no es válida." };
  const card = parseCardId(cardId);
  if (!card.ok) return { ok: false, error: "Esa carta no es válida." };

  const admin = createAdminClient();
  const { error } = await admin.rpc("admin_set_weekly_card", { p_week_start: weekStart, p_card_id: card.cardId });
  if (error) return { ok: false, error: adminWeeklyError(error.message) };

  revalidatePath(ADMIN.semanal);
  revalidatePath(arcadePath("semanal"));
  return { ok: true };
}
