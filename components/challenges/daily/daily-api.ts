"use client";

import { createClient } from "@/lib/supabase/client";
import type {
  DailyAnswerResult,
  DailyStartResult,
  DailyState,
} from "@/lib/challenges/daily/types";

// Llamadas a las funciones del reto diario. Todo se valida en la base (el navegador
// solo manda la posición y la opción elegida); acá solo se separa el dato del error.
type Result<T> = { data: T; error: null } | { data: null; error: string };

async function call<T>(name: string, args?: Record<string, unknown>): Promise<Result<T>> {
  const { data, error } = await createClient().rpc(name, args);
  if (error) return { data: null, error: error.message || error.code || "error" };
  return { data: data as T, error: null };
}

export const getDailyRound = () => call<DailyState>("get_daily_round");
export const startDailyQuestion = () => call<DailyStartResult>("start_daily_question");
export const answerDailyQuestion = (position: number, choice: number | null) =>
  call<DailyAnswerResult>("answer_daily_question", { p_position: position, p_choice: choice });
export const reportDailyQuestion = (day: string, position: number, note: string | null) =>
  call<{ ok: boolean; already: boolean }>("report_daily_question", {
    p_day: day,
    p_position: position,
    p_note: note,
  });
