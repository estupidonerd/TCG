"use server";

import { revalidatePath } from "next/cache";
import { arcadePath } from "@/lib/challenges/routes";
import { requireAdmin } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { adminLegendaryError } from "@/lib/shop/legendary";
import { removeShopImage, uploadShopImage } from "@/lib/shop/image-storage";
import type { LegendaryCycleRow } from "@/lib/shop/types";

export type SaveCycleResult = { ok: true; row: LegendaryCycleRow } | { ok: false; error: string };
export type CardOption = { card_id: string; name: string; rarity: string; image_front_url: string | null };

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function refresh() {
  revalidatePath("/admin/retos/legendaria");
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
