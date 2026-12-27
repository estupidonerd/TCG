import type { RedeemedCard } from "@/lib/supabase/types";

// Un nivel de una familia para el admin (una fila de medals).
export type AdminLevel = {
  id: string;
  name: string;
  value: number | null;
  level_order: number;
  starts_title_id: string | null;
  manual_name: string | null;
  description: string | null;
  reward_card_id: string | null;
  is_active: boolean;
  holders: number;
};

export type AdminFamily = {
  id: string;
  name: string;
  icon_url: string | null;
  visibility: MedalVisibility;
  rule_type: string | null;
  rule_params: Record<string, unknown>;
  is_active: boolean;
  sort_order: number;
  levels: AdminLevel[];
};

export type AdminTitle = {
  id: string;
  name: string;
  is_base: boolean;
  mark_url: string | null;
  color_token: string;
  color_hex: string | null;
  intensity: number;
  sort_order: number;
};

// El título que le toca a un nivel: el color del tinte y, en /medallas y la animación, la marca y el número del grupo.
export type MedalColor = { color_token: string; color_hex: string | null; intensity: number };
export type MedalStyle = MedalColor & { group_number: number; mark_url: string | null };

// Una medalla que el jugador tiene (get_my_medals). Nunca trae reglas, cartas ni notas.
export type PlayerMedal = {
  id: string;
  slug: string;
  name: string;
  description: string | null;
  icon_url: string | null;
  awarded_at: string;
  is_featured: boolean;
  // Familia y nivel (1.3.C). Nulo en una medalla sin familia.
  family_id: string | null;
  family_name: string | null;
  level_order: number;
} & MedalStyle;

export type MyMedals = {
  medals: PlayerMedal[];
  featured_medal_id: string | null;
  // Hay medallas por descubrir. No dice cuántas ni cuáles.
  has_more: boolean;
};

// Lo que muestra el chip del encabezado (get_my_medal_status().header).
export type HeaderMedal = { id: string; name: string; icon_url: string | null; is_featured: boolean } & MedalColor;

// Una medalla pendiente de mostrar (get_my_medal_status().unseen).
export type UnseenMedal = {
  id: string;
  name: string;
  description: string | null;
  icon_url: string | null;
  reward_card: RedeemedCard | null;
} & MedalStyle;

export type MedalStatus = { header: HeaderMedal | null; unseen: UnseenMedal[] };

// La medalla destacada de otro jugador (get_featured_medals).
export type FeaturedMedal = { user_id: string; medal_id: string; name: string; icon_url: string | null } & MedalColor;

// Una medalla de un jugador vista desde el admin (/admin/comunidad/usuarios).
export type AdminUserMedal = {
  medal_id: string;
  name: string;
  icon_url: string | null;
  is_automatic: boolean;
  is_active: boolean;
  awarded_at: string;
  note: string | null;
};

// Una medalla manual y activa que se puede otorgar desde /admin/comunidad/usuarios.
export type GivableMedal = { id: string; name: string; has_reward_card: boolean };

// En /medallas, para quien no la ha ganado: visible (con su progreso), secreta (solo el ícono) u oculta (no sale).
export type MedalVisibility = "visible" | "secreta" | "oculta";

// El siguiente nivel sin ganar de una familia (get_my_medal_catalog). Sin contador: value y target nulos.
export type PendingMedal = {
  family_name: string;
  name: string;
  description: string | null;
  icon_url: string | null;
  mark_url: string | null;
  group_number: number;
  value: number | null;
  target: number | null;
};

export type MedalCatalog = {
  awarded: number;
  families: PendingMedal[];
  // De una secreta sin ganar solo llegan el ícono y su posición.
  secrets: { order: number; icon_url: string | null }[];
  generic_icon_url: string | null;
};
