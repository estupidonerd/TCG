// Temporadas: tipos de lo que devuelven las funciones de la base (get_my_season_progress,
// get_my_past_seasons y las admin_*). Ver supabase/migrations/20261027000000_seasons.sql.
import type { RedeemedCard } from "@/lib/supabase/types";

export type SeasonMode = "ritmo" | "temporada";
export type BandReason = "pocos_jugadores" | "sin_monedas" | "sin_franja";

// El premio personalizado. «configured: true» solo si el admin lo hizo visible; si no, el jugador recibe el cofre de adorno.
export type SeasonPrize =
  | { configured: false; chest_image_url: string | null }
  | { configured: true; image_url: string | null; text: string; winners_count: number; seen: boolean };

export type SeasonWinner = { rank: number; display_name: string };

export type SeasonAnnouncement = {
  text: string | null;
  announced_at: string;
  winners: SeasonWinner[];
  // El premio personalizado de la temporada anunciada, si es visible (se revela como el de la temporada en curso).
  prize: Extract<SeasonPrize, { configured: true }> | null;
  is_winner: boolean;
  my_prize_card: RedeemedCard | null;
};

// Qué le tocó al jugador en una temporada anunciada: salir en la lista, el premio personalizado y una carta del top 10.
export type SeasonAwards = { listed: boolean; prize: boolean; card: boolean };

export type PreviousSeason = {
  id: string;
  name: string;
  cover_url: string | null;
  ended_at: string;
  announced: boolean;
  my_final: { total: number; band: string | null };
  // ¿Le toca ver la ventana emergente de fin de temporada? (anunciada, jugó y no la ha visto)
  end_window: boolean;
  // Nulo mientras no se anuncien los ganadores.
  my_awards: SeasonAwards | null;
  // Solo durante season_announcement_days después del anuncio.
  announcement?: SeasonAnnouncement;
};

export type NextSeason = {
  name: string;
  cover_url: string | null;
  starts_at: string;
  cards_prize: boolean;
  prize_configured: boolean;
  prize_image_url: string | null;
  prize_text: string | null;
  chest_image_url: string | null;
};

export type SeasonProgress = {
  season: {
    id: string;
    name: string;
    cover_url: string | null;
    starts_at: string;
    ends_at: string | null;
    days_left: number | null;
    seconds_left: number | null;
    status: string;
    mode: SeasonMode;
    // ¿Se entregan cartas a los 10 primeros?
    cards_prize: boolean;
  } | null;
  me: {
    total: number;
    max_to_date: number;
    below_pace: number;
    // Solo con fecha de fin (modo temporada).
    max_total?: number;
    band: {
      threshold: number | null;
      reason: BandReason | null;
      coins_to_next_band: number | null;
      next_band: number | null;
    };
  } | null;
  prize: SeasonPrize | null;
  previous: PreviousSeason | null;
  next: NextSeason | null;
};

export type PastSeason = {
  id: string;
  name: string;
  cover_url: string | null;
  starts_at: string;
  ends_at: string;
  total: number;
  band: string | null;
};

// Lo que ve el admin.
export type AdminSeason = {
  id: string;
  name: string;
  cover_url: string | null;
  starts_at: string;
  ends_at: string | null;
  closed_at: string | null;
  announced_at: string | null;
  winners_count: number | null;
  prize_text: string | null;
  prize_image_url: string | null;
  prize_set_at: string | null;
  prize_version: number;
  announcement_text: string | null;
  grant_cards: boolean;
  prize_visible: boolean;
};

export type LeaderboardRow = {
  position: number | null;
  user_id: string;
  email: string | null;
  display_name: string | null;
  total: number;
  last_earned_at: string | null;
  excluded: boolean;
  excluded_reason: string | null;
  banned: boolean;
};

export type PreviewWinner = {
  position: number;
  user_id: string;
  email: string | null;
  display_name: string | null;
  total: number;
  // La carta que le toca (nulo si no recibe) y si además gana el premio personalizado.
  group: "legendaria" | "alta" | "rara" | null;
  custom_prize: boolean;
};

export type WinnersPreview = {
  grant_cards: boolean;
  // A cuántos les toca el premio personalizado (0 si no hay).
  prize_winners: number;
  prize_visible: boolean;
  winners_count: number;
  winners: PreviewWinner[];
};

export type SeasonWarning = {
  level: "yellow";
  code: string;
  season_id: string;
  season_name: string;
  date: string;
  message: string;
};
