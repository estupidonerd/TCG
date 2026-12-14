"use server";

import { revalidatePath } from "next/cache";
import { arcadePath } from "@/lib/challenges/routes";
import { requireAdmin } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { adminShopError, parseShopItemForm } from "@/lib/shop/admin";
import { removeShopImage, uploadShopImage } from "@/lib/shop/image-storage";

export type ShopActionResult = { ok: true } | { ok: false; error: string };

function refresh() {
  revalidatePath("/admin/retos/tienda");
  revalidatePath(arcadePath("tienda"));
}

// Crea o edita un artículo (con su imagen, si se eligió una). La base vuelve a revisar todo: sobres
// pesos, cantidades, temporadas…
export async function saveShopItem(formData: FormData): Promise<ShopActionResult> {
  await requireAdmin();
  const parsed = parseShopItemForm(formData);
  if (!parsed.ok) return { ok: false, error: parsed.error };
  const v = parsed.value;

  const admin = createAdminClient();
  let oldUrl: string | null = null;
  if (v.id) {
    const { data } = await admin.from("shop_items").select("image_url").eq("id", v.id).maybeSingle();
    oldUrl = (data as { image_url: string | null } | null)?.image_url ?? null;
  }

  const file = formData.get("image");
  const removeRequested = formData.get("remove_image") === "on";
  let newUrl: string | null = null;
  try {
    if (file instanceof File && file.size > 0) newUrl = await uploadShopImage(admin, file);
  } catch (e) {
    return { ok: false, error: e instanceof Error ? e.message : "No se pudo subir la imagen." };
  }
  const imageUrl = newUrl ?? (removeRequested ? null : oldUrl);

  const { error } = await admin.rpc("admin_upsert_shop_item", {
    p_id: v.id,
    p_kind: v.kind,
    p_title: v.title,
    p_description: v.description,
    p_image_url: imageUrl,
    p_ref_id: v.refId,
    p_quantity: v.quantity,
    p_config: v.config,
    p_price: v.price,
    p_active: v.active,
    p_starts_at: v.startsAt,
    p_ends_at: v.endsAt,
    p_global_stock: v.globalStock,
    p_per_user_limit: v.perUserLimit,
    p_per_user_period: v.perUserPeriod,
    p_sort_order: v.sortOrder,
  });
  if (error) {
    if (newUrl) await removeShopImage(admin, newUrl);
    return { ok: false, error: adminShopError(error.message) };
  }
  if (oldUrl && imageUrl !== oldUrl) await removeShopImage(admin, oldUrl);
  refresh();
  return { ok: true };
}

// Borra un artículo; si ya tiene compras, lo desactiva (el historial no se pierde).
export async function deleteShopItem(id: string): Promise<ShopActionResult & { action?: "deleted" | "deactivated" }> {
  await requireAdmin();
  if (typeof id !== "string" || id === "") return { ok: false, error: "El artículo no es válido." };
  const admin = createAdminClient();
  const { data: before } = await admin.from("shop_items").select("image_url").eq("id", id).maybeSingle();
  const { data, error } = await admin.rpc("admin_delete_shop_item", { p_id: id });
  if (error) return { ok: false, error: adminShopError(error.message) };
  const action = (data as { action?: "deleted" | "deactivated" } | null)?.action;
  if (action === "deleted") await removeShopImage(admin, (before as { image_url: string | null } | null)?.image_url ?? null);
  refresh();
  return { ok: true, action };
}
