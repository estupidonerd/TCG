"use server";

import { ADMIN } from "@/lib/admin/routes";
import { revalidatePath } from "next/cache";
import { requireAdmin } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import {
  MAX_FILE_BYTES,
  parseEpisodesCsv,
  parseQuotesCsv,
  type RowError,
} from "@/lib/podcast/import-parse";
import type { ImportReview, SimpleResult } from "@/lib/podcast/types";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

const plural = (n: number, one: string, many: string) => `${n.toLocaleString("es-CO")} ${n === 1 ? one : many}`;

function checkText(text: unknown): string | null {
  if (typeof text !== "string" || text.trim() === "") return "El archivo está vacío.";
  if (Buffer.byteLength(text, "utf8") > MAX_FILE_BYTES) return "El archivo pesa más de 2 MB. Divídelo en varios.";
  if (text.includes("�")) {
    return "El archivo no está en UTF-8 (se ven caracteres rotos). En Excel o Sheets guárdalo como «CSV UTF-8».";
  }
  return null;
}

function mergeErrors(a: RowError[], b: RowError[]): RowError[] {
  return [...a, ...b].sort((x, y) => x.row - y.row);
}

type RpcErrors = { row: number; message: string }[];

function rpcFailure(message: string): { ok: false; error: string } {
  if (message.includes("demasiadas_filas")) return { ok: false, error: "El archivo tiene más de 5.000 filas. Divídelo." };
  return { ok: false, error: "No se pudo completar. Intenta de nuevo." };
}

// ---------------------------------------------------------------------------
// Episodios. Revisar = simulacro (no escribe). Aplicar = guarda.
// ---------------------------------------------------------------------------
async function runEpisodes(text: string, dryRun: boolean): Promise<ImportReview> {
  await requireAdmin();
  const bad = checkText(text);
  if (bad) return { ok: false, error: bad };

  const parsed = parseEpisodesCsv(text);
  if (parsed.fatal) return { ok: false, error: parsed.fatal };

  let counts = { new: 0, updated: 0, unchanged: 0, linked_cards: 0 };
  let dbErrors: RpcErrors = [];
  let warnings: RpcErrors = [];
  if (parsed.rows.length > 0) {
    const admin = createAdminClient();
    const { data, error } = await admin.rpc("admin_import_podcast_episodes", {
      p_rows: parsed.rows,
      p_dry_run: dryRun,
    });
    if (error) return rpcFailure(error.message);
    const r = data as typeof counts & { errors: RpcErrors; warnings?: RpcErrors };
    counts = { new: r.new, updated: r.updated, unchanged: r.unchanged, linked_cards: r.linked_cards };
    dbErrors = r.errors;
    warnings = r.warnings ?? [];
  }
  const errors = mergeErrors(parsed.errors, dbErrors);
  if (!dryRun) revalidatePath(ADMIN.podcast, "layout");

  return {
    ok: true,
    applied: !dryRun,
    rowCount: parsed.rows.length + new Set(parsed.errors.map((e) => e.row)).size,
    summary: [
      { label: dryRun ? "Obras nuevas" : "Obras nuevas guardadas", value: counts.new, tone: "good" },
      {
        label: dryRun ? "Actualizarían una que ya existe" : "Obras actualizadas",
        value: counts.updated,
        tone: "good",
      },
      { label: "Sin cambios (ya estaban igual)", value: counts.unchanged },
      { label: "Filas con error (no se guardan)", value: new Set(errors.map((e) => e.row)).size, tone: "bad" },
    ],
    writable: counts.new + counts.updated,
    errors,
    warnings,
    ignoredColumns: parsed.ignoredColumns,
    note:
      counts.linked_cards > 0
        ? `${plural(counts.linked_cards, "obra nueva", "obras nuevas")} ${dryRun ? "quedaría vinculada" : "quedó vinculada"} a una carta por su nombre.`
        : null,
  };
}

export async function reviewEpisodesCsv(text: string): Promise<ImportReview> {
  return runEpisodes(text, true);
}
export async function applyEpisodesCsv(text: string): Promise<ImportReview> {
  return runEpisodes(text, false);
}

// ---------------------------------------------------------------------------
// Frases
// ---------------------------------------------------------------------------
async function runQuotes(text: string, dryRun: boolean): Promise<ImportReview> {
  await requireAdmin();
  const bad = checkText(text);
  if (bad) return { ok: false, error: bad };

  const parsed = parseQuotesCsv(text);
  if (parsed.fatal) return { ok: false, error: parsed.fatal };

  let counts = { new: 0, duplicates: 0, unspecified: 0 };
  let dbErrors: RpcErrors = [];
  if (parsed.rows.length > 0) {
    const admin = createAdminClient();
    const { data, error } = await admin.rpc("admin_import_podcast_quotes", {
      p_rows: parsed.rows,
      p_dry_run: dryRun,
    });
    if (error) return rpcFailure(error.message);
    const r = data as typeof counts & { errors: RpcErrors };
    counts = { new: r.new, duplicates: r.duplicates, unspecified: r.unspecified ?? 0 };
    dbErrors = r.errors;
  }
  const errors = mergeErrors(parsed.errors, dbErrors);
  if (!dryRun) revalidatePath(ADMIN.podcast, "layout");

  return {
    ok: true,
    applied: !dryRun,
    rowCount: parsed.rows.length + new Set(parsed.errors.map((e) => e.row)).size,
    summary: [
      { label: dryRun ? "Frases nuevas" : "Frases nuevas guardadas", value: counts.new, tone: "good" },
      ...(counts.unspecified > 0
        ? [{ label: "…de ellas, con la obra sin precisar (se enlazan a la primera obra del episodio)", value: counts.unspecified }]
        : []),
      { label: "Ya estaban (se omiten)", value: counts.duplicates },
      { label: "Filas con error (no se guardan)", value: new Set(errors.map((e) => e.row)).size, tone: "bad" },
    ],
    writable: counts.new,
    errors,
    warnings: [],
    ignoredColumns: parsed.ignoredColumns,
    note: null,
  };
}

export async function reviewQuotesCsv(text: string): Promise<ImportReview> {
  return runQuotes(text, true);
}
export async function applyQuotesCsv(text: string): Promise<ImportReview> {
  return runQuotes(text, false);
}

// ---------------------------------------------------------------------------
// Ver y buscar: activar o apagar una frase y vincular o quitar la carta de un
// episodio. Escriben directo con service_role después de requireAdmin().
// ---------------------------------------------------------------------------
export async function setQuoteActive(quoteId: string, active: boolean): Promise<SimpleResult> {
  await requireAdmin();
  if (!UUID.test(quoteId) || typeof active !== "boolean") return { ok: false, error: "Dato no válido." };
  const admin = createAdminClient();
  const { error } = await admin.from("podcast_quotes").update({ active }).eq("id", quoteId);
  if (error) return { ok: false, error: "No se pudo cambiar la frase. Intenta de nuevo." };
  revalidatePath(ADMIN.podcast, "layout");
  return { ok: true };
}

const norm = (s: string) => s.trim().replace(/\s+/g, " ").toLowerCase();

// Vincula solo si el nombre coincide con UNA carta (se vuelve a comprobar aquí).
export async function linkEpisodeCard(episodeId: string): Promise<SimpleResult> {
  await requireAdmin();
  if (!UUID.test(episodeId)) return { ok: false, error: "Dato no válido." };
  const admin = createAdminClient();
  const { data: episode, error } = await admin
    .from("podcast_episodes")
    .select("work_title")
    .eq("id", episodeId)
    .maybeSingle();
  if (error || !episode) return { ok: false, error: "Ese episodio ya no existe." };

  const { data: cards, error: cardsError } = await admin
    .from("cards")
    .select("id, name")
    .ilike("name", String(episode.work_title).trim().replace(/[\\%_]/g, "\\$&"));
  if (cardsError) return { ok: false, error: "No se pudo buscar la carta. Intenta de nuevo." };
  const matches = (cards ?? []).filter((c) => norm(String(c.name)) === norm(String(episode.work_title)));
  if (matches.length === 0) return { ok: false, error: "Ya no hay una carta con ese nombre." };
  if (matches.length > 1) return { ok: false, error: "Hay varias cartas con ese nombre; no se puede vincular sola." };

  const { error: updateError } = await admin
    .from("podcast_episodes")
    .update({ card_id: matches[0].id })
    .eq("id", episodeId);
  if (updateError) return { ok: false, error: "No se pudo vincular. Intenta de nuevo." };
  revalidatePath(ADMIN.podcast, "layout");
  return { ok: true };
}

export async function unlinkEpisodeCard(episodeId: string): Promise<SimpleResult> {
  await requireAdmin();
  if (!UUID.test(episodeId)) return { ok: false, error: "Dato no válido." };
  const admin = createAdminClient();
  const { error } = await admin.from("podcast_episodes").update({ card_id: null }).eq("id", episodeId);
  if (error) return { ok: false, error: "No se pudo quitar el vínculo. Intenta de nuevo." };
  revalidatePath(ADMIN.podcast, "layout");
  return { ok: true };
}
