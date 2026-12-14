"use server";

import { randomUUID } from "node:crypto";
import { revalidatePath } from "next/cache";
import { requireAdmin } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { adminShopError, parseShopItemForm } from "@/lib/shop/admin";
import { BANNER_ALLOWED_MIME, BANNER_BUCKET, BANNER_CACHE_CONTROL, BANNER_MAX_BYTES } from "@/lib/challenges/types";
import { formatKb } from "@/lib/splash/types";

export type ShopActionResult = { ok: true } | { ok: false; error: string };

type AdminClient = ReturnType<typeof createAdminClient>;

const FOLDER = "shop-items";
const EXTENSIONS: Record<string, string> = { "image/webp": "webp", "image/jpeg": "jpg", "image/png": "png" };

// Mismas reglas que los banners: WebP, JPG o PNG tal cual, hasta 1 MB, nombre único por archivo.
async function uploadImage(admin: AdminClient, file: File): Promise<string> {
  if (!(BANNER_ALLOWED_MIME as readonly string[]).includes(file.type)) {
    throw new Error("La imagen tiene que ser WebP, JPG o PNG.");
  }
  if (file.size > BANNER_MAX_BYTES) {
    throw new Error(`La imagen pesa ${formatKb(file.size)} y el máximo es 1 MB. Comprímela o conviértela a WebP.`);
  }
  const path = `${FOLDER}/${randomUUID()}.${EXTENSIONS[file.type]}`;
  const { error } = await admin.storage.from(BANNER_BUCKET).upload(path, file, {
    contentType: file.type,
    cacheControl: BANNER_CACHE_CONTROL,
    upsert: false,
  });
  if (error) throw new Error(`Error subiendo la imagen: ${error.message}`);
  return admin.storage.from(BANNER_BUCKET).getPublicUrl(path).data.publicUrl;
}

// Solo toca shop-items/ (nunca otra carpeta). Un fallo al borrar deja un archivo huérfano, nada más.
async function removeImage(admin: AdminClient, url: string | null) {
  if (!url) return;
  const marker = `/storage/v1/object/public/${BANNER_BUCKET}/${FOLDER}/`;
  const index = url.indexOf(marker);
  if (index === -1) return;
  const path = `${FOLDER}/${url.slice(index + marker.length)}`;
  if (path.includes("..")) return;
  const { error } = await admin.storage.from(BANNER_BUCKET).remove([path]);
  if (error) console.error("[tienda] No se pudo borrar la imagen:", error.message);
}

function refresh() {
  revalidatePath("/admin/retos/tienda");
  revalidatePath("/retos/tienda");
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
    if (file instanceof File && file.size > 0) newUrl = await uploadImage(admin, file);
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
    if (newUrl) await removeImage(admin, newUrl);
    return { ok: false, error: adminShopError(error.message) };
  }
  if (oldUrl && imageUrl !== oldUrl) await removeImage(admin, oldUrl);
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
  if (action === "deleted") await removeImage(admin, (before as { image_url: string | null } | null)?.image_url ?? null);
  refresh();
  return { ok: true, action };
}
