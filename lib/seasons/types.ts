// Temporadas: tipos de lo que devuelven las funciones de la base (get_my_season_progress,
// get_my_past_seasons y las admin_*). Ver supabase/migrations/20261027000000_seasons.sql.
import type { RedeemedCard } from "@/lib/supabase/types";

export type SeasonMode = "ritmo" | "temporada";
export type BandReason = "pocos_jugadores" | "sin_monedas" | "sin_franja";

export type SeasonPrize =
  | { configured: false; chest_image_url: string | null }
  | { configured: true; image_url: string | null; text: string; winners_count: number; seen: boolean };

export type SeasonWinner = { rank: number; display_name: string };

export type SeasonAnnouncement = {
  text: string | null;
  announced_at: string;
  winners: SeasonWinner[];
  is_winner: boolean;
  my_prize_card: RedeemedCard | null;
};

export type PreviousSeason = {
  id: string;
  name: string;
  cover_url: string | null;
  ended_at: string;
  announced: boolean;
  my_final: { total: number; band: string | null };
  // ¿Le toca ver la ventana emergente de fin de temporada? (anunciada, jugó y no la ha visto)
  end_window: boolean;
  // Solo durante season_announcement_days después del anuncio.
  announcement?: SeasonAnnouncement;
};

export type NextSeason = {
  name: string;
  cover_url: string | null;
  starts_at: string;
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
  group: "legendaria" | "alta" | "rara" | null;
};

export type WinnersPreview = { default_prize: boolean; winners_count: number; winners: PreviewWinner[] };

export type SeasonWarning = {
  level: "red" | "yellow";
  code: string;
  season_id: string;
  season_name: string;
  date: string;
  message: string;
};
