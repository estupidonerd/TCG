"use server";

import { ADMIN } from "@/lib/admin/routes";
import { revalidatePath } from "next/cache";
import { requireAdmin } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { UUID_RE } from "@/lib/medals/admin";
import { CSV_MAX_BYTES, readPatreonCsv, type TierMap } from "@/lib/patreon/csv";
import {
  cleanTierMap,
  patreonSettingsData,
  type CsvPreview,
  type FoundPatron,
  type PatreonSettingsForm,
  type TierMapRow,
} from "@/lib/patreon/admin";
import { PATRON_TIERS, isTier } from "@/lib/patreon/shared";

// Las acciones de Patreon. Cada una verifica is_admin ANTES de usar service_role: una acción de servidor es un
// endpoint propio. Los errores vuelven como dato.

type Fail = { ok: false; error: string };
export type Result<T = object> = ({ ok: true } & T) | Fail;

const fail = (error: string): Fail => ({ ok: false, error });
const dbError = (error: { message: string; code?: string }): Fail =>
  fail(error.code === "P0001" ? error.message : "No se pudo completar. Intenta de nuevo.");

async function context() {
  const { user } = await requireAdmin();
  return { adminId: user.id, admin: createAdminClient() };
}

// Todo el admin: el aviso de arriba sale en cada pantalla.
const refresh = () => revalidatePath(ADMIN.inicio, "layout");

export async function reviewRequest(
  requestId: string,
  approve: boolean,
  tier: string,
  email: string,
  name: string,
  note: string,
  pin: boolean,
): Promise<Result> {
  const { adminId, admin } = await context();
  if (!UUID_RE.test(requestId)) return fail("Esa solicitud no existe.");
  if (approve && !isTier(tier)) return fail("Elige el nivel de Patreon.");
  const { error } = await admin.rpc("review_patron_request", {
    p_admin_id: adminId,
    p_request_id: requestId,
    p_approve: approve,
    p_tier: approve ? tier : null,
    p_patreon_email: email || null,
    p_patreon_name: name || null,
    p_note: note || null,
    p_pin: pin === true,
  });
  if (error) return dbError(error);
  refresh();
  return { ok: true };
}

export async function assignEmail(email: string, userId: string, tier: string, note: string, pin: boolean): Promise<Result<{ losers: number }>> {
  const { adminId, admin } = await context();
  if (!UUID_RE.test(userId)) return fail("Esa cuenta no existe.");
  const { data, error } = await admin.rpc("admin_assign_patron_email", {
    p_admin_id: adminId,
    p_email: email,
    p_user_id: userId,
    p_tier: isTier(tier) ? tier : null,
    p_note: note || null,
    p_pin: pin === true,
  });
  if (error) return dbError(error);
  refresh();
  return { ok: true, losers: (data as { losers: number }).losers };
}

export async function setTier(userId: string, tier: string, email: string, pin: boolean): Promise<Result> {
  const { adminId, admin } = await context();
  if (!UUID_RE.test(userId)) return fail("Esa cuenta no existe.");
  if (tier !== "" && !isTier(tier)) return fail("Elige el nivel de Patreon.");
  const { error } = await admin.rpc("admin_set_patron_tier", {
    p_admin_id: adminId,
    p_user_id: userId,
    p_tier: tier || null,
    p_email: email || null,
    p_pin: pin === true,
  });
  if (error) return dbError(error);
  refresh();
  return { ok: true };
}

// Suelta un nivel fijado: desde el siguiente CSV vuelve a mandar la lista.
export async function releasePin(userId: string): Promise<Result> {
  const { adminId, admin } = await context();
  if (!UUID_RE.test(userId)) return fail("Esa cuenta no existe.");
  const { error } = await admin.rpc("admin_release_patron_pin", { p_admin_id: adminId, p_user_id: userId });
  if (error) return dbError(error);
  refresh();
  return { ok: true };
}

export async function searchPlayers(search: string): Promise<Result<{ players: FoundPatron[] }>> {
  const { adminId, admin } = await context();
  const { data, error } = await admin.rpc("admin_search_patrons", { p_admin_id: adminId, p_search: search.slice(0, 200) });
  if (error) return dbError(error);
  return { ok: true, players: data as FoundPatron[] };
}

// Lee el archivo en el servidor y lo aplica (o solo lo revisa). El archivo no se guarda.
async function runCsv(form: FormData, apply: boolean): Promise<Result<{ preview: CsvPreview; noEmail: number; discarded: number; formerFree: number; rows: number }>> {
  const { adminId, admin } = await context();
  const file = form.get("file");
  if (!(file instanceof File) || file.size === 0) return fail("Elige el archivo CSV que exporta Patreon.");
  if (file.size > CSV_MAX_BYTES) return fail("El archivo pesa más de 4 MB.");

  const [map, settings] = await Promise.all([
    admin.from("patron_tier_map").select("tier_name, game_tier"),
    admin.from("game_settings").select("patron_cut_acolito, patron_cut_heraldo").eq("id", true).single(),
  ]);
  if (map.error || settings.error) return fail("No se pudieron leer los niveles. Intenta de nuevo.");
  const cuts = settings.data as { patron_cut_acolito: number; patron_cut_heraldo: number };
  const parsed = readPatreonCsv(await file.text(), (map.data ?? []) as TierMap, {
    acolito: Number(cuts.patron_cut_acolito),
    heraldo: Number(cuts.patron_cut_heraldo),
  });
  if (!parsed.ok) return fail(parsed.error);

  const { data, error } = apply
    ? await admin.rpc("patron_csv_apply", { p_admin_id: adminId, p_members: parsed.members })
    : await admin.rpc("patron_csv_preview", { p_admin_id: adminId, p_members: parsed.members });
  if (error) return dbError(error);
  if (apply) refresh();
  return { ok: true, preview: data as CsvPreview, noEmail: parsed.noEmail, discarded: parsed.discarded, formerFree: parsed.formerFree, rows: parsed.rows };
}

export async function previewCsv(form: FormData) {
  return runCsv(form, false);
}

export async function applyCsv(form: FormData) {
  return runCsv(form, true);
}

export async function saveSettings(form: PatreonSettingsForm): Promise<Result> {
  const { admin } = await context();
  const parsed = patreonSettingsData(form);
  if (!parsed.ok) return fail(parsed.error);
  const { error } = await admin.from("game_settings").update(parsed.data).eq("id", true);
  if (error) return fail("No se pudo guardar. Intenta de nuevo.");
  refresh();
  return { ok: true };
}

export async function saveTierMap(rows: TierMapRow[]): Promise<Result> {
  const { admin } = await context();
  const parsed = cleanTierMap(rows);
  if (!parsed.ok) return fail(parsed.error);
  const current = await admin.from("patron_tier_map").select("tier_name");
  if (current.error) return fail("No se pudo guardar. Intenta de nuevo.");
  if (parsed.data.length > 0) {
    const { error } = await admin.from("patron_tier_map").upsert(parsed.data, { onConflict: "tier_name" });
    if (error) return fail("No se pudo guardar. Intenta de nuevo.");
  }
  const keep = new Set(parsed.data.map((r) => r.tier_name));
  for (const { tier_name } of (current.data ?? []) as { tier_name: string }[]) {
    if (keep.has(tier_name)) continue;
    const { error } = await admin.from("patron_tier_map").delete().eq("tier_name", tier_name);
    if (error) return fail("No se pudo borrar un nombre. Intenta de nuevo.");
  }
  refresh();
  return { ok: true };
}

export async function saveTierMedals(medals: Record<string, string>): Promise<Result> {
  const { admin } = await context();
  for (const tier of PATRON_TIERS) {
    const id = medals[tier] ?? "";
    if (id !== "" && !UUID_RE.test(id)) return fail("Esa medalla no existe.");
    const { error } = await admin.from("patron_tier_medals").upsert({ game_tier: tier, medal_id: id || null }, { onConflict: "game_tier" });
    if (error) return fail("No se pudo guardar. Intenta de nuevo.");
  }
  refresh();
  return { ok: true };
}
