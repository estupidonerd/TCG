"use server";

import { ADMIN } from "@/lib/admin/routes";
import { revalidatePath } from "next/cache";
import { arcadePath } from "@/lib/challenges/routes";
import { requireAdmin } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { adminCosmeticError, filesLeftError, finalUrl, isUuid, parseCosmeticForm, replacedUrls } from "@/lib/cosmetics/admin";
import { removeNewCosmeticFiles, removeUnusedCosmeticFiles, uploadCosmeticFile } from "@/lib/cosmetics/storage";
import type { CosmeticFileKind } from "@/lib/cosmetics/standards";

export type CosmeticActionResult = { ok: true } | { ok: false; error: string };

function refresh() {
  revalidatePath(ADMIN.estilos);
  // Las skins y los dorsos con precio también salen en la lista de artículos de la Tienda.
  revalidatePath(ADMIN.tienda);
  revalidatePath(arcadePath("tienda"));
  // Lo equipado de los jugadores sale del layout raíz.
  revalidatePath("/", "layout");
}

type FileRow = { cover_url: string | null; mat_url: string | null; back_url: string | null };

// Crea o edita un cosmético. Los archivos nuevos se suben al bucket (con las medidas exactas del estándar), la base
// vuelve a revisar todo (tipos, archivos, precio) y, si el cosmético tiene precio, crea o actualiza su artículo de la
// tienda en la misma operación. Los archivos que se reemplazan o se quitan se borran del bucket si nadie más los usa.
export async function saveCosmetic(formData: FormData): Promise<CosmeticActionResult> {
  await requireAdmin();
  const parsed = parseCosmeticForm(formData);
  if (!parsed.ok) return { ok: false, error: parsed.error };
  const v = parsed.value;
  const admin = createAdminClient();

  let old: FileRow = { cover_url: null, mat_url: null, back_url: null };
  if (v.id) {
    const { data } = await admin.from("cosmetics").select("cover_url, mat_url, back_url").eq("id", v.id).maybeSingle();
    if (!data) return { ok: false, error: "Ese cosmético no existe." };
    old = data as FileRow;
  }

  const kinds: { name: CosmeticFileKind; oldUrl: string | null }[] = [
    { name: "cover", oldUrl: old.cover_url },
    { name: "mat", oldUrl: old.mat_url },
    { name: "back", oldUrl: old.back_url },
  ];
  const uploaded: string[] = [];
  const finals: Record<CosmeticFileKind, string | null> = { cover: null, mat: null, back: null };
  try {
    for (const k of kinds) {
      const file = formData.get(k.name);
      let newUrl: string | null = null;
      if (file instanceof File && file.size > 0) {
        newUrl = await uploadCosmeticFile(admin, file, k.name);
        uploaded.push(newUrl);
      }
      finals[k.name] = finalUrl(k.oldUrl, { newUrl, remove: formData.get(`remove_${k.name}`) === "on" });
    }
  } catch (e) {
    await removeNewCosmeticFiles(admin, uploaded);
    return { ok: false, error: e instanceof Error ? e.message : "No se pudo subir el archivo." };
  }
  // Un tipo solo lleva sus archivos: lo que sobra de otro tipo se descarta.
  if (v.kind === "skin") finals.back = null;
  else {
    finals.cover = null;
    finals.mat = null;
  }
  const left = filesLeftError(v.kind, finals);
  if (left) {
    await removeNewCosmeticFiles(admin, uploaded);
    return { ok: false, error: left };
  }

  const { error } = await admin.rpc("admin_upsert_cosmetic", {
    p_id: v.id,
    p_kind: v.kind,
    p_name: v.name,
    p_description: v.description,
    p_cover_url: finals.cover,
    p_mat_url: finals.mat,
    p_back_url: finals.back,
    p_preview_url: null,
    p_active: v.active,
    p_price: v.price,
    p_global_stock: v.globalStock,
    p_per_user_limit: v.perUserLimit,
    p_per_user_period: v.perUserPeriod,
    p_sort_order: 0,
  });
  if (error) {
    await removeNewCosmeticFiles(admin, uploaded);
    return { ok: false, error: adminCosmeticError(error.message) };
  }
  await removeUnusedCosmeticFiles(admin, replacedUrls([old.cover_url, old.mat_url, old.back_url], [finals.cover, finals.mat, finals.back]));
  refresh();
  return { ok: true };
}

// Enciende o apaga un cosmético (su artículo de la tienda va con él). Apagado no se vende ni se aplica; lo que los
// jugadores ya tenían se conserva.
export async function setCosmeticActive(id: string, active: boolean): Promise<CosmeticActionResult> {
  await requireAdmin();
  if (!isUuid(id)) return { ok: false, error: "El cosmético no es válido." };
  const admin = createAdminClient();
  const { error } = await admin.rpc("admin_set_cosmetic_active", { p_id: id, p_active: active === true });
  if (error) return { ok: false, error: adminCosmeticError(error.message) };
  refresh();
  return { ok: true };
}

// Borra el cosmético SIEMPRE (la pantalla ya pidió confirmación y dijo cuántos jugadores lo tienen): se quita de todos
// los jugadores. Su artículo de la tienda se borra si no tiene compras; si las tiene, queda apagado.
export async function deleteCosmetic(
  id: string,
): Promise<CosmeticActionResult & { players?: number; item?: "deleted" | "deactivated" | "none" }> {
  await requireAdmin();
  if (!isUuid(id)) return { ok: false, error: "El cosmético no es válido." };
  const admin = createAdminClient();
  const { data: before } = await admin.from("cosmetics").select("cover_url, mat_url, back_url, preview_url").eq("id", id).maybeSingle();
  const { data, error } = await admin.rpc("admin_delete_cosmetic", { p_id: id });
  if (error) return { ok: false, error: adminCosmeticError(error.message) };
  const b = before as (FileRow & { preview_url: string | null }) | null;
  if (b) await removeUnusedCosmeticFiles(admin, [b.cover_url, b.mat_url, b.back_url, b.preview_url]);
  refresh();
  const r = data as { players?: number; item?: "deleted" | "deactivated" | "none" } | null;
  return { ok: true, players: r?.players, item: r?.item };
}

// «Dar a un jugador»: un premio. No lo equipa; si ya lo tenía, no cambia nada.
export async function giveCosmetic(userId: string, cosmeticId: string): Promise<CosmeticActionResult & { delivered?: boolean }> {
  await requireAdmin();
  if (!isUuid(userId) || !isUuid(cosmeticId)) return { ok: false, error: "El jugador o el cosmético no son válidos." };
  const admin = createAdminClient();
  const { data, error } = await admin.rpc("admin_give_cosmetic", { p_user_id: userId, p_cosmetic_id: cosmeticId });
  if (error) return { ok: false, error: adminCosmeticError(error.message) };
  refresh();
  return { ok: true, delivered: (data as { delivered?: boolean } | null)?.delivered === true };
}

// El interruptor de emergencia: apaga o enciende todos los cosméticos (no se aplican, no se equipan y la tienda no los
// vende). No borra nada.
export async function setCosmeticsEnabled(enabled: boolean): Promise<CosmeticActionResult> {
  await requireAdmin();
  const admin = createAdminClient();
  const { error } = await admin.from("game_settings").update({ cosmetics_enabled: enabled === true }).eq("id", true);
  if (error) return { ok: false, error: "No se pudo cambiar el interruptor. Intenta de nuevo." };
  refresh();
  return { ok: true };
}
