// Forja de cartas: tipos de lo que devuelven las funciones de la base (get_my_forge_cards,
// get_my_forge_items, get_forge_preview, forge_cards, admin_forge_simulate, admin_forge_stats,
// admin_list_forge_items). Ver supabase/migrations/20261021000000_forge.sql y 20261110000000_forge_items.sql.
import type { RedeemedCard } from "@/lib/supabase/types";

// Una carta que el jugador puede forjar: los datos de siempre más cuántas copias le sobran.
export type ForgeCard = RedeemedCard & { available: number };

export type ForgeLevel = "bajas" | "medias" | "altas";

// Un objeto de forja: «segura» quita el fallo; «boost» sube la probabilidad de un resultado.
export type ForgeItemMode = "safe" | "boost";
export type ForgeItemTarget = "rare" | "epic" | "variant" | "legendary";

export type ForgeItemInfo = {
  id: string;
  name: string;
  image_url: string | null;
  mode: ForgeItemMode;
  target: ForgeItemTarget | null;
  // Boost de rara, épica o variante.
  multiplier: number | null;
  // Boost de legendaria: puntos de probabilidad.
  points: number | null;
};

// Un objeto que el jugador tiene (get_my_forge_items).
export type ForgeItem = ForgeItemInfo & { quantity: number };

export type ForgeItemReason =
  | "sin_fallo"
  | "sin_comun"
  | "sin_variante"
  | "sin_resultado"
  | "fallo_en_piso"
  | "sin_legendaria";

// Si un objeto se puede usar con las cartas puestas y si el boost ya llegó al máximo por el piso.
export type ForgeItemStatus = { id: string; usable: boolean; reason: ForgeItemReason | null; maxed: boolean };

export type ForgePreview = {
  has_variant: boolean;
  rare_level: ForgeLevel;
  epic_level: ForgeLevel;
  // Con el objeto elegido: no puede fallar (forja segura) / puede salir una legendaria.
  guaranteed: boolean;
  legendary_chance: boolean;
  item: ForgeItemStatus | null;
  items: ForgeItemStatus[];
  total: number;
  min: number;
  max: number;
  can_forge: boolean;
};

export type ForgeOutcome = "variant" | "rare" | "epic" | "fail" | "common" | "legendary";

export type ForgeResult = {
  run_id: string;
  outcome: ForgeOutcome;
  card: RedeemedCard | null;
  coins_returned: number;
  item: { id: string; name: string } | null;
  item_left: number | null;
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
  item: ForgeItemStatus | null;
  // Las expansiones de las que saldría la común (forja segura) y la legendaria (si hay empate, al azar entre ellas).
  common_sets: string[];
  legendary_sets: string[];
};

export type ForgeStats = {
  days: {
    day: string;
    forges: number;
    items: number;
    cards: number;
    variant: number;
    rare: number;
    epic: number;
    common: number;
    legendary: number;
    fail: number;
  }[];
  outcomes: Record<ForgeOutcome, number> & { total: number };
  items: { name: string; forges: number; fail: number }[];
  top_players: { player: string; forges: number; cards: number }[];
};

// Un objeto del catálogo en la pantalla del admin (admin_list_forge_items).
export type AdminForgeItem = ForgeItemInfo & {
  item_key: string;
  max_quantity: number | null;
  active: boolean;
  holders: number;
  units: number;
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
  // Piso, en puntos porcentuales, que un boost no puede bajar del fallo.
  failFloor: number;
  odds: ForgeOdds;
  consolation: { comun: number; rara: number; epica: number; legendaria: number };
};
