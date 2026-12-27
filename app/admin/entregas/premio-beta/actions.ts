"use server";

import { ADMIN } from "@/lib/admin/routes";
import { revalidatePath } from "next/cache";
import { requireAdmin } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { parseParams, type RewardParams } from "@/lib/beta/reward";
import type { Preview, Summary } from "./types";

type Result<T> = { ok: true; value: T } | { ok: false; error: string };

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const CONFIRM_WORD = "PREMIO";

const args = (packTypeId: string | null, params: RewardParams) => ({
  p_pack_type_id: packTypeId,
  p_cards_per_pack: params.cardsPerPack,
  p_coins_per_leftover: params.perLeftover,
  p_base_coins: params.base,
  p_base_coins_legendary: params.baseLegendary,
});

// Solo lee: lo que pasaría con ese tipo de sobre y esos parámetros.
export async function previewReward(packTypeId: string, raw: RewardParams): Promise<Result<Preview>> {
  await requireAdmin();
  const params = parseParams(raw);
  if (!params) return { ok: false, error: "Revisa los parámetros: números enteros, cartas por sobre desde 1." };
  const admin = createAdminClient();
  const { data, error } = await admin.rpc("beta_reward_preview", args(UUID_RE.test(packTypeId) ? packTypeId : null, params));
  if (error) return { ok: false, error: error.message };
  return { ok: true, value: data as Preview };
}

export async function setArmed(armed: boolean): Promise<Result<boolean>> {
  await requireAdmin();
  const admin = createAdminClient();
  const { error } = await admin.from("game_settings").update({ beta_reward_armed: armed === true }).eq("id", true);
  if (error) return { ok: false, error: "No se pudo cambiar el interruptor. Intenta de nuevo." };
  revalidatePath(ADMIN.premioBeta);
  return { ok: true, value: armed === true };
}

export async function runReward(packTypeId: string, raw: RewardParams, confirmation: string): Promise<Result<Summary>> {
  const { user } = await requireAdmin();
  if (confirmation !== CONFIRM_WORD) return { ok: false, error: `Para ejecutar, escribe la palabra ${CONFIRM_WORD}.` };
  const params = parseParams(raw);
  if (!params) return { ok: false, error: "Revisa los parámetros." };
  if (!UUID_RE.test(packTypeId)) return { ok: false, error: "Elige el tipo de sobre." };
  const admin = createAdminClient();
  const { data, error } = await admin.rpc("beta_reward_run", { p_admin_id: user.id, ...args(packTypeId, params) });
  // La base lo deshace todo si algo falla: el mensaje dice qué fue.
  if (error) return { ok: false, error: error.message };
  revalidatePath(ADMIN.premioBeta);
  return { ok: true, value: data as Summary };
}
