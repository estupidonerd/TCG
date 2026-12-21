import type { RedeemedCard } from "@/lib/supabase/types";
import type { MedalRule } from "./rules";

// Una fila del catálogo para el admin (medals + cuántos jugadores la tienen + el nombre de su carta).
export type AdminMedal = {
  id: string;
  slug: string;
  name: string;
  description: string | null;
  icon_url: string | null;
  is_automatic: boolean;
  auto_rule: MedalRule | null;
  reward_card_id: string | null;
  reward_card_name: string | null;
  is_active: boolean;
  sort_order: number;
  holders: number;
};

// Una medalla que el jugador tiene (get_my_medals). Nunca trae reglas, cartas ni notas.
export type PlayerMedal = {
  id: string;
  slug: string;
  name: string;
  description: string | null;
  icon_url: string | null;
  awarded_at: string;
  is_featured: boolean;
};

export type MyMedals = {
  medals: PlayerMedal[];
  featured_medal_id: string | null;
  // Hay medallas por descubrir. No dice cuántas ni cuáles.
  has_more: boolean;
};

// Lo que muestra el chip del encabezado (get_my_medal_status().header).
export type HeaderMedal = { id: string; name: string; icon_url: string | null; is_featured: boolean };

// Una medalla pendiente de mostrar (get_my_medal_status().unseen).
export type UnseenMedal = {
  id: string;
  name: string;
  description: string | null;
  icon_url: string | null;
  reward_card: RedeemedCard | null;
};

export type MedalStatus = { header: HeaderMedal | null; unseen: UnseenMedal[] };

// La medalla destacada de otro jugador (get_featured_medals).
export type FeaturedMedal = { user_id: string; medal_id: string; name: string; icon_url: string | null };

// Una medalla de un jugador vista desde el admin (/admin/usuarios).
export type AdminUserMedal = {
  medal_id: string;
  name: string;
  icon_url: string | null;
  is_automatic: boolean;
  is_active: boolean;
  awarded_at: string;
  note: string | null;
};

// Una medalla manual y activa que se puede otorgar desde /admin/usuarios.
export type GivableMedal = { id: string; name: string; has_reward_card: boolean };
