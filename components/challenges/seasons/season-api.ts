"use client";

import { createClient } from "@/lib/supabase/client";
import type { PastSeason, SeasonProgress, SeasonWinner } from "@/lib/seasons/types";

// Llamadas a las funciones de las temporadas. Todo se decide en la base (la temporada actual, el total, la franja,
// el premio, el anuncio); aquí solo se separa el dato del error.
type Result<T> = { data: T; error: null } | { data: null; error: string };

async function call<T>(name: string, args?: Record<string, unknown>): Promise<Result<T>> {
  const { data, error } = await createClient().rpc(name, args);
  if (error) return { data: null, error: error.message || error.code || "error" };
  return { data: data as T, error: null };
}

export const getSeasonProgress = () => call<SeasonProgress>("get_my_season_progress");
export const getPastSeasons = () => call<PastSeason[]>("get_my_past_seasons");
export const markSeasonPrizeSeen = (seasonId: string) => call<null>("mark_season_prize_seen", { p_season_id: seasonId });
export const markSeasonEndSeen = (seasonId: string) => call<null>("mark_season_end_seen", { p_season_id: seasonId });

// Los ganadores ya anunciados de una temporada (solo puesto y nombre guardado) y si el jugador es uno de ellos. La tabla
// season_winners no se lee directo desde el navegador (así no se puede ver el total de nadie): lo entrega la función
// get_season_winners, que de una temporada sin anunciar devuelve una lista vacía.
export async function getSeasonWinners(seasonId: string): Promise<{ winners: SeasonWinner[]; isWinner: boolean }> {
  const res = await call<{ winners: SeasonWinner[]; is_winner: boolean }>("get_season_winners", { p_season_id: seasonId });
  if (res.error !== null) return { winners: [], isWinner: false };
  return { winners: res.data.winners ?? [], isWinner: Boolean(res.data.is_winner) };
}
