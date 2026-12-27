// Lo que comparten las pantallas y las acciones de /admin/entregas/automaticos: correos pegados, validación del
// formulario, textos y filtros. Puro (sin React ni red) para poder probarlo.

import { TIER_LABELS, isTier, type PatronTier } from "../patreon/shared.ts";

export const EMAIL_LIMIT = 500;

export type Cadence = "monthly" | "every_days";
export type Audience = "everyone" | "patrons" | "list";

export const AUDIENCE_LABELS: Record<Audience, string> = {
  everyone: "Todos los jugadores",
  patrons: "Solo Patreons",
  list: "Lista de correos",
};

// Separa por líneas, comas, espacios, tabuladores (lo que se copia de una hoja) o punto y coma; pasa a minúsculas,
// quita lo que envuelve («<correo>», comillas) y los repetidos. Lo que no tiene @ se cuenta aparte.
export function parseEmails(text: string): { emails: string[]; duplicates: number; ignored: number } {
  const tokens = text
    .split(/[\s,;]+/)
    .map((t) => t.replace(/^[<("'[]+|[>)"'\].]+$/g, "").toLowerCase())
    .filter(Boolean);
  const valid = tokens.filter((t) => t.includes("@"));
  const emails = [...new Set(valid)];
  return { emails, duplicates: valid.length - emails.length, ignored: tokens.length - valid.length };
}

export function emailsError(count: number): string | null {
  if (count === 0) return "Pega al menos un correo.";
  if (count > EMAIL_LIMIT) return `Máximo ${EMAIL_LIMIT} correos por operación; pegaste ${count}.`;
  return null;
}

export type ScheduleForm = {
  packTypeId: string;
  cadence: Cadence;
  day: string;
  every: string;
  quantity: string;
  unlimited: boolean;
  max: string;
};

export const EMPTY_SCHEDULE: ScheduleForm = {
  packTypeId: "",
  cadence: "monthly",
  day: "1",
  every: "7",
  quantity: "1",
  unlimited: true,
  max: "",
};

export type ScheduleData = {
  pack_type_id: string;
  cadence: Cadence;
  day_of_month: number | null;
  every_days: number | null;
  quantity: number;
  max_stored: number | null;
};

export type Parsed<T> = { ok: true; data: T } | { ok: false; error: string };

// Entero escrito a mano dentro de un rango; null si no lo es.
export function intIn(text: string, min: number, max: number): number | null {
  const t = text.trim();
  if (!/^\d{1,9}$/.test(t)) return null;
  const n = Number(t);
  return n >= min && n <= max ? n : null;
}

export function cadenceData(form: Pick<ScheduleForm, "cadence" | "day" | "every">): Parsed<
  Pick<ScheduleData, "cadence" | "day_of_month" | "every_days">
> {
  if (form.cadence === "monthly") {
    // 0 = el último día del mes.
    const day = intIn(form.day, 0, 28);
    if (day === null) return { ok: false, error: "El día del mes va de 1 a 28." };
    return { ok: true, data: { cadence: "monthly", day_of_month: day, every_days: null } };
  }
  const every = intIn(form.every, 1, 3650);
  if (every === null) return { ok: false, error: "La cantidad de días va de 1 a 3650." };
  return { ok: true, data: { cadence: "every_days", day_of_month: null, every_days: every } };
}

// min 0: solo las reglas de un nivel de Patreon pueden dar cero sobres.
export function quantityData(text: string, min = 1): Parsed<number> {
  if (text.trim() === "") return { ok: true, data: 1 };
  const n = intIn(text, min, 1000);
  return n === null ? { ok: false, error: "La cantidad de sobres va de 1 a 1000." } : { ok: true, data: n };
}

export function maxData(unlimited: boolean, text: string): Parsed<number | null> {
  if (unlimited) return { ok: true, data: null };
  const n = intIn(text, 1, 100000);
  return n === null
    ? { ok: false, error: "Escribe el máximo (de 1 a 100000) o marca «Sin límite»." }
    : { ok: true, data: n };
}

export function scheduleData(form: ScheduleForm, minQuantity = 1): Parsed<ScheduleData> {
  if (!form.packTypeId) return { ok: false, error: "Elige un tipo de sobre." };
  const cadence = cadenceData(form);
  if (!cadence.ok) return cadence;
  const quantity = quantityData(form.quantity, minQuantity);
  if (!quantity.ok) return quantity;
  const max = maxData(form.unlimited, form.max);
  if (!max.ok) return max;
  return { ok: true, data: { pack_type_id: form.packTypeId, ...cadence.data, quantity: quantity.data, max_stored: max.data } };
}

export type FirstPack = { first: "schedule" | "now" | "days"; firstDays: string };

export function firstData(f: FirstPack): Parsed<{ first: FirstPack["first"]; first_days: number | null }> {
  if (f.first !== "days") return { ok: true, data: { first: f.first, first_days: null } };
  const days = intIn(f.firstDays, 1, 3650);
  if (days === null) return { ok: false, error: "Escribe dentro de cuántos días llega el primero (1 a 3650)." };
  return { ok: true, data: { first: "days", first_days: days } };
}

export type RuleForm = ScheduleForm & {
  name: string;
  audience: Audience;
  // Solo con «Solo Patreons».
  patronTier: PatronTier | "";
  emailsText: string;
  firstImmediately: boolean;
  applyToExisting: boolean;
  startsOn: string;
  isActive: boolean;
  sortOrder: string;
  // «Elegir 1 de 3». No va dentro de RuleData: se guarda aparte, después de admin_save_pack_rule.
  pickOneOfThree: boolean;
};

export const EMPTY_RULE: RuleForm = {
  ...EMPTY_SCHEDULE,
  name: "",
  audience: "everyone",
  patronTier: "",
  emailsText: "",
  firstImmediately: false,
  applyToExisting: false,
  startsOn: "",
  isActive: true,
  sortOrder: "",
  pickOneOfThree: false,
};

export type RuleData = ScheduleData & {
  name: string;
  audience: Audience;
  patron_tier: PatronTier | null;
  first_immediately: boolean;
  apply_to_existing: boolean;
  starts_on: string | null;
  is_active: boolean;
  sort_order: number;
};

export function ruleData(form: RuleForm): Parsed<RuleData> {
  const name = form.name.trim();
  if (name.length < 1 || name.length > 80) return { ok: false, error: "El nombre va de 1 a 80 caracteres." };
  const tier = form.audience === "patrons" && isTier(form.patronTier) ? form.patronTier : null;
  if (form.audience === "patrons" && !tier) return { ok: false, error: "Elige el nivel de Patreon." };
  const schedule = scheduleData(form, tier ? 0 : 1);
  if (!schedule.ok) return schedule;
  if (form.startsOn && !/^\d{4}-\d{2}-\d{2}$/.test(form.startsOn)) return { ok: false, error: "La fecha de inicio no es válida." };
  const sort = form.sortOrder.trim() === "" ? 0 : intIn(form.sortOrder, 0, 10000);
  if (sort === null) return { ok: false, error: "El orden es un número de 0 a 10000." };
  return {
    ok: true,
    data: {
      ...schedule.data,
      name,
      audience: form.audience,
      patron_tier: tier,
      first_immediately: form.audience !== "list" && form.firstImmediately,
      apply_to_existing: form.audience === "everyone" && form.applyToExisting,
      starts_on: form.startsOn || null,
      is_active: form.isActive,
      sort_order: sort,
    },
  };
}

const players = (n: number) => `${n} ${n === 1 ? "jugador" : "jugadores"}`;

// Para las confirmaciones de quitar.
export function unclaimedText(n: number): string {
  if (n === 0) return "No hay sobres sin reclamar.";
  return n === 1 ? "Se pierde 1 sobre sin reclamar." : `Se pierden ${n} sobres sin reclamar.`;
}

// La confirmación de «Eliminar» una regla: players la tienen; holders de ellos tienen sobres sin abrir.
export function deleteRuleText({ players: total, holders, unclaimed }: { players: number; holders: number; unclaimed: number }): string {
  const tienen = total === 0 ? "No la tiene ningún jugador." : `La ${total === 1 ? "tiene" : "tienen"} ${players(total)}.`;
  if (unclaimed === 0) return `Se elimina la regla. No hay sobres sin abrir. ${tienen} Lo ya abierto no se toca.`;
  const sobres = unclaimed === 1 ? "1 sobre sin abrir" : `${unclaimed} sobres sin abrir`;
  return `Se elimina la regla y ${sobres} de ${players(holders)}. ${tienen} Lo ya abierto no se toca. Si no quieres perderlos, pausa la regla.`;
}

// El aviso antes de guardar una regla. null = no le llega nada a nadie nuevo: se guarda sin preguntar.
export function ruleWarning(review: { newPlayers: number; immediate: number; notFound: string[] }): string | null {
  const parts: string[] = [];
  if (review.newPlayers > 0) {
    parts.push(`Esto le dará sobres a ${players(review.newPlayers)}.`);
    if (review.immediate > 0) {
      parts.push(
        review.immediate === 1 ? "1 de ellos recibe sobres en este momento." : `${review.immediate} de ellos reciben sobres en este momento.`,
      );
    }
  }
  if (review.notFound.length > 0) {
    parts.push(`Sin cuenta (no reciben nada): ${review.notFound.join(", ")}.`);
  }
  return parts.length > 0 ? parts.join(" ") : null;
}

export function describeAudience(audience: Audience, tier: PatronTier | null): string {
  if (audience !== "patrons") return AUDIENCE_LABELS[audience];
  return tier ? `${AUDIENCE_LABELS.patrons} (${TIER_LABELS[tier]})` : `${AUDIENCE_LABELS.patrons} sin nivel: ya no le llega a nadie`;
}

export function describeCadence(cadence: Cadence, day: number | null, every: number | null): string {
  if (cadence === "monthly") return day === 0 ? "Último día de cada mes" : `Día ${day} de cada mes`;
  return every === 1 ? "Cada día" : `Cada ${every} días`;
}

// «2027-01-15» (ya en la zona del juego) escrito como «15 ene 2027».
export function shortDay(day: string): string {
  const [year, month, date] = day.split("-").map(Number);
  return new Intl.DateTimeFormat("es-CO", { day: "numeric", month: "short", year: "numeric", timeZone: "UTC" }).format(
    new Date(Date.UTC(year, month - 1, date)),
  );
}

// Lo que devuelve admin_list_pack_schedules.
export type ScheduleRow = {
  id: string;
  user_id: string;
  name: string | null;
  player_code: string | null;
  email: string | null;
  rule_id: string | null;
  rule_name: string | null;
  rule_active: boolean | null;
  pack_type_id: string;
  pack_type_name: string;
  cadence: Cadence;
  day_of_month: number | null;
  every_days: number | null;
  quantity: number;
  max_stored: number | null;
  stored_count: number;
  next_due_at: string;
  next_due_day: string;
  is_active: boolean;
  paused_by_patron: boolean;
  note: string | null;
};

// Por qué no está llegando nada, si es el caso.
export function stoppedReason(row: Pick<ScheduleRow, "is_active" | "paused_by_patron" | "rule_id" | "rule_active">): string | null {
  if (!row.is_active) return row.paused_by_patron ? "Pausada: ya no tiene ese nivel de Patreon" : "Pausada";
  if (row.rule_id && row.rule_active === false) return "Regla apagada";
  return null;
}

export type ScheduleFilters = { search: string; ruleId: string; packTypeId: string; status: "" | "active" | "paused" };

export const NO_FILTERS: ScheduleFilters = { search: "", ruleId: "", packTypeId: "", status: "" };
// Valor del filtro de regla para las personalizadas.
export const CUSTOM_RULE = "custom";

export function filterSchedules(rows: ScheduleRow[], f: ScheduleFilters): ScheduleRow[] {
  const term = f.search.trim().toLowerCase();
  return rows.filter((r) => {
    if (term && !`${r.name ?? ""} ${r.player_code ?? ""} ${r.email ?? ""}`.toLowerCase().includes(term)) return false;
    if (f.ruleId === CUSTOM_RULE ? r.rule_id !== null : f.ruleId !== "" && r.rule_id !== f.ruleId) return false;
    if (f.packTypeId && r.pack_type_id !== f.packTypeId) return false;
    if (f.status && (stoppedReason(r) === null) !== (f.status === "active")) return false;
    return true;
  });
}

// ---- Programaciones quitadas (las que se pueden «Devolver») ----

export const REMOVED_PAGE_SIZE = 10;

// Busca por nombre o código de jugador y corta la página pedida (si ya no existe, la última).
export function pageOfRemoved<T extends { name: string | null; code: string | null }>(
  all: T[],
  search: string,
  page: number,
  size = REMOVED_PAGE_SIZE,
): { items: T[]; total: number; page: number; pages: number } {
  const term = search.trim().toLowerCase();
  const found = term ? all.filter((r) => `${r.name ?? ""} ${r.code ?? ""}`.toLowerCase().includes(term)) : all;
  const pages = Math.max(1, Math.ceil(found.length / size));
  const current = Math.min(Math.max(1, Math.floor(page) || 1), pages);
  return { items: found.slice((current - 1) * size, current * size), total: found.length, page: current, pages };
}
