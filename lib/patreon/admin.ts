// Patreon (2.16.B): tipos y validaciones de la pantalla del admin. Puro.
import { foldName, parseAmount, type TierCuts } from "./csv.ts";
import { isTier, type PatronTier } from "./shared.ts";

export type OverviewRequest = {
  id: string;
  user_id: string;
  player: string | null;
  code: string | null;
  account_email: string | null;
  status: "pending" | "conflict" | "review";
  reason: string | null;
  claimed_name: string | null;
  claimed_email: string | null;
  created_at: string;
  csv: { name: string | null; discord: string | null; patreon_tier: string | null; amount: number | null; tier: PatronTier | null } | null;
  // Otras cuentas que tienen o reclaman el mismo correo.
  others: { name: string | null; code: string | null }[];
};

export type Overview = {
  requests: OverviewRequest[];
  unverified: { user_id: string; player: string | null; code: string | null; account_email: string | null }[];
  without_tier: { email: string; name: string | null; discord: string | null; patreon_tier: string | null; amount: number | null; reason: string }[];
  // Niveles fijados a mano: el CSV no los cambia.
  pinned: {
    user_id: string;
    player: string | null;
    code: string | null;
    tier: PatronTier | null;
    email: string | null;
    pinned_by: string | null;
    pinned_at: string | null;
  }[];
  last_import: { created_at: string; summary: Record<string, number> } | null;
  tiers: Partial<Record<PatronTier, number>>;
};

export type FoundPatron = {
  user_id: string;
  player: string | null;
  code: string | null;
  account_email: string | null;
  tier: PatronTier | null;
  is_patron: boolean;
  link_email: string | null;
  source: "auto" | "manual" | null;
  suspended: boolean;
  pinned: boolean;
};

type Change = { name: string | null; code: string | null; from: PatronTier | null; to: PatronTier | null };

export type CsvPreview = {
  kept: number;
  up: Change[];
  down: Change[];
  entering: Change[];
  leaving: Change[];
  requests_resolved: number;
  conflicts: number;
  members: number;
  without_tier: number;
  unverified: number;
};

export type TierMapRow = { tier_name: string; game_tier: string };

// Los nombres de nivel de Patreon, como se guardan: en minúsculas y sin espacios de más.
export function cleanTierMap(rows: TierMapRow[]): { ok: true; data: { tier_name: string; game_tier: PatronTier }[] } | { ok: false; error: string } {
  const data: { tier_name: string; game_tier: PatronTier }[] = [];
  const seen = new Set<string>();
  for (const row of rows) {
    const name = row.tier_name.toLowerCase().replace(/\s+/g, " ").trim();
    if (name === "") continue;
    if (name.length > 100) return { ok: false, error: "Un nombre de nivel puede tener hasta 100 caracteres." };
    if (!isTier(row.game_tier)) return { ok: false, error: `Elige el nivel del juego para «${name}».` };
    if (seen.has(foldName(name))) return { ok: false, error: `«${name}» está repetido.` };
    seen.add(foldName(name));
    data.push({ tier_name: name, game_tier: row.game_tier });
  }
  return { ok: true, data };
}

export type PatreonSettingsForm = { url: string; template: string; cutAcolito: string; cutHeraldo: string };

export function patreonSettingsData(
  form: PatreonSettingsForm,
): { ok: true; data: { patreon_message_url: string | null; patreon_message_template: string; patron_cut_acolito: number; patron_cut_heraldo: number } } | { ok: false; error: string } {
  const url = form.url.trim();
  if (url !== "" && (!/^https:\/\/\S+$/.test(url) || url.length > 500)) {
    return { ok: false, error: "El enlace tiene que empezar por https:// y no puede llevar espacios (máximo 500)." };
  }
  const template = form.template.trim();
  if (template.length < 1 || template.length > 600) return { ok: false, error: "El mensaje va de 1 a 600 caracteres." };
  const cuts: Partial<TierCuts> = {};
  for (const [key, text] of [["acolito", form.cutAcolito], ["heraldo", form.cutHeraldo]] as const) {
    const n = parseAmount(text);
    if (n === null || n <= 0) return { ok: false, error: "Los cortes son montos en USD mayores que cero." };
    cuts[key] = n;
  }
  const { acolito, heraldo } = cuts as TierCuts;
  if (heraldo <= acolito) return { ok: false, error: "El corte de Heraldo tiene que ser mayor que el de Acólito." };
  return {
    ok: true,
    data: { patreon_message_url: url === "" ? null : url, patreon_message_template: template, patron_cut_acolito: acolito, patron_cut_heraldo: heraldo },
  };
}
