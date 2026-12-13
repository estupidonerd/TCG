// Semana (racha, escudo y carta de la semana): tipos de lo que devuelven las funciones de la
// base (get_my_week, use_shield, mark_weekly_reveal_seen, admin_week_overview). Ver
// supabase/migrations/20261019000000_weekly_streak.sql.
import type { RedeemedCard, Rarity } from "@/lib/supabase/types";

export type WeekDayStatus = "completed" | "covered" | "today" | "missed" | "future";

export type WeekDay = { day: string; status: WeekDayStatus };

// Una entrega que el jugador todavía no vio revelar.
export type PendingReveal = {
  week_start: string;
  credits_granted: number;
  card: RedeemedCard;
};

export type WeekState = {
  week_start: string;
  week_end: string;
  today: string;
  days: WeekDay[];
  streak: number;
  best_streak: number;
  shields: number;
  shields_max: number;
  // La carta de la semana en curso (la meta). Nula si no hay ninguna posible.
  card: RedeemedCard | null;
  no_card_possible: boolean;
  bonus_credits: number;
  // ¿Ya recibió la carta de esta semana?
  claimed: boolean;
  // Una semana completa sin entrega todavía (falló y se reintenta): «Tu premio está en camino».
  delivery_pending: boolean;
  pending_reveals: PendingReveal[];
  seconds_left: number;
};

export type UseShieldResult = { ok: boolean; day: string; delivered: boolean };

// Lo que muestra el admin de cada semana.
export type AdminWeek = {
  week_start: string;
  is_current: boolean;
  card: { card_id: string; slug: string; name: string; rarity: Rarity; image_front_url: string | null } | null;
  chosen_by: "admin" | "auto" | null;
  claims: number;
  no_card_possible: boolean;
};
