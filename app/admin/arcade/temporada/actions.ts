"use server";

import { ADMIN } from "@/lib/admin/routes";
import { revalidatePath } from "next/cache";
import { requireAdmin } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { arcadePath } from "@/lib/challenges/routes";
import { removeShopImage, uploadShopImage } from "@/lib/shop/image-storage";
import {
  adminSeasonError,
  parseAnnouncement,
  parseCreateSeason,
  parsePrize,
  parseSetEnd,
} from "@/lib/seasons/admin";
import type { AdminSeason } from "@/lib/seasons/types";

export type SeasonActionResult = { ok: true; message?: string } | { ok: false; error: string };

type AdminClient = ReturnType<typeof createAdminClient>;

const FOLDER = "seasons" as const;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function refresh() {
  revalidatePath(ADMIN.inicio, "layout");
  revalidatePath(ADMIN.temporada);
  revalidatePath(arcadePath("temporada"));
}

function seasonId(formData: FormData): string | null {
  const id = String(formData.get("season_id") ?? "").trim();
  return UUID.test(id) ? id : null;
}

async function loadSeason(admin: AdminClient, id: string): Promise<AdminSeason | null> {
  const { data } = await admin.from("seasons").select("*").eq("id", id).maybeSingle();
  return (data as AdminSeason | null) ?? null;
}

// Lee un campo de imagen del formulario: un archivo nuevo, «quitar», o nada (se conserva la actual).
async function readImage(
  admin: AdminClient,
  formData: FormData,
  field: string,
  current: string | null,
): Promise<{ url: string | null; uploaded: string | null }> {
  const file = formData.get(field);
  if (file instanceof File && file.size > 0) {
    const url = await uploadShopImage(admin, file, FOLDER);
    return { url, uploaded: url };
  }
  if (formData.get(`remove_${field}`) === "on") return { url: null, uploaded: null };
  return { url: current, uploaded: null };
}

// Crea una temporada (abierta o con fecha de fin). Con fecha de fin, el nombre de la siguiente es obligatorio y se
// crea también; todo en una sola transacción de la base.
export async function createSeason(formData: FormData): Promise<SeasonActionResult> {
  await requireAdmin();
  const parsed = parseCreateSeason(formData);
  if (!parsed.ok) return { ok: false, error: parsed.error };
  const admin = createAdminClient();
  const uploaded: string[] = [];
  try {
    const cover = await readImage(admin, formData, "cover", null);
    if (cover.uploaded) uploaded.push(cover.uploaded);
    const nextCover = await readImage(admin, formData, "next_cover", null);
    if (nextCover.uploaded) uploaded.push(nextCover.uploaded);
    const { error } = await admin.rpc("admin_create_season", {
      p_name: parsed.value.name,
      p_cover_url: cover.url,
      p_starts_at: parsed.value.startsAt,
      p_ends_at: parsed.value.endsAt,
      p_next_name: parsed.value.nextName,
      p_next_cover_url: nextCover.url,
    });
    if (error) throw new Error(error.message);
  } catch (e) {
    for (const url of uploaded) await removeShopImage(admin, url, FOLDER);
    return { ok: false, error: adminSeasonError(e instanceof Error ? e.message : null) };
  }
  refresh();
  return { ok: true, message: "Temporada creada." };
}

// Edita el nombre y la portada (conserva el premio tal como está).
export async function updateSeason(formData: FormData): Promise<SeasonActionResult> {
  await requireAdmin();
  const id = seasonId(formData);
  if (!id) return { ok: false, error: "Esa temporada no existe." };
  const name = String(formData.get("name") ?? "").trim();
  const admin = createAdminClient();
  const current = await loadSeason(admin, id);
  if (!current) return { ok: false, error: "Esa temporada no existe." };
  let uploaded: string | null = null;
  try {
    const cover = await readImage(admin, formData, "cover", current.cover_url);
    uploaded = cover.uploaded;
    const { error } = await admin.rpc("admin_update_season", {
      p_season_id: id,
      p_name: name === "" ? null : name,
      p_cover_url: cover.url,
      p_prize_text: current.prize_text,
      p_prize_image_url: current.prize_image_url,
      p_winners_count: current.winners_count,
    });
    if (error) throw new Error(error.message);
    if (current.cover_url && current.cover_url !== cover.url) await removeShopImage(admin, current.cover_url, FOLDER);
  } catch (e) {
    if (uploaded) await removeShopImage(admin, uploaded, FOLDER);
    return { ok: false, error: adminSeasonError(e instanceof Error ? e.message : null) };
  }
  refresh();
  return { ok: true, message: "Guardado." };
}

// Configura o edita el premio (imagen, texto y cantidad de ganadores). La base cuida las reglas: los ganadores solo
// pueden subir y el premio ya configurado no se puede quitar.
export async function savePrize(formData: FormData): Promise<SeasonActionResult> {
  await requireAdmin();
  const id = seasonId(formData);
  if (!id) return { ok: false, error: "Esa temporada no existe." };
  const parsed = parsePrize(formData);
  if (!parsed.ok) return { ok: false, error: parsed.error };
  const admin = createAdminClient();
  const current = await loadSeason(admin, id);
  if (!current) return { ok: false, error: "Esa temporada no existe." };
  let uploaded: string | null = null;
  try {
    const image = await readImage(admin, formData, "prize_image", current.prize_image_url);
    uploaded = image.uploaded;
    const { error } = await admin.rpc("admin_update_season", {
      p_season_id: id,
      p_name: null,
      p_cover_url: current.cover_url,
      p_prize_text: parsed.value.text,
      p_prize_image_url: image.url,
      p_winners_count: parsed.value.winnersCount,
    });
    if (error) throw new Error(error.message);
    if (current.prize_image_url && current.prize_image_url !== image.url) await removeShopImage(admin, current.prize_image_url, FOLDER);
  } catch (e) {
    if (uploaded) await removeShopImage(admin, uploaded, FOLDER);
    return { ok: false, error: adminSeasonError(e instanceof Error ? e.message : null) };
  }
  refresh();
  return { ok: true, message: "Premio guardado." };
}

// Quita un premio que todavía está oculto (un borrador). Si ya es visible, la base lo rechaza.
export async function removePrize(seasonIdValue: string): Promise<SeasonActionResult> {
  await requireAdmin();
  if (!UUID.test(seasonIdValue)) return { ok: false, error: "Esa temporada no existe." };
  const admin = createAdminClient();
  const current = await loadSeason(admin, seasonIdValue);
  if (!current) return { ok: false, error: "Esa temporada no existe." };
  const { error } = await admin.rpc("admin_update_season", {
    p_season_id: seasonIdValue,
    p_name: null,
    p_cover_url: current.cover_url,
    p_prize_text: null,
    p_prize_image_url: null,
    p_winners_count: null,
  });
  if (error) return { ok: false, error: adminSeasonError(error.message) };
  if (current.prize_image_url) await removeShopImage(admin, current.prize_image_url, FOLDER);
  refresh();
  return { ok: true, message: "Premio quitado." };
}

// Los dos interruptores: entregar cartas al top 10 y mostrar el premio a los jugadores. La base cuida que las cartas no
// cambien después del anuncio y que un premio visible no se vuelva a ocultar.
export async function setSeasonOptions(seasonIdValue: string, grantCards: boolean, showPrize: boolean): Promise<SeasonActionResult> {
  await requireAdmin();
  if (!UUID.test(seasonIdValue)) return { ok: false, error: "Esa temporada no existe." };
  const admin = createAdminClient();
  const { error } = await admin.rpc("admin_set_season_options", {
    p_season_id: seasonIdValue,
    p_grant_cards: grantCards === true,
    p_show_prize: showPrize === true,
  });
  if (error) return { ok: false, error: adminSeasonError(error.message) };
  refresh();
  return { ok: true, message: "Guardado." };
}

// Pone o mueve la fecha de fin. Si la temporada todavía no tiene siguiente, el nombre de la siguiente es obligatorio
// y se crea en la misma transacción; si ya la tiene, solo se mueve su inicio.
export async function setSeasonEnd(formData: FormData): Promise<SeasonActionResult> {
  await requireAdmin();
  const id = seasonId(formData);
  if (!id) return { ok: false, error: "Esa temporada no existe." };
  const admin = createAdminClient();
  const current = await loadSeason(admin, id);
  if (!current) return { ok: false, error: "Esa temporada no existe." };
  const { data: later } = await admin
    .from("seasons")
    .select("id")
    .neq("id", id)
    .gte("starts_at", current.starts_at)
    .order("starts_at")
    .limit(1);
  const parsed = parseSetEnd(formData, (later ?? []).length > 0);
  if (!parsed.ok) return { ok: false, error: parsed.error };
  let uploaded: string | null = null;
  try {
    const nextCover = await readImage(admin, formData, "next_cover", null);
    uploaded = nextCover.uploaded;
    const { error } = await admin.rpc("admin_set_season_end", {
      p_season_id: id,
      p_ends_at: parsed.value.endsAt,
      p_next_name: parsed.value.nextName,
      p_next_cover_url: nextCover.url,
    });
    if (error) throw new Error(error.message);
  } catch (e) {
    if (uploaded) await removeShopImage(admin, uploaded, FOLDER);
    return { ok: false, error: adminSeasonError(e instanceof Error ? e.message : null) };
  }
  refresh();
  return { ok: true, message: "Fecha de fin guardada." };
}

// El cofre genérico (la imagen del ajuste season_chest_image_url).
export async function saveChestImage(formData: FormData): Promise<SeasonActionResult> {
  await requireAdmin();
  const admin = createAdminClient();
  const { data } = await admin.from("game_settings").select("season_chest_image_url").eq("id", true).single();
  const current = (data as { season_chest_image_url: string | null } | null)?.season_chest_image_url ?? null;
  let uploaded: string | null = null;
  try {
    const image = await readImage(admin, formData, "chest", current);
    uploaded = image.uploaded;
    const { error } = await admin.from("game_settings").update({ season_chest_image_url: image.url }).eq("id", true);
    if (error) throw new Error(error.message);
    if (current && current !== image.url) await removeShopImage(admin, current, FOLDER);
  } catch (e) {
    if (uploaded) await removeShopImage(admin, uploaded, FOLDER);
    return { ok: false, error: e instanceof Error && !e.message.includes("violates") ? e.message : "No se pudo guardar. Intenta de nuevo." };
  }
  refresh();
  return { ok: true, message: "Cofre guardado." };
}

// Excluye o vuelve a incluir a un jugador del ranking de una temporada (con motivo).
export async function setExclusion(seasonIdValue: string, userId: string, excluded: boolean, reason: string): Promise<SeasonActionResult> {
  await requireAdmin();
  if (!UUID.test(seasonIdValue) || !UUID.test(userId)) return { ok: false, error: "No se pudo completar. Intenta de nuevo." };
  const motivo = String(reason ?? "").trim().slice(0, 300);
  if (excluded && motivo === "") return { ok: false, error: "Escribe el motivo de la exclusión." };
  const admin = createAdminClient();
  const { error } = await admin.rpc("admin_set_season_exclusion", {
    p_season_id: seasonIdValue,
    p_user_id: userId,
    p_excluded: excluded,
    p_reason: excluded ? motivo : null,
  });
  if (error) return { ok: false, error: adminSeasonError(error.message) };
  refresh();
  return { ok: true, message: excluded ? "Jugador excluido." : "Jugador incluido de nuevo." };
}

// Cierra la temporada (solo después de su fecha de fin): guarda el puesto y la franja finales.
export async function closeSeason(seasonIdValue: string): Promise<SeasonActionResult> {
  await requireAdmin();
  if (!UUID.test(seasonIdValue)) return { ok: false, error: "Esa temporada no existe." };
  const admin = createAdminClient();
  const { error } = await admin.rpc("admin_close_season", { p_season_id: seasonIdValue });
  if (error) return { ok: false, error: adminSeasonError(error.message) };
  refresh();
  return { ok: true, message: "Temporada cerrada. Revisa los ganadores y publica el anuncio." };
}

// Publica el anuncio: guarda los ganadores y, con el interruptor encendido, entrega las cartas al top 10. La base lo hace en
// una sola transacción y rechaza un segundo anuncio (nada se entrega dos veces).
export async function announceSeason(formData: FormData): Promise<SeasonActionResult> {
  await requireAdmin();
  const id = seasonId(formData);
  if (!id) return { ok: false, error: "Esa temporada no existe." };
  const text = parseAnnouncement(formData);
  if (!text.ok) return { ok: false, error: text.error };
  const admin = createAdminClient();
  const { error } = await admin.rpc("admin_announce_season", {
    p_season_id: id,
    p_announcement_text: text.value,
    p_show_prize_banner: formData.get("show_banner") === "on",
  });
  if (error) return { ok: false, error: adminSeasonError(error.message) };
  revalidatePath("/arcade", "layout");
  refresh();
  return { ok: true, message: "Anuncio publicado." };
}
