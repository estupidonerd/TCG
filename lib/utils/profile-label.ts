import type { PublicProfile } from "@/lib/supabase/types";

// display_name suele venir vacío (no todos los perfiles lo cargan), así
// que se cae a player_code -- siempre existe y es único -- antes que al
// genérico "Jugador". Usado en cualquier lugar que muestre el perfil
// público de otro jugador (intercambios, contactos).
export function profileLabel(profile: PublicProfile | null | undefined): string {
  return profile?.display_name || profile?.player_code || "Jugador";
}

// Para intercambios: si la otra cuenta fue eliminada, «Cuenta eliminada» en vez
// del genérico «Jugador».
export const DELETED_ACCOUNT_LABEL = "Cuenta eliminada";

export function tradePartyLabel(
  profile: PublicProfile | null | undefined,
  deleted: boolean,
): string {
  return deleted ? DELETED_ACCOUNT_LABEL : profileLabel(profile);
}
