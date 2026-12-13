// Forja de cartas: tipos de lo que devuelven las funciones de la base (get_my_forge_cards,
// get_forge_preview, forge_cards, admin_forge_simulate, admin_forge_stats). Ver
// supabase/migrations/20261021000000_forge.sql.
import type { RedeemedCard } from "@/lib/supabase/types";

// Una carta que el jugador puede forjar: los datos de siempre más cuántas copias le sobran.
export type ForgeCard = RedeemedCard & { available: number };

export type ForgeLevel = "bajas" | "medias" | "altas";

export type ForgePreview = {
  has_variant: boolean;
  rare_level: ForgeLevel;
  epic_level: ForgeLevel;
  // ¿Todavía tiene la forja gratis de hoy?
  free_available: boolean;
  // Fichas de «forja extra».
  tokens: number;
  total: number;
  min: number;
  max: number;
  can_forge: boolean;
};

export type ForgeOutcome = "variant" | "rare" | "epic" | "fail";

export type ForgeResult = {
  run_id: string;
  outcome: ForgeOutcome;
  card: RedeemedCard | null;
  coins_returned: number;
  used_extra: boolean;
  extra_forges_left: number;
};

// Lo que el admin ve del simulador y de las estadísticas.
export type ForgeSimulation = {
  runs: number;
  counts: Record<ForgeOutcome, number>;
  weights: Record<ForgeOutcome, number>;
  probabilities: Record<ForgeOutcome, number>;
  has_variant: boolean;
  candidates: { card_id: string; weight: number }[];
  cards: number;
};

export type ForgeStats = {
  days: {
    day: string;
    forges: number;
    extra: number;
    cards: number;
    variant: number;
    rare: number;
    epic: number;
    fail: number;
  }[];
  outcomes: { variant: number; rare: number; epic: number; fail: number; total: number };
  top_players: { player: string; forges: number; cards: number }[];
};

// Los ajustes de la forja tal como los edita el admin.
export type ForgeOdds = {
  weights: { fail: number; variant: number; rare: number; epic: number };
  per_copy: {
    rare_card: { rare: number; epic: number };
    epic_card: { rare: number; epic: number };
    variant_no_other: { rare: number; epic: number };
  };
  per_extra_card: { rare: number; epic: number };
  caps: { rare: number; epic: number };
  levels: { rare: { medias: number; altas: number }; epic: { medias: number; altas: number } };
};

export type ForgeSettings = {
  minCards: number;
  maxCards: number;
  keepCopies: number;
  odds: ForgeOdds;
  consolation: { comun: number; rara: number; epica: number; legendaria: number };
};
