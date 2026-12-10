// Reto diario: lo que comparten la pantalla del admin y sus acciones (nombres de
// los 14 tipos, límites de los ajustes y lectura de lo que devuelve la base).

export const DAILY_KINDS = [
  { kind: "true_false", label: "Verdadero o falso", help: "Una frase sobre un episodio: ¿es cierta?" },
  { kind: "who_said", label: "¿Quién dijo la frase?", help: "Juan o Diego." },
  { kind: "who_scored_more", label: "¿Quién puntuó más alto?", help: "Juan o Diego, con la nota de un episodio." },
  { kind: "who_scored_less", label: "¿Quién puntuó más bajo?", help: "Juan o Diego, con la nota de un episodio." },
  { kind: "score_threshold", label: "Nota por encima o por debajo", help: "¿La nota fue mayor o menor que un número?" },
  { kind: "season_of_work", label: "Temporada de la obra", help: "¿De qué temporada es la obra?" },
  { kind: "season_of_quote", label: "Temporada de la frase", help: "¿De qué temporada es el episodio de la frase?" },
  { kind: "compare_scores", label: "Comparar dos obras", help: "¿Cuál recibió mejor nota de un anfitrión?" },
  { kind: "which_first", label: "¿Cuál salió primero?", help: "Dos obras, por fecha del episodio." },
  { kind: "quote_work", label: "¿De qué obra es la frase?", help: "Dos obras a elegir." },
  { kind: "date_threshold", label: "Fecha o número de episodio", help: "¿Antes o después de un año o de un número de episodio?" },
  { kind: "genre_two", label: "Género entre dos", help: "¿Cuál de las dos obras es de este género?" },
  { kind: "hosts_agree", label: "¿Se pusieron de acuerdo?", help: "Juan y Diego con una diferencia de 1 punto o menos." },
  { kind: "host_vs_podcast", label: "Anfitrión contra el podcast", help: "¿La nota del anfitrión fue mayor o menor que la del podcast?" },
] as const;

export type DailyKind = (typeof DAILY_KINDS)[number]["kind"];

export function kindLabel(kind: string): string {
  return DAILY_KINDS.find((k) => k.kind === kind)?.label ?? kind;
}

// Los mismos límites que revisa la base (game_settings).
export const DAILY_LIMITS = {
  questionCount: { min: 1, max: 5 },
  coins: { min: 0, max: 10000 },
  seconds: { min: 0, max: 300 },
  extraSeconds: { min: 0, max: 120 },
  weight: { min: 0, max: 10 },
} as const;

export type DailySettings = {
  questionCount: number;
  coinsPerCorrect: number;
  perfectBonus: number;
  secondsPerQuestion: number;
  secondsExtraLong: number;
  weights: Record<DailyKind, number>;
};

export const DEFAULT_DAILY_WEIGHT = 5;

function isInt(value: unknown, min: number, max: number): value is number {
  return typeof value === "number" && Number.isInteger(value) && value >= min && value <= max;
}

// Valida lo que llega del formulario antes de guardarlo. Devuelve los ajustes limpios
// (solo las 14 claves conocidas) o el texto del primer error.
export function parseDailySettings(raw: unknown): { ok: true; settings: DailySettings } | { ok: false; error: string } {
  const input = (raw && typeof raw === "object" ? raw : {}) as Record<string, unknown>;
  const L = DAILY_LIMITS;
  if (!isInt(input.questionCount, L.questionCount.min, L.questionCount.max)) {
    return { ok: false, error: `Las preguntas por día tienen que ser un número entero de ${L.questionCount.min} a ${L.questionCount.max}.` };
  }
  if (!isInt(input.coinsPerCorrect, L.coins.min, L.coins.max)) {
    return { ok: false, error: `Las monedas por acierto tienen que ser un entero de ${L.coins.min} a ${L.coins.max}.` };
  }
  if (!isInt(input.perfectBonus, L.coins.min, L.coins.max)) {
    return { ok: false, error: `El bono de ronda perfecta tiene que ser un entero de ${L.coins.min} a ${L.coins.max}.` };
  }
  if (!isInt(input.secondsPerQuestion, L.seconds.min, L.seconds.max)) {
    return { ok: false, error: `Los segundos por pregunta tienen que ser un entero de ${L.seconds.min} a ${L.seconds.max} (0 = sin límite).` };
  }
  if (!isInt(input.secondsExtraLong, L.extraSeconds.min, L.extraSeconds.max)) {
    return { ok: false, error: `Los segundos extra tienen que ser un entero de ${L.extraSeconds.min} a ${L.extraSeconds.max}.` };
  }
  const rawWeights = (input.weights && typeof input.weights === "object" ? input.weights : {}) as Record<string, unknown>;
  const weights = {} as Record<DailyKind, number>;
  for (const { kind, label } of DAILY_KINDS) {
    const weight = rawWeights[kind];
    if (!isInt(weight, L.weight.min, L.weight.max)) {
      return { ok: false, error: `El peso de «${label}» tiene que ser un entero de ${L.weight.min} a ${L.weight.max}.` };
    }
    weights[kind] = weight;
  }
  if (Object.values(weights).every((w) => w === 0)) {
    return { ok: false, error: "Al menos un tipo de pregunta tiene que tener peso mayor que 0; si no, no habría reto." };
  }
  return {
    ok: true,
    settings: {
      questionCount: input.questionCount,
      coinsPerCorrect: input.coinsPerCorrect,
      perfectBonus: input.perfectBonus,
      secondsPerQuestion: input.secondsPerQuestion,
      secondsExtraLong: input.secondsExtraLong,
      weights,
    },
  };
}

// Lee los pesos de la base sin confiar en su forma: lo que falte o venga mal queda en
// el valor de fábrica.
export function readWeights(raw: unknown): Record<DailyKind, number> {
  const source = (raw && typeof raw === "object" && !Array.isArray(raw) ? raw : {}) as Record<string, unknown>;
  return Object.fromEntries(
    DAILY_KINDS.map(({ kind }) => [kind, isInt(source[kind], 0, 10) ? source[kind] : DEFAULT_DAILY_WEIGHT]),
  ) as Record<DailyKind, number>;
}

// aaaa-mm-dd válido (para el día que se elige en la pantalla).
export function parseDay(value: unknown): string | null {
  const text = String(value ?? "");
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(text);
  if (!match) return null;
  const date = new Date(Date.UTC(Number(match[1]), Number(match[2]) - 1, Number(match[3])));
  return date.toISOString().slice(0, 10) === text ? text : null;
}

export function addDays(day: string, amount: number): string {
  const date = new Date(`${day}T00:00:00Z`);
  date.setUTCDate(date.getUTCDate() + amount);
  return date.toISOString().slice(0, 10);
}

// Traduce los errores de las funciones del admin.
export function adminDailyError(message: string | undefined | null): string {
  const text = message ?? "";
  if (text.includes("ronda_ya_empezada")) return "Ya hay jugadores que empezaron esa ronda: no se puede cambiar.";
  if (text.includes("dia_no_permitido")) return "Solo se puede generar la ronda de hoy y de los próximos 30 días.";
  return "No se pudo completar. Intenta de nuevo.";
}
