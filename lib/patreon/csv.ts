// El CSV de miembros que exporta Patreon: se lee y se clasifica en el servidor. Solo se miran las columnas de
// COLUMNS; todo lo demás (direcciones, teléfonos...) se descarta aquí y nunca sale de esta función. Puro.
import type { PatronTier } from "./shared";

export const CSV_MAX_ROWS = 5000;
export const CSV_MAX_BYTES = 4 * 1024 * 1024;

const COLUMNS = [
  "Name",
  "Email",
  "Discord",
  "Patron Status",
  "Free Member",
  "Free Trial",
  "Pledge Amount",
  "Tier",
  "Last Charge Status",
  "Currency",
] as const;
type Column = (typeof COLUMNS)[number];

export type CsvMember = {
  email: string;
  name: string | null;
  discord: string | null;
  patreon_tier: string | null;
  amount: number | null;
  // Nulo: va a «Por resolver», con su motivo.
  tier: PatronTier | null;
  reason: "moneda_distinta" | "tier_desconocido" | null;
};

export type CsvResult = {
  ok: true;
  members: CsvMember[];
  // Activos o gratis que no traen correo: no se pueden emparejar.
  noEmail: number;
  // Anteriores, rechazados o con fraude: no se guardan.
  discarded: number;
  // Anteriores que hoy son miembros gratis (con correo): al verificarse reciben la medalla Patreon.
  formerFree: number;
  rows: number;
};

export type TierMap = { tier_name: string; game_tier: PatronTier }[];
export type TierCuts = { acolito: number; heraldo: number };

// Comas y comillas dentro de comillas, comillas dobles, saltos de línea dentro de un campo y BOM.
export function parseCsv(text: string): string[][] {
  const rows: string[][] = [];
  let row: string[] = [];
  let field = "";
  let quoted = false;
  const source = text.charCodeAt(0) === 0xfeff ? text.slice(1) : text;
  for (let i = 0; i < source.length; i++) {
    const ch = source[i];
    if (quoted) {
      if (ch !== '"') field += ch;
      else if (source[i + 1] === '"') {
        field += '"';
        i++;
      } else quoted = false;
    } else if (ch === '"' && field === "") quoted = true;
    else if (ch === ",") {
      row.push(field);
      field = "";
    } else if (ch === "\n" || ch === "\r") {
      if (ch === "\r" && source[i + 1] === "\n") i++;
      row.push(field);
      rows.push(row);
      row = [];
      field = "";
    } else field += ch;
  }
  if (field !== "" || row.length > 0) {
    row.push(field);
    rows.push(row);
  }
  // Fuera las filas vacías.
  return rows.filter((r) => r.some((c) => c.trim() !== ""));
}

// Para comparar nombres de nivel: sin tildes, en minúsculas y sin espacios de más.
export function foldName(name: string): string {
  return name.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLowerCase().replace(/\s+/g, " ").trim();
}

// «5.00», «$5.00», «5,05» o «1,234.50». Vacío o ilegible: null (no es cero).
export function parseAmount(text: string): number | null {
  let t = text.replace(/[^0-9.,-]/g, "");
  if (t === "") return null;
  t = t.includes(".") ? t.replace(/,/g, "") : t.replace(",", ".");
  const n = Number(t);
  return Number.isFinite(n) && n >= 0 && n < 1_000_000 ? n : null;
}

const yes = (v: string) => foldName(v) === "yes";

type Classified = { keep: false } | { keep: true; tier: PatronTier | null; reason: CsvMember["reason"] };

function classify(get: (c: Column) => string, map: Map<string, PatronTier>, cuts: TierCuts): Classified {
  const tierName = foldName(get("Tier"));
  const amount = parseAmount(get("Pledge Amount"));
  // 1. Gratis.
  if (tierName === "free" || yes(get("Free Member")) || yes(get("Free Trial")) || amount === 0) {
    return { keep: true, tier: "gratis", reason: null };
  }
  // 2. De pago, al día.
  if (foldName(get("Patron Status")) === "active patron" && foldName(get("Last Charge Status")) === "paid") {
    if (get("Currency").trim().toUpperCase() !== "USD") return { keep: true, tier: null, reason: "moneda_distinta" };
    const named = map.get(tierName);
    if (named) return { keep: true, tier: named, reason: null };
    if (amount === null) return { keep: true, tier: null, reason: "tier_desconocido" };
    return { keep: true, tier: amount >= cuts.heraldo ? "heraldo" : amount >= cuts.acolito ? "acolito" : "iniciado", reason: null };
  }
  // 3. Anterior, rechazado, cobro fallido o fraude.
  return { keep: false };
}

const RANK: Record<PatronTier, number> = { gratis: 0, iniciado: 1, acolito: 2, heraldo: 3 };
const EMAIL_RE = /^[^@\s]+@[^@\s]+\.[^@\s]+$/;

export function readPatreonCsv(text: string, tierMap: TierMap, cuts: TierCuts): CsvResult | { ok: false; error: string } {
  const rows = parseCsv(text);
  if (rows.length === 0) return { ok: false, error: "El archivo está vacío." };
  const header = rows[0].map((h) => foldName(h));
  const index = {} as Record<Column, number>;
  const missing: string[] = [];
  for (const c of COLUMNS) {
    index[c] = header.indexOf(foldName(c));
    if (index[c] < 0) missing.push(c);
  }
  if (missing.length > 0) {
    return { ok: false, error: `Al archivo le faltan columnas: ${missing.join(", ")}. Exporta de Patreon la lista de miembros completa.` };
  }
  const data = rows.slice(1);
  if (data.length > CSV_MAX_ROWS) return { ok: false, error: `El archivo tiene más de ${CSV_MAX_ROWS} filas.` };
  if (data.length === 0) return { ok: false, error: "El archivo no tiene miembros." };

  const map = new Map(tierMap.map((t) => [foldName(t.tier_name), t.game_tier]));
  // Si un correo se repite, gana el nivel más alto.
  const members = new Map<string, CsvMember>();
  let noEmail = 0;
  let discarded = 0;
  const formerFree = new Set<string>();
  for (const row of data) {
    const get = (c: Column) => (row[index[c]] ?? "").trim();
    const result = classify(get, map, cuts);
    if (!result.keep) {
      discarded++;
      continue;
    }
    const email = get("Email").toLowerCase();
    if (!EMAIL_RE.test(email) || email.length > 254) {
      noEmail++;
      continue;
    }
    if (result.tier === "gratis" && foldName(get("Patron Status")) === "former patron") formerFree.add(email);
    const member: CsvMember = {
      email,
      name: get("Name").slice(0, 200) || null,
      discord: get("Discord").slice(0, 100) || null,
      patreon_tier: get("Tier").slice(0, 100) || null,
      amount: parseAmount(get("Pledge Amount")),
      tier: result.tier,
      reason: result.reason,
    };
    const previous = members.get(email);
    if (!previous || (member.tier ? RANK[member.tier] : -1) > (previous.tier ? RANK[previous.tier] : -1)) members.set(email, member);
  }
  // Si el mismo correo quedó además con un nivel de pago en otra fila, no cuenta: manda el nivel más alto.
  const onlyFree = [...formerFree].filter((email) => members.get(email)?.tier === "gratis").length;
  return { ok: true, members: [...members.values()], noEmail, discarded, formerFree: onlyFree, rows: data.length };
}
