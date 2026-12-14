"use server";

import { revalidatePath } from "next/cache";
import { arcadePath } from "@/lib/challenges/routes";
import { requireAdmin } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { adminForgeError, parseForgeSettings, parseSimulation } from "@/lib/forge/admin";
import type { ForgeSimulation } from "@/lib/forge/types";

export type ForgeActionResult = { ok: true } | { ok: false; error: string };
export type SimulationResult = { ok: true; data: ForgeSimulation } | { ok: false; error: string };

// Guarda los ajustes de la forja (cartas, copias que se conservan, pesos, bonos, topes, umbrales
// de los medidores) y las monedas de consuelo por rareza. La base vuelve a revisar todo.
export async function saveForgeSettings(values: unknown): Promise<ForgeActionResult> {
  await requireAdmin();
  const parsed = parseForgeSettings(values);
  if (!parsed.ok) return { ok: false, error: parsed.error };
  const s = parsed.value;

  const admin = createAdminClient();
  const { error } = await admin
    .from("game_settings")
    .update({
      forge_min_cards: s.minCards,
      forge_max_cards: s.maxCards,
      forge_keep_copies: s.keepCopies,
      forge_odds: s.odds,
    })
    .eq("id", true);
  if (error) return { ok: false, error: "No se pudo guardar. Intenta de nuevo." };

  for (const [rarity, coins] of Object.entries(s.consolation)) {
    const { error: consolationError } = await admin
      .from("forge_consolation_values")
      .update({ coins })
      .eq("rarity", rarity);
    if (consolationError) return { ok: false, error: "No se pudieron guardar las monedas de consuelo." };
  }

  revalidatePath("/admin/retos/forja");
  revalidatePath(arcadePath("forja"));
  return { ok: true };
}

// Simula forjas con esas cartas SIN tocar ningún dato (sirve para calibrar los pesos).
export async function runForgeSimulation(cards: unknown, runs: unknown): Promise<SimulationResult> {
  await requireAdmin();
  const parsed = parseSimulation(cards, runs);
  if (!parsed.ok) return { ok: false, error: parsed.error };

  const admin = createAdminClient();
  const { data, error } = await admin.rpc("admin_forge_simulate", {
    p_inputs: parsed.value.inputs,
    p_runs: parsed.value.runs,
  });
  if (error || !data) return { ok: false, error: adminForgeError(error?.message) };
  return { ok: true, data: data as ForgeSimulation };
}
