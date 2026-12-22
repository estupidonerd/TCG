// Temporadas, admin: lo que comparten las pantallas y sus acciones (lectura de lo que llega del formulario y
// textos de los errores). Todo puro para poder probarlo.

// Colombia no tiene horario de verano: la hora del formulario se toma como UTC-5.
export function colombiaLocalToIso(local: string): string | null {
  const m = /^(\d{4}-\d{2}-\d{2})T(\d{2}:\d{2})$/.exec(local.trim());
  if (!m) return null;
  const date = new Date(`${m[1]}T${m[2]}:00-05:00`);
  return Number.isNaN(date.getTime()) ? null : date.toISOString();
}

type Result<T> = { ok: true; value: T } | { ok: false; error: string };

export const SEASON_LIMITS = { name: 80, prizeText: 1000, announcement: 2000, winners: { min: 1, max: 1000 } } as const;

const text = (v: FormDataEntryValue | null | undefined) => String(v ?? "").trim();

function nameOf(value: string, label: string): Result<string> {
  if (value === "" || Array.from(value).length > SEASON_LIMITS.name) {
    return { ok: false, error: `${label}: escribe un nombre de hasta ${SEASON_LIMITS.name} letras.` };
  }
  return { ok: true, value };
}

function dateOf(raw: string, label: string): Result<string | null> {
  if (raw === "") return { ok: true, value: null };
  const iso = colombiaLocalToIso(raw);
  return iso ? { ok: true, value: iso } : { ok: false, error: `${label}: la fecha no es válida.` };
}

export type CreateSeasonInput = { name: string; startsAt: string | null; endsAt: string | null; nextName: string | null };

// Crear temporada: nombre, inicio (vacío = ahora) y fin opcional; con fin, el nombre de la siguiente es obligatorio.
export function parseCreateSeason(formData: FormData): Result<CreateSeasonInput> {
  const name = nameOf(text(formData.get("name")), "El nombre");
  if (!name.ok) return name;
  const startsAt = dateOf(text(formData.get("starts_at")), "El inicio");
  if (!startsAt.ok) return startsAt;
  const endsAt = dateOf(text(formData.get("ends_at")), "El fin");
  if (!endsAt.ok) return endsAt;
  if (startsAt.value && endsAt.value && new Date(endsAt.value) <= new Date(startsAt.value)) {
    return { ok: false, error: "La fecha de fin tiene que ser posterior a la de inicio." };
  }
  let nextName: string | null = null;
  if (endsAt.value) {
    const next = nameOf(text(formData.get("next_name")), "La temporada siguiente");
    if (!next.ok) return { ok: false, error: "Con fecha de fin, escribe el nombre de la temporada siguiente." };
    nextName = next.value;
  }
  return { ok: true, value: { name: name.value, startsAt: startsAt.value, endsAt: endsAt.value, nextName } };
}

export type SetEndInput = { endsAt: string; nextName: string | null };

// Poner o mover la fecha de fin: la fecha y, si todavía no hay siguiente, su nombre (obligatorio).
export function parseSetEnd(formData: FormData, hasNext: boolean): Result<SetEndInput> {
  const endsAt = dateOf(text(formData.get("ends_at")), "La fecha de fin");
  if (!endsAt.ok) return endsAt;
  if (!endsAt.value) return { ok: false, error: "Escribe la fecha de fin." };
  let nextName: string | null = null;
  const rawNext = text(formData.get("next_name"));
  if (!hasNext || rawNext !== "") {
    const next = nameOf(rawNext, "La temporada siguiente");
    if (!next.ok) return { ok: false, error: "Escribe el nombre de la temporada siguiente (es obligatorio)." };
    nextName = next.value;
  }
  return { ok: true, value: { endsAt: endsAt.value, nextName } };
}

export type PrizeInput = { text: string; winnersCount: number };

export function parsePrize(formData: FormData): Result<PrizeInput> {
  const prizeText = text(formData.get("prize_text"));
  if (prizeText === "") return { ok: false, error: "Escribe el texto del premio." };
  if (Array.from(prizeText).length > SEASON_LIMITS.prizeText) {
    return { ok: false, error: `El texto del premio puede tener hasta ${SEASON_LIMITS.prizeText} letras.` };
  }
  const raw = text(formData.get("winners_count"));
  const n = Number(raw);
  const { min, max } = SEASON_LIMITS.winners;
  if (raw === "" || !Number.isInteger(n) || n < min || n > max) {
    return { ok: false, error: `La cantidad de ganadores es un número entero de ${min} a ${max}.` };
  }
  return { ok: true, value: { text: prizeText, winnersCount: n } };
}

export function parseAnnouncement(formData: FormData): Result<string | null> {
  const value = text(formData.get("announcement_text"));
  if (Array.from(value).length > SEASON_LIMITS.announcement) {
    return { ok: false, error: `El anuncio puede tener hasta ${SEASON_LIMITS.announcement} letras.` };
  }
  return { ok: true, value: value === "" ? null : value };
}

// Los mensajes de la base que se muestran tal cual al admin (están en español claro); el resto, uno genérico.
const KNOWN = [
  "Hay una temporada abierta: ponle fecha de fin para programar la siguiente.",
  "Las fechas se solapan con otra temporada.",
  "La fecha de fin tiene que ser posterior a la de inicio.",
  "La fecha de fin tiene que ser desde ahora en adelante.",
  "La fecha de fin no puede alcanzar el fin de la temporada siguiente.",
  "Con fecha de fin, el nombre de la temporada siguiente es obligatorio.",
  "Esa temporada ya terminó: su fecha de fin no se puede mover.",
  "El nombre es obligatorio y puede tener hasta 80 letras.",
  "La cantidad de ganadores tiene que ser 1 o más.",
  "La cantidad de ganadores solo puede subir",
  "El premio ya configurado no se puede quitar.",
  "Ponle fecha de fin primero",
  "Todavía no termina la temporada: no se puede cerrar antes de su fecha de fin.",
  "Esa temporada ya está cerrada",
  "La temporada tiene que estar cerrada para anunciarla.",
  "Esta temporada ya se anunció.",
  "No hay cartas elegibles para el premio por defecto del grupo",
  "Esa temporada no existe.",
  "Ese jugador no existe.",
  "Los ganadores ya se anunciaron: el interruptor de cartas no se puede cambiar.",
  "El premio ya se mostró a los jugadores: no se puede ocultar.",
  "Primero configura el premio (texto y ganadores) para mostrarlo.",
];

export function adminSeasonError(message: string | null | undefined): string {
  const t = message ?? "";
  const hit = KNOWN.find((k) => t.includes(k));
  if (!hit) return "No se pudo completar. Intenta de nuevo.";
  // Algunos llevan detalle después (el número de ganadores, el grupo): se devuelve el mensaje completo.
  const start = t.indexOf(hit);
  return t.slice(start).trim();
}

// Los grupos del premio por defecto, con su nombre para el admin.
export const GROUP_LABELS: Record<"legendaria" | "alta" | "rara", string> = {
  legendaria: "Legendaria",
  alta: "Épica, variante o secreta",
  rara: "Rara",
};

export const CLOSE_REMINDER = "Confirma los ganadores y escribe el anuncio.";

export function warningBarText(name: string): string {
  return `La temporada ${name} ya terminó y falta cerrarla y anunciarla.`;
}

export const NO_CARDS_NO_PRIZE_TEXT = "Esta temporada no entrega cartas ni tiene premio personalizado.";

export const HIDDEN_PRIZE_ANNOUNCE_NOTE = "Al anunciar, el premio se mostrará a los jugadores. Si no quieres que se vea, quítalo antes.";

// Lo que pasa al anunciar, en palabras, para la vista previa del admin.
export function previewNotes(p: { grant_cards: boolean; prize_winners: number; prize_visible: boolean }): string[] {
  const notes = [
    p.grant_cards ? "Se entregan cartas a los 10 primeros (se sortean al anunciar)." : "No se entrega ninguna carta.",
  ];
  if (p.prize_winners > 0) {
    notes.push(`Premio personalizado: lo entregas tú a ${p.prize_winners === 1 ? "quien quede primero" : `los ${p.prize_winners} primeros`}.`);
    if (!p.prize_visible) {
      notes.push(HIDDEN_PRIZE_ANNOUNCE_NOTE);
    }
  } else if (!p.grant_cards) {
    notes.push("Salen los 10 primeros como reconocimiento.");
  }
  return notes;
}

// «08/03/2027» en hora de Colombia.
export function formatDate(iso: string | null | undefined): string {
  if (!iso) return "";
  return new Intl.DateTimeFormat("es-CO", { timeZone: "America/Bogota", day: "2-digit", month: "2-digit", year: "numeric" }).format(new Date(iso));
}

// «08/03/2027, 12:00 p. m.» en hora de Colombia.
export function formatDateTime(iso: string | null | undefined): string {
  if (!iso) return "";
  return new Intl.DateTimeFormat("es-CO", {
    timeZone: "America/Bogota",
    day: "2-digit",
    month: "2-digit",
    year: "numeric",
    hour: "numeric",
    minute: "2-digit",
  }).format(new Date(iso));
}

export type SeasonPhase = "programada" | "en_curso_abierta" | "en_curso" | "terminada" | "cerrada" | "anunciada";

export const PHASE_LABELS: Record<SeasonPhase, string> = {
  programada: "Programada",
  en_curso_abierta: "En curso (abierta)",
  en_curso: "En curso",
  terminada: "Terminada: falta cerrarla",
  cerrada: "Cerrada: falta anunciarla",
  anunciada: "Anunciada",
};

// En qué punto del ciclo está una temporada, con la hora del juego (nowMs).
export function seasonPhase(
  s: { starts_at: string; ends_at: string | null; closed_at: string | null; announced_at: string | null },
  nowMs: number,
): SeasonPhase {
  if (s.announced_at) return "anunciada";
  if (s.closed_at) return "cerrada";
  if (new Date(s.starts_at).getTime() > nowMs) return "programada";
  if (s.ends_at === null) return "en_curso_abierta";
  return new Date(s.ends_at).getTime() <= nowMs ? "terminada" : "en_curso";
}
