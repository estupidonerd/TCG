import "server-only";
import type { SupabaseClient } from "@supabase/supabase-js";
import { NO_CHALLENGES, parseTabsEnabled, type ChallengesConfig } from "./types";

// Nombre del menú y pestañas activas. Si no se puede leer (por ejemplo, la
// migración todavía no se corrió en ese proyecto), todo queda apagado: el menú
// no muestra el elemento y /retos da 404, en vez de romper el resto del juego.
export async function getChallengesConfig(supabase: SupabaseClient): Promise<ChallengesConfig> {
  const { data, error } = await supabase
    .from("game_settings")
    .select("challenges_tab_label, challenges_tabs_enabled")
    .eq("id", true)
    .single();
  if (error || !data) {
    if (error) console.error("[retos] No se pudo leer la configuración:", error.code, error.message);
    return NO_CHALLENGES;
  }
  const label = typeof data.challenges_tab_label === "string" ? data.challenges_tab_label.trim() : "";
  return { label, enabled: parseTabsEnabled(data.challenges_tabs_enabled) };
}
