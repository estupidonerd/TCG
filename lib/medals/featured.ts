import type { PublicProfile } from "@/lib/supabase/types";
import type { FeaturedMedal } from "./types";

// Lo mínimo de un cliente de Supabase que hace falta aquí (el del servidor).
type RpcClient = { rpc: (fn: string, args: Record<string, unknown>) => PromiseLike<{ data: unknown; error: unknown }> };

const CHUNK = 300;

// Suma la medalla destacada de cada jugador a sus perfiles públicos, con get_featured_medals (la única forma de ver la
// de otros). Si la consulta falla (por ejemplo, la migración todavía no está en ese proyecto), los perfiles quedan como
// estaban: nunca rompe la pantalla.
export async function withFeaturedMedals(supabase: RpcClient, profiles: PublicProfile[]): Promise<PublicProfile[]> {
  if (profiles.length === 0) return profiles;
  const byUser = new Map<string, FeaturedMedal>();
  try {
    for (let i = 0; i < profiles.length; i += CHUNK) {
      const ids = profiles.slice(i, i + CHUNK).map((p) => p.id);
      const { data, error } = await supabase.rpc("get_featured_medals", { p_user_ids: ids });
      if (error) return profiles;
      for (const row of (data as FeaturedMedal[] | null) ?? []) byUser.set(row.user_id, row);
    }
  } catch {
    return profiles;
  }
  return profiles.map((p) => {
    const m = byUser.get(p.id);
    return m
      ? {
          ...p,
          featured_medal: { name: m.name, icon_url: m.icon_url, color_token: m.color_token, color_hex: m.color_hex, intensity: m.intensity },
        }
      : p;
  });
}
