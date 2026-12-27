"use server";

import { ADMIN } from "@/lib/admin/routes";
import { revalidatePath } from "next/cache";
import { arcadePath } from "@/lib/challenges/routes";
import { requireAdmin } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { adminLegendaryError } from "@/lib/shop/legendary";
import { removeShopImage, uploadShopImage } from "@/lib/shop/image-storage";
import type { LegendaryCycleRow } from "@/lib/shop/types";
import { adminCosmeticError, isUuid } from "@/lib/cosmetics/admin";
import type { LegendaryExtra } from "@/lib/cosmetics/types";
import { removeLegendaryPackImage, uploadLegendaryPackImage } from "@/lib/shop/legendary-pack-storage";
import { PACK_SKINS, type PackSkin } from "@/lib/supabase/types";

export type SaveCycleResult = { ok: true; row: LegendaryCycleRow } | { ok: false; error: string };
export type CardOption = { card_id: string; name: string; rarity: string; image_front_url: string | null };

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function refresh() {
  revalidatePath(ADMIN.ciclo);
  revalidatePath(arcadePath("ciclo"));
  revalidatePath(arcadePath("tienda"));
}

// Busca cartas por nombre para ponerlas de legendaria de un ciclo: activas y que no sean variantes
// (las legendarias salen primero). La base vuelve a revisar al guardar.
export async function searchCards(query: string): Promise<CardOption[]> {
  await requireAdmin();
  const q = String(query ?? "").trim().slice(0, 60).replace(/[%_\\,()]/g, " ").trim();
  const admin = createAdminClient();
  let request = admin
    .from("cards")
    .select("id, name, rarity, image_front_url")
    .eq("is_active", true)
    .is("variant_of", null)
    .order("name")
    .limit(60);
  if (q !== "") request = request.ilike("name", `%${q}%`);
  else request = request.eq("rarity", "legendaria");
  const { data } = await request;
  const rows = ((data ?? []) as { id: string; name: string; rarity: string; image_front_url: string | null }[]).map((c) => ({
    card_id: c.id,
    name: c.name,
    rarity: c.rarity,
    image_front_url: c.image_front_url,
  }));
  rows.sort((a, b) => Number(b.rarity === "legendaria") - Number(a.rarity === "legendaria") || a.name.localeCompare(b.name, "es"));
  return rows.slice(0, 20);
}

// Guarda un ciclo: la carta (o ninguna), el precio y la imagen especial. Las fechas salen solas de la
// base según el número de ciclo.
export async function saveCycle(formData: FormData): Promise<SaveCycleResult> {
  await requireAdmin();
  const cycle = Number(String(formData.get("cycle_number") ?? ""));
  if (!Number.isInteger(cycle)) return { ok: false, error: "El número de ciclo no es válido." };
  const cardRaw = String(formData.get("card_id") ?? "").trim();
  if (cardRaw !== "" && !UUID.test(cardRaw)) return { ok: false, error: "La carta no es válida." };
  const priceRaw = String(formData.get("price") ?? "").trim().replace(",", ".");
  const price = priceRaw === "" ? null : Number(priceRaw);
  if (price !== null && (!Number.isInteger(price) || price < 1 || price > 100000000)) {
    return { ok: false, error: "El precio es un número entero de 1 en adelante." };
  }

  const admin = createAdminClient();
  const { data: before } = await admin.rpc("admin_list_legendary_cycles", { p_from: cycle, p_count: 1 });
  const oldUrl = (before as { cycles?: { banner_url: string | null }[] } | null)?.cycles?.[0]?.banner_url ?? null;

  const file = formData.get("image");
  const removeRequested = formData.get("remove_image") === "on";
  let newUrl: string | null = null;
  try {
    if (file instanceof File && file.size > 0) newUrl = await uploadShopImage(admin, file);
  } catch (e) {
    return { ok: false, error: e instanceof Error ? e.message : "No se pudo subir la imagen." };
  }
  const bannerUrl = newUrl ?? (removeRequested ? null : oldUrl);

  const { data, error } = await admin.rpc("admin_set_legendary_cycle", {
    p_cycle_number: cycle,
    p_card_id: cardRaw === "" ? null : cardRaw,
    p_price: price,
    p_banner_url: bannerUrl,
  });
  if (error || !data) {
    if (newUrl) await removeShopImage(admin, newUrl);
    return { ok: false, error: adminLegendaryError(error?.message) };
  }
  if (oldUrl && bannerUrl !== oldUrl) await removeShopImage(admin, oldUrl);
  refresh();
  return { ok: true, row: data as LegendaryCycleRow };
}

// ---------------------------------------------------------------------------------------------
// El extra opcional de un ciclo (2.10): una skin y un dorso sorpresa que el jugador recibe al comprar la legendaria. Se
// ELIGEN entre los cosméticos ya creados (sin subir archivos). Los jugadores no ven nada del extra antes de comprar. Con
// compras, ya no se puede cambiar.
// ---------------------------------------------------------------------------------------------

export type ExtraResult = { ok: true; extra: LegendaryExtra | null } | { ok: false; error: string };

function refreshExtra() {
  revalidatePath(ADMIN.ciclo);
  revalidatePath(arcadePath("ciclo"));
  revalidatePath("/", "layout");
}

// Fija el extra del ciclo: los dos ids (o null = «Ninguno») son el estado final que se quiere.
export async function saveLegendaryExtra(itemId: string, skinId: string | null, backId: string | null): Promise<ExtraResult> {
  await requireAdmin();
  if (!isUuid(itemId)) return { ok: false, error: "El ciclo no es válido." };
  if ((skinId !== null && !isUuid(skinId)) || (backId !== null && !isUuid(backId))) {
    return { ok: false, error: "El cosmético elegido no es válido." };
  }
  const admin = createAdminClient();
  const { data, error } = await admin.rpc("admin_set_legendary_extra", {
    p_item_id: itemId,
    p_skin_id: skinId,
    p_back_id: backId,
  });
  if (error) return { ok: false, error: adminCosmeticError(error.message) };
  refreshExtra();
  return { ok: true, extra: (data as LegendaryExtra | null) ?? null };
}

// Quita el extra del ciclo (los cosméticos no se borran: siguen en «Skins y dorsos»).
export async function clearLegendaryExtra(itemId: string): Promise<ExtraResult> {
  await requireAdmin();
  if (!isUuid(itemId)) return { ok: false, error: "El ciclo no es válido." };
  const admin = createAdminClient();
  const { error } = await admin.rpc("admin_clear_legendary_extra", { p_item_id: itemId });
  if (error) return { ok: false, error: adminCosmeticError(error.message) };
  refreshExtra();
  return { ok: true, extra: null };
}

// ---------------------------------------------------------------------------------------------
// El sobre de la compra (2.26): la imagen y la piel con que se abre la legendaria al comprarla. Es solo estético: se puede
// cambiar SIEMPRE (también con el ciclo en curso y con compras). Sin imagen propia se usa la base de /admin/sitio/ajustes y, si
// tampoco hay, el degradado de siempre. Los jugadores no ven nada del sobre antes de comprar.
// ---------------------------------------------------------------------------------------------

export type PackResult = { ok: true; pack_image_url: string | null; pack_skin: PackSkin } | { ok: false; error: string };

type PackRpc = { pack_image_url: string | null; pack_skin: PackSkin; previous_pack_image_url: string | null };

function refreshPack() {
  revalidatePath(ADMIN.ciclo);
  revalidatePath(arcadePath("ciclo"));
}

// Guarda el sobre del ciclo: la piel elegida y la imagen (la nueva si se sube una; la actual si no; ninguna si se pide
// quitarla). El archivo anterior se borra del bucket solo cuando la base ya guardó el cambio.
export async function saveLegendaryPack(itemId: string, formData: FormData): Promise<PackResult> {
  await requireAdmin();
  if (!isUuid(itemId)) return { ok: false, error: "El ciclo no es válido." };
  const skinRaw = String(formData.get("skin") ?? "normal");
  if (!(PACK_SKINS as readonly string[]).includes(skinRaw)) return { ok: false, error: "La piel del sobre no es válida." };

  const admin = createAdminClient();
  const { data: current } = await admin.from("shop_items").select("pack_image_url").eq("id", itemId).maybeSingle();
  const oldUrl = (current as { pack_image_url: string | null } | null)?.pack_image_url ?? null;

  const file = formData.get("image");
  const removeRequested = formData.get("remove_image") === "on";
  let newUrl: string | null = null;
  try {
    if (file instanceof File && file.size > 0) newUrl = await uploadLegendaryPackImage(admin, file);
  } catch (e) {
    return { ok: false, error: e instanceof Error ? e.message : "No se pudo subir la imagen." };
  }
  const imageUrl = newUrl ?? (removeRequested ? null : oldUrl);

  const { data, error } = await admin.rpc("admin_set_legendary_pack", {
    p_item_id: itemId,
    p_pack_image_url: imageUrl,
    p_pack_skin: skinRaw,
  });
  if (error || !data) {
    if (newUrl) await removeLegendaryPackImage(admin, newUrl);
    return { ok: false, error: adminLegendaryError(error?.message) };
  }
  const saved = data as PackRpc;
  if (saved.previous_pack_image_url && saved.previous_pack_image_url !== saved.pack_image_url) {
    await removeLegendaryPackImage(admin, saved.previous_pack_image_url);
  }
  refreshPack();
  return { ok: true, pack_image_url: saved.pack_image_url, pack_skin: saved.pack_skin };
}

// «Volver al sobre base»: sin imagen propia y con la piel normal.
export async function resetLegendaryPack(itemId: string): Promise<PackResult> {
  await requireAdmin();
  if (!isUuid(itemId)) return { ok: false, error: "El ciclo no es válido." };
  const admin = createAdminClient();
  const { data, error } = await admin.rpc("admin_set_legendary_pack", {
    p_item_id: itemId,
    p_pack_image_url: null,
    p_pack_skin: "normal",
  });
  if (error || !data) return { ok: false, error: adminLegendaryError(error?.message) };
  const saved = data as PackRpc;
  if (saved.previous_pack_image_url) await removeLegendaryPackImage(admin, saved.previous_pack_image_url);
  refreshPack();
  return { ok: true, pack_image_url: null, pack_skin: "normal" };
}
