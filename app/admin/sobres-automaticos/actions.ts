"use server";

import { revalidatePath } from "next/cache";
import { requireAdmin } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { UUID_RE } from "@/lib/medals/admin";
import { fetchAllPages } from "@/lib/utils/paginate";
import {
  EMAIL_LIMIT,
  cadenceData,
  emailsError,
  firstData,
  parseEmails,
  ruleData,
  scheduleData,
  intIn,
  pageOfRemoved,
  type Cadence,
  type FirstPack,
  type RuleForm,
  type ScheduleForm,
} from "@/lib/packs/auto-admin";

// Las acciones de sobres automáticos. Cada una verifica is_admin ANTES de usar service_role: una acción de servidor es
// un endpoint propio. Los errores vuelven como dato (en producción Next oculta el mensaje de lo que se lanza).

type Fail = { ok: false; error: string };
export type Result<T = object> = ({ ok: true } & T) | Fail;

const fail = (error: string): Fail => ({ ok: false, error });

// Los mensajes que lanzan las funciones de la base (P0001) están escritos para mostrarse; el resto, no.
const dbError = (error: { message: string; code?: string }): Fail =>
  fail(error.code === "P0001" ? error.message : "No se pudo completar. Intenta de nuevo.");

async function context() {
  const { user } = await requireAdmin();
  return { adminId: user.id, admin: createAdminClient() };
}

type Admin = ReturnType<typeof createAdminClient>;

const refresh = () => revalidatePath("/admin/sobres-automaticos", "layout");

const validIds = (ids: string[]) => ids.length > 0 && ids.every((id) => UUID_RE.test(id));

// Un tipo archivado no se puede elegir.
async function packTypeError(admin: Admin, id: string): Promise<string | null> {
  if (!UUID_RE.test(id)) return "Elige un tipo de sobre.";
  const { data } = await admin.from("pack_types").select("archived_at").eq("id", id).maybeSingle();
  if (!data) return "Ese tipo de sobre no existe.";
  return (data as { archived_at: string | null }).archived_at ? "Ese tipo de sobre está archivado." : null;
}

// ---------------------------------------------------------------------------
// Reglas
// ---------------------------------------------------------------------------

export type RuleReview = { newPlayers: number; immediate: number; totalPlayers: number; notFound: string[] };

// Guarda una regla. Con dryRun hace lo mismo en la base y lo deshace: da los números exactos para avisar. ruleId lo
// genera el formulario, así guardar dos veces no duplica.
export async function saveRule(ruleId: string, form: RuleForm, dryRun: boolean): Promise<Result<RuleReview>> {
  const { adminId, admin } = await context();
  if (!UUID_RE.test(ruleId)) return fail("Esa regla no existe.");
  const parsed = ruleData(form);
  if (!parsed.ok) return fail(parsed.error);
  const emails = parsed.data.audience === "list" ? parseEmails(form.emailsText).emails : [];
  if (emails.length > EMAIL_LIMIT) return fail(emailsError(emails.length) as string);

  const { data, error } = await admin.rpc("admin_save_pack_rule", {
    p_admin_id: adminId,
    p_rule_id: ruleId,
    p_data: parsed.data,
    p_emails: emails,
    p_dry_run: dryRun,
  });
  if (error) return dbError(error);
  if (!dryRun) refresh();
  const r = data as { new_players: number; immediate: number; total_players: number; not_found: string[] };
  return { ok: true, newPlayers: r.new_players, immediate: r.immediate, totalPlayers: r.total_players, notFound: r.not_found };
}

// ---------------------------------------------------------------------------
// Jugadores
// ---------------------------------------------------------------------------

export type PlayerOption = { id: string; name: string | null; code: string | null; email: string };

export async function searchPlayers(term: string): Promise<Result<{ players: PlayerOption[] }>> {
  const { admin } = await context();
  const search = term.trim().slice(0, 200);
  if (search.length < 2) return { ok: true, players: [] };
  const { data, error } = await admin.rpc("admin_list_users", { p_search: search, p_limit: 8, p_offset: 0 });
  if (error) return dbError(error);
  const rows = (data ?? []) as { id: string; display_name: string | null; player_code: string | null; email: string | null }[];
  return { ok: true, players: rows.map((u) => ({ id: u.id, name: u.display_name, code: u.player_code, email: u.email ?? "" })) };
}

export type CustomForm = ScheduleForm & FirstPack & { note: string };

// Una programación personalizada. rowId lo genera el formulario (guardar dos veces no duplica).
export async function createSchedule(rowId: string, userId: string, form: CustomForm): Promise<Result> {
  const { adminId, admin } = await context();
  if (!UUID_RE.test(rowId) || !UUID_RE.test(userId)) return fail("Elige un jugador de la lista.");
  const schedule = scheduleData(form);
  if (!schedule.ok) return fail(schedule.error);
  const first = firstData(form);
  if (!first.ok) return fail(first.error);
  const { error } = await admin.rpc("admin_create_pack_schedule", {
    p_admin_id: adminId,
    p_row_id: rowId,
    p_user_id: userId,
    p_data: { ...schedule.data, ...first.data, note: form.note },
  });
  if (error) return dbError(error);
  refresh();
  return { ok: true };
}

export type SchedulePatch = {
  pack_type_id?: string;
  cadence?: "monthly" | "every_days";
  day_of_month?: number | null;
  every_days?: number | null;
  quantity?: number;
  max_stored?: number | null;
  is_active?: boolean;
  note?: string;
};

const PATCH_KEYS = ["pack_type_id", "cadence", "day_of_month", "every_days", "quantity", "max_stored", "is_active", "note"];

function patchError(patch: SchedulePatch): string | null {
  const keys = Object.keys(patch);
  if (keys.length === 0 || keys.some((k) => !PATCH_KEYS.includes(k))) return "No hay nada que cambiar.";
  if (patch.cadence !== undefined) {
    const c = cadenceData({ cadence: patch.cadence, day: String(patch.day_of_month), every: String(patch.every_days) });
    if (!c.ok) return c.error;
  }
  if (patch.quantity !== undefined && intIn(String(patch.quantity), 1, 1000) === null) return "La cantidad de sobres va de 1 a 1000.";
  if (patch.max_stored != null && intIn(String(patch.max_stored), 1, 100000) === null) return "El máximo va de 1 a 100000.";
  return null;
}

// Cambia una o muchas programaciones (solo lo que venga en patch).
export async function updateSchedules(rowIds: string[], patch: SchedulePatch): Promise<Result<{ updated: number }>> {
  const { adminId, admin } = await context();
  if (!validIds(rowIds)) return fail("Selecciona al menos una programación.");
  const problem = patchError(patch) ?? (patch.pack_type_id !== undefined ? await packTypeError(admin, patch.pack_type_id) : null);
  if (problem) return fail(problem);
  const { data, error } = await admin.rpc("admin_update_pack_schedules", { p_admin_id: adminId, p_row_ids: rowIds, p_patch: patch });
  if (error) return dbError(error);
  refresh();
  return { ok: true, updated: (data as { updated: number }).updated };
}

// Quita programaciones. Con dryRun solo cuenta, para la confirmación.
export async function removeSchedules(rowIds: string[], dryRun: boolean): Promise<Result<{ removed: number; unclaimed: number }>> {
  const { adminId, admin } = await context();
  if (!validIds(rowIds)) return fail("Selecciona al menos una programación.");
  const { data, error } = await admin.rpc("admin_remove_pack_schedules", { p_admin_id: adminId, p_row_ids: rowIds, p_dry_run: dryRun });
  if (error) return dbError(error);
  if (!dryRun) refresh();
  const r = data as { removed: number; unclaimed: number };
  return { ok: true, removed: r.removed, unclaimed: r.unclaimed };
}

// ---------------------------------------------------------------------------
// Correos (masivo y patrons). Siempre se resuelven en el servidor.
// ---------------------------------------------------------------------------

export type FoundPlayer = { userId: string; email: string; name: string | null; code: string | null; isPatron: boolean };

type Lookup = { found: FoundPlayer[]; notFound: string[]; duplicates: number; ignored: number };

async function lookup(admin: Admin, adminId: string, text: string): Promise<Result<Lookup>> {
  const parsed = parseEmails(text);
  const problem = emailsError(parsed.emails.length);
  if (problem) return fail(problem);
  const { data, error } = await admin.rpc("admin_lookup_emails", { p_admin_id: adminId, p_emails: parsed.emails });
  if (error) return dbError(error);
  const r = data as {
    found: { user_id: string; email: string; name: string | null; player_code: string | null; is_patron: boolean }[];
    not_found: string[];
  };
  return {
    ok: true,
    found: r.found.map((f) => ({ userId: f.user_id, email: f.email, name: f.name, code: f.player_code, isPatron: f.is_patron })),
    notFound: r.not_found,
    duplicates: parsed.duplicates,
    ignored: parsed.ignored,
  };
}

export type EmailReview = Lookup & { schedules: { id: string; userId: string; packTypeId: string }[] };

// «Revisar» del masivo: quiénes tienen cuenta y qué programaciones tienen ya.
export async function reviewEmails(text: string): Promise<Result<EmailReview>> {
  const { adminId, admin } = await context();
  const found = await lookup(admin, adminId, text);
  if (!found.ok) return found;
  const ids = found.found.map((f) => f.userId);
  let rows: { id: string; user_id: string; pack_type_id: string }[] = [];
  // De a 100 cuentas, para que la consulta no se pase de larga.
  for (let i = 0; i < ids.length; i += 100) {
    const chunk = ids.slice(i, i + 100);
    rows = rows.concat(
      await fetchAllPages<{ id: string; user_id: string; pack_type_id: string }>((from, to) =>
        admin.from("pack_rule_players").select("id, user_id, pack_type_id").in("user_id", chunk).is("removed_at", null).order("id").range(from, to),
      ),
    );
  }
  return { ...found, schedules: rows.map((r) => ({ id: r.id, userId: r.user_id, packTypeId: r.pack_type_id })) };
}

export type BulkForm = ScheduleForm & FirstPack;
export type BulkResult = { created: number; updated: number; skipped: number; immediate: number };

export async function applySchedules(text: string, form: BulkForm, existing: "update" | "skip", dryRun: boolean): Promise<Result<BulkResult>> {
  const { adminId, admin } = await context();
  const schedule = scheduleData(form);
  if (!schedule.ok) return fail(schedule.error);
  const first = firstData(form);
  if (!first.ok) return fail(first.error);
  const problem = await packTypeError(admin, schedule.data.pack_type_id);
  if (problem) return fail(problem);
  const found = await lookup(admin, adminId, text);
  if (!found.ok) return found;
  if (found.found.length === 0) return fail("Ninguno de esos correos tiene cuenta.");

  const { data, error } = await admin.rpc("admin_apply_pack_schedules", {
    p_admin_id: adminId,
    p_user_ids: found.found.map((f) => f.userId),
    p_data: { ...schedule.data, ...first.data },
    p_existing: existing,
    p_dry_run: dryRun,
  });
  if (error) return dbError(error);
  if (!dryRun) refresh();
  const r = data as BulkResult;
  return { ok: true, created: r.created, updated: r.updated, skipped: r.skipped, immediate: r.immediate };
}

export type PatronMode = "add" | "remove" | "replace";
export type PatronReview = { entering: number; leaving: number; unchanged: number; notFound: string[]; activeRules: number };

// La revisión antes de cambiar patrons: cuántos entran, cuántos salen y los correos sin cuenta.
export async function reviewPatrons(mode: PatronMode, text: string): Promise<Result<PatronReview>> {
  const { adminId, admin } = await context();
  const found = await lookup(admin, adminId, text);
  if (!found.ok) return found;
  if (found.found.length === 0) return fail("Ninguno de esos correos tiene cuenta.");
  const { count } = await admin.from("pack_rules").select("id", { count: "exact", head: true }).eq("audience", "patrons").eq("is_active", true);
  const activeRules = count ?? 0;
  const patrons = found.found.filter((f) => f.isPatron).length;
  const others = found.found.length - patrons;
  const base = { ok: true as const, notFound: found.notFound, activeRules };

  if (mode === "add") return { ...base, entering: others, leaving: 0, unchanged: patrons };
  if (mode === "remove") return { ...base, entering: 0, leaving: patrons, unchanged: others };
  if (mode !== "replace") return fail("Elige qué hacer con los correos.");
  const { data, error } = await admin.rpc("admin_replace_patrons", {
    p_admin_id: adminId,
    p_user_ids: found.found.map((f) => f.userId),
    p_dry_run: true,
  });
  if (error) return dbError(error);
  const r = data as { entering: number; leaving: number; staying: number };
  return { ...base, entering: r.entering, leaving: r.leaving, unchanged: r.staying };
}

export async function applyPatrons(mode: PatronMode, text: string): Promise<Result> {
  const { adminId, admin } = await context();
  const found = await lookup(admin, adminId, text);
  if (!found.ok) return found;
  if (found.found.length === 0) return fail("Ninguno de esos correos tiene cuenta.");
  const ids = found.found.map((f) => f.userId);
  if (mode !== "add" && mode !== "remove" && mode !== "replace") return fail("Elige qué hacer con los correos.");
  const { error } =
    mode === "replace"
      ? await admin.rpc("admin_replace_patrons", { p_admin_id: adminId, p_user_ids: ids, p_dry_run: false })
      : await admin.rpc("set_patron", { p_admin_id: adminId, p_user_ids: ids, p_es_patron: mode === "add" });
  if (error) return dbError(error);
  refresh();
  return { ok: true };
}

// ---------------------------------------------------------------------------
// Quitadas y «Devolver»
// ---------------------------------------------------------------------------

export type RemovedItem = {
  id: string;
  name: string | null;
  code: string | null;
  // Para distinguir las personalizadas (un jugador puede tener varias).
  packType: string;
  cadence: Cadence;
  day: number | null;
  every: number | null;
  // Falso: es de una regla de Patreons y ya no lo es.
  canRestore: boolean;
};

type RemovedRow = {
  id: string;
  user_id: string;
  pack_type_id: string;
  cadence: Cadence;
  day_of_month: number | null;
  every_days: number | null;
};

// Las quitadas de una regla (ruleId) o las personalizadas quitadas (null), sin correos.
export async function listRemoved(
  ruleId: string | null,
  search: string,
  page: number,
): Promise<Result<{ items: RemovedItem[]; total: number; page: number; pages: number; all: number }>> {
  const { admin } = await context();
  if (ruleId !== null && !UUID_RE.test(ruleId)) return fail("Esa regla no existe.");
  const rows = await fetchAllPages<RemovedRow>((from, to) => {
    const query = admin
      .from("pack_rule_players")
      .select("id, user_id, pack_type_id, cadence, day_of_month, every_days")
      .not("removed_at", "is", null);
    return (ruleId ? query.eq("rule_id", ruleId) : query.is("rule_id", null))
      .order("removed_at", { ascending: false })
      .order("id")
      .range(from, to);
  });

  let patronsOnly = false;
  if (ruleId) {
    const { data } = await admin.from("pack_rules").select("audience").eq("id", ruleId).maybeSingle();
    patronsOnly = (data as { audience: string } | null)?.audience === "patrons";
  }

  const ids = [...new Set(rows.map((r) => r.user_id))];
  const profiles = new Map<string, { display_name: string | null; player_code: string | null; is_patron: boolean }>();
  for (let i = 0; i < ids.length; i += 100) {
    const { data, error } = await admin.from("profiles").select("id, display_name, player_code, is_patron").in("id", ids.slice(i, i + 100));
    if (error) return dbError(error);
    for (const p of (data ?? []) as { id: string; display_name: string | null; player_code: string | null; is_patron: boolean }[]) {
      profiles.set(p.id, p);
    }
  }
  const { data: types } = await admin.from("pack_types").select("id, name");
  const typeNames = new Map(((types ?? []) as { id: string; name: string }[]).map((t) => [t.id, t.name]));

  const items = rows.map((r) => ({
    id: r.id,
    name: profiles.get(r.user_id)?.display_name ?? null,
    code: profiles.get(r.user_id)?.player_code ?? null,
    packType: typeNames.get(r.pack_type_id) ?? "Tipo de sobre",
    cadence: r.cadence,
    day: r.day_of_month,
    every: r.every_days,
    canRestore: !patronsOnly || Boolean(profiles.get(r.user_id)?.is_patron),
  }));
  return { ok: true, ...pageOfRemoved(items, search.slice(0, 200), page), all: items.length };
}

type RuleValues = {
  pack_type_id: string;
  audience: string;
  cadence: Cadence;
  day_of_month: number | null;
  every_days: number | null;
  quantity: number;
  max_stored: number | null;
  starts_on: string | null;
};

const NOT_PATRON = "Ya no es Patreon: márcalo primero en la pestaña Patreons.";

async function isPatron(admin: Admin, userId: string): Promise<boolean> {
  const { data } = await admin.from("profiles").select("is_patron").eq("id", userId).maybeSingle();
  return Boolean((data as { is_patron: boolean } | null)?.is_patron);
}

// Devuelve una programación quitada: sin sobres guardados y con el primero en la siguiente fecha (nunca de inmediato),
// así quitar y devolver no regala nada. Las de una regla vuelven con los valores actuales de la regla; si la regla
// está apagada no acumulan hasta que se encienda. La escritura es UN solo UPDATE que exige que siga quitada: dos
// clics o dos pestañas no hacen nada de más.
export async function restoreSchedule(rowId: string): Promise<Result<{ restored: boolean }>> {
  const { admin } = await context();
  if (!UUID_RE.test(rowId)) return fail("Esa programación no existe.");
  const { data: found, error } = await admin
    .from("pack_rule_players")
    .select("rule_id, user_id, cadence, day_of_month, every_days, removed_at")
    .eq("id", rowId)
    .maybeSingle();
  if (error) return dbError(error);
  const row = found as (Omit<RemovedRow, "id" | "pack_type_id"> & { rule_id: string | null; removed_at: string | null }) | null;
  if (!row) return fail("Esa programación no existe.");
  if (!row.removed_at) return { ok: true, restored: false };

  let rule: RuleValues | null = null;
  if (row.rule_id) {
    const res = await admin
      .from("pack_rules")
      .select("pack_type_id, audience, cadence, day_of_month, every_days, quantity, max_stored, starts_on")
      .eq("id", row.rule_id)
      .maybeSingle();
    if (res.error) return dbError(res.error);
    rule = res.data as RuleValues | null;
    if (!rule) return fail("Esa regla no existe.");
    if (rule.audience === "patrons" && !(await isPatron(admin, row.user_id))) return fail(NOT_PATRON);
  }

  // La hora del juego y las fechas salen de la base, nunca del servidor de la app.
  const now = await admin.rpc("game_now");
  if (now.error) return dbError(now.error);
  const schedule = rule ?? row;
  const dates = { p_cadence: schedule.cadence, p_day_of_month: schedule.day_of_month, p_every_days: schedule.every_days };
  const next = rule
    ? await admin.rpc("pack_schedule_first", { ...dates, p_first_immediately: false, p_starts_on: rule.starts_on, p_base: now.data })
    : await admin.rpc("pack_schedule_next", { ...dates, p_ref: now.data });
  if (next.error) return dbError(next.error);

  const ruleValues = rule
    ? {
        pack_type_id: rule.pack_type_id,
        cadence: rule.cadence,
        day_of_month: rule.day_of_month,
        every_days: rule.every_days,
        quantity: rule.quantity,
        max_stored: rule.max_stored,
      }
    : {};
  const updated = await admin
    .from("pack_rule_players")
    .update({ ...ruleValues, removed_at: null, is_active: true, paused_by_patron: false, stored_count: 0, next_due_at: next.data })
    .eq("id", rowId)
    .not("removed_at", "is", null)
    .select("id");
  if (updated.error) return dbError(updated.error);
  const restored = (updated.data ?? []).length > 0;

  // Si justo lo quitaron de Patreon mientras tanto, queda pausada como las demás.
  if (restored && rule?.audience === "patrons" && !(await isPatron(admin, row.user_id))) {
    await admin.from("pack_rule_players").update({ is_active: false, paused_by_patron: true }).eq("id", rowId);
  }
  refresh();
  return { ok: true, restored };
}
