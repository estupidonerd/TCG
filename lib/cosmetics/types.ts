// Cosméticos del jugador (2.10): skins (cover + mat) y dorsos. Tipos de lo que devuelven las funciones de la base
// (get_my_cosmetics, admin_list_cosmetics, buy_shop_item…). Ver supabase/migrations/20261104000000_cosmetics.sql.

export type CosmeticKind = "skin" | "back";

// Un cosmético tal como lo ve su dueño (cosmetic_player_json).
export type PlayerCosmetic = {
  id: string;
  kind: CosmeticKind;
  name: string;
  description: string | null;
  cover_url: string | null;
  mat_url: string | null;
  back_url: string | null;
  preview_url: string | null;
};

// get_my_cosmetics(): lo que tiene, lo equipado y si tiene algo de cada tipo. Solo cuenta lo activo y solo si los
// cosméticos están encendidos.
export type MyCosmetics = {
  enabled: boolean;
  owned: PlayerCosmetic[];
  equipped: { skin: PlayerCosmetic | null; back: PlayerCosmetic | null };
  has_skin: boolean;
  has_back: boolean;
};

// Lo equipado, listo para pintar (lo que usan el dorso, el mat y el cover).
export type EquippedCosmetics = {
  coverUrl: string | null;
  matUrl: string | null;
  backUrl: string | null;
};

export const NO_COSMETICS: EquippedCosmetics = { coverUrl: null, matUrl: null, backUrl: null };

// Lo mínimo de un cosmético para avisar «Además recibiste: …» (cosmetic_brief_json).
export type CosmeticBrief = { id: string; kind: CosmeticKind; name: string; preview_url: string | null };

// Un cosmético en la pantalla del admin (admin_list_cosmetics).
export type AdminCosmetic = {
  id: string;
  kind: CosmeticKind;
  name: string;
  description: string | null;
  cover_url: string | null;
  mat_url: string | null;
  back_url: string | null;
  preview_url: string | null;
  active: boolean;
  created_at: string;
  // Cuántos jugadores lo tienen (para la confirmación de borrar).
  owners: number;
  // Su artículo de la tienda, si tiene precio.
  item: {
    id: string;
    price: number;
    active: boolean;
    global_stock: number | null;
    global_sold: number;
    per_user_limit: number | null;
    per_user_period: string | null;
    sort_order: number;
    purchases: number;
  } | null;
  // De qué legendaria es extra (si lo es).
  extra_of: { item_id: string; title: string }[] | null;
};

export type AdminCosmetics = { enabled: boolean; cosmetics: AdminCosmetic[] };

// El extra de una legendaria visto por el admin (legendary_extra_json).
export type LegendaryExtra = {
  skin: { id: string; name: string; active: boolean; cover_url: string | null; mat_url: string | null } | null;
  back: { id: string; name: string; active: boolean; back_url: string | null } | null;
  // Solo informativo: el ciclo ya tiene compras (el extra se puede cambiar igual; solo lo recibe quien compre después).
  locked: boolean;
};
