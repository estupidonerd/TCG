// Reto diario: tipos de lo que devuelven las funciones de la base y textos de los
// errores. Las funciones son get_daily_round, start_daily_question,
// answer_daily_question y report_daily_question (supabase/migrations/
// 20261013000000_daily_challenge_base.sql). La respuesta correcta SOLO llega con
// una pregunta ya resuelta.

export type DailyAnswered = {
  position: number;
  prompt: string;
  options: string[];
  // null = no alcanzó a responder (se acabó el tiempo).
  choice: number | null;
  correct_index: number;
  is_correct: boolean;
  timed_out: boolean;
  fact: string | null;
  ms: number | null;
};

export type DailyStatus = "no_round" | "not_started" | "in_progress" | "completed";

export type DailyState = {
  status: DailyStatus;
  day: string; // aaaa-mm-dd, el día del juego
  question_count?: number;
  // La pregunta que toca (la primera sin resolver); null si la ronda está completa.
  current_position?: number | null;
  current_started?: boolean;
  seconds_left?: number | null;
  answered?: DailyAnswered[];
  correct_count?: number;
  coins_awarded?: number;
  perfect?: boolean;
  next_day_at?: string | null;
};

export type DailyQuestion = {
  status: "question";
  day: string;
  position: number;
  total: number;
  prompt: string;
  options: string[];
  // 0 = sin límite de tiempo.
  seconds_total: number;
  // null cuando no hay límite.
  seconds_left: number | null;
};

export type DailyClosed = {
  position: number;
  prompt: string;
  options: string[];
  correct_index: number;
  fact: string | null;
  timed_out: boolean;
  completed: boolean;
};

export type DailyStartResult =
  | DailyQuestion
  | { status: "expired"; closed: DailyClosed; state: DailyState }
  | { status: "completed"; state: DailyState }
  | DailyState;

export type DailyAnswerResult = {
  is_correct: boolean;
  timed_out: boolean;
  correct_index: number;
  fact: string | null;
  coins_earned: number;
  completed: boolean;
  perfect: boolean;
  correct_count: number;
  question_count: number;
  coins_total: number;
};

// Lo que ajusta el admin y la pantalla de inicio cuenta (de game_settings).
export type DailyInfo = {
  coinsPerCorrect: number;
  perfectBonus: number;
  // 0 = sin límite.
  secondsPerQuestion: number;
};

// Los errores de las funciones llegan como el código que sale del `raise exception`.
const ERROR_TEXTS: Record<string, string> = {
  sin_sesion: "Tu sesión se cerró. Entra de nuevo para seguir.",
  sin_intento: "Todavía no empiezas el reto de hoy.",
  ronda_completada: "Ya terminaste el reto de hoy.",
  pregunta_no_actual: "Esa pregunta ya no es la actual. Recargamos el reto para ponerte al día.",
  pregunta_no_empezada: "Esa pregunta todavía no empieza.",
  opcion_invalida: "Esa opción no existe.",
  tiempo_no_vencido: "Todavía quedaba tiempo.",
  pregunta_no_respondida: "Solo puedes reportar una pregunta después de responderla.",
  nota_muy_larga: "La nota no puede superar los 300 caracteres.",
};

export function dailyErrorCode(message: string | undefined | null): string | null {
  const text = message ?? "";
  return Object.keys(ERROR_TEXTS).find((code) => text.includes(code)) ?? null;
}

export function dailyErrorText(message: string | undefined | null): string {
  const code = dailyErrorCode(message);
  return code ? ERROR_TEXTS[code] : "No pudimos completar eso. Revisa tu conexión e intenta de nuevo.";
}

export const REPORT_NOTE_MAX = 300;
