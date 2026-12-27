"use server";

import { ADMIN } from "@/lib/admin/routes";
import { revalidatePath } from "next/cache";
import { arcadePath } from "@/lib/challenges/routes";
import { requireAdmin } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { adminDailyError, parseDailySettings, parseDay } from "@/lib/challenges/daily/admin";

export type DailyActionResult = { ok: true } | { ok: false; error: string };

// Guarda los ajustes del reto diario. Valen para las rondas que todavía no se hayan
// armado: la de hoy, si ya existe, no cambia (para eso está «Regenerar»).
export async function saveDailySettings(values: unknown): Promise<DailyActionResult> {
  await requireAdmin();
  const parsed = parseDailySettings(values);
  if (!parsed.ok) return { ok: false, error: parsed.error };
  const s = parsed.settings;

  const admin = createAdminClient();
  const { error } = await admin
    .from("game_settings")
    .update({
      daily_question_count: s.questionCount,
      daily_coins_per_correct: s.coinsPerCorrect,
      daily_perfect_bonus: s.perfectBonus,
      daily_seconds_per_question: s.secondsPerQuestion,
      daily_seconds_extra_long: s.secondsExtraLong,
      daily_kind_weights: s.weights,
    })
    .eq("id", true);
  if (error) return { ok: false, error: "No se pudo guardar. Intenta de nuevo." };

  revalidatePath(ADMIN.diario);
  revalidatePath(arcadePath("diario"));
  return { ok: true };
}

// Genera (o vuelve a generar) la ronda de un día. La base solo lo permite de hoy a
// 30 días adelante y mientras nadie la haya empezado.
export async function regenerateDailyRound(day: unknown): Promise<DailyActionResult> {
  await requireAdmin();
  const clean = parseDay(day);
  if (!clean) return { ok: false, error: "Ese día no es válido." };

  const admin = createAdminClient();
  const { data, error } = await admin.rpc("admin_regenerate_round", { p_day: clean });
  if (error) return { ok: false, error: adminDailyError(error.message) };
  if (data && typeof data === "object" && (data as { exists?: boolean }).exists === false) {
    return { ok: false, error: "No hay datos del podcast suficientes para armar preguntas ese día." };
  }

  revalidatePath(ADMIN.diario);
  return { ok: true };
}
