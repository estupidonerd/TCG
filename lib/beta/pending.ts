import type { SupabaseClient } from "@supabase/supabase-js";
import type { AccessMode } from "@/lib/access/constants";
import { BETA_REWARD_KEY, shouldShowRewardPopup, type PlayerReward } from "./reward";

// El premio que falta por mostrar, o null. Si algo falla (la migración no está), no se muestra nada. Mientras el premio
// no se ejecute, nadie tiene registro y solo cuesta esta primera consulta.
export async function getPendingBetaReward(supabase: SupabaseClient, accessMode: AccessMode): Promise<PlayerReward | null> {
  const { data, error } = await supabase.rpc("player_beta_reward");
  if (error || !data) return null;
  const [{ data: seen, error: seenError }, { data: now }] = await Promise.all([
    supabase.rpc("has_seen_notice", { p_key: BETA_REWARD_KEY }),
    // La hora del juego: en Pruebas se puede adelantar el reloj.
    supabase.rpc("game_now"),
  ]);
  const show = shouldShowRewardPopup({ accessMode, now: (now as string | null) ?? null, seen: seenError ? null : Boolean(seen) });
  return show ? (data as PlayerReward) : null;
}
