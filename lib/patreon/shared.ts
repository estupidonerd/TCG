// Patreon (2.16.B): lo que comparten el jugador y el admin. Puro, sin React ni red.

export const PATRON_TIERS = ["gratis", "iniciado", "acolito", "heraldo"] as const;
export type PatronTier = (typeof PATRON_TIERS)[number];

export const TIER_LABELS: Record<PatronTier, string> = {
  gratis: "Gratis",
  iniciado: "Iniciado",
  acolito: "Acólito",
  heraldo: "Heraldo",
};

export function isTier(value: unknown): value is PatronTier {
  return typeof value === "string" && (PATRON_TIERS as readonly string[]).includes(value);
}

export function tierLabel(value: string | null | undefined): string {
  return isTier(value) ? TIER_LABELS[value] : "Ninguno";
}

// Por qué algo está en «Por resolver», como lo lee el admin.
const ADMIN_REASONS: Record<string, string> = {
  conflicto: "Conflicto: dos cuentas reclaman el mismo correo",
  no_csv: "El correo no aparece en el CSV",
  moneda_distinta: "Paga en una moneda distinta de USD",
  tier_desconocido: "Nivel de Patreon desconocido y sin monto válido",
  correo_bloqueado: "El correo está bloqueado en otra cuenta",
  marcado_sin_verificar: "Marcado como Patreon sin verificar",
};

export function adminReason(reason: string | null | undefined): string {
  return (reason && ADMIN_REASONS[reason]) || "Por revisar";
}

// Lo que devuelve my_patron_status().
export type PatronStatus = {
  state: "none" | "pending" | "conflict" | "review" | "rejected" | "patron";
  tier: PatronTier | null;
  // Nulo: no hay botón.
  url: string | null;
  message: string;
  name: string | null;
  email: string | null;
  account_email: string | null;
  // Con fecha: rechazada hace menos de 3 días; ese día puede reintentar.
  retry_day: string | null;
  corrections_left: number;
  next_pack_day: string | null;
  stored: number;
  popup: "conflict" | "discord_rejected" | null;
};
