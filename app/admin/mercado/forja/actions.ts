"use server";

import { ADMIN } from "@/lib/admin/routes";
import { revalidatePath } from "next/cache";
import { arcadePath } from "@/lib/challenges/routes";
import { requireAdmin } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { adminForgeError, adminForgeItemError, parseForgeItemForm, parseForgeSettings, parseSimulation } from "@/lib/forge/admin";
import { removeShopImage, uploadShopImage } from "@/lib/shop/image-storage";
import type { ForgeSimulation } from "@/lib/forge/types";

export type ForgeActionResult = { ok: true } | { ok: false; error: string };
export type SimulationResult = { ok: true; data: ForgeSimulation } | { ok: false; error: string };

// Guarda los ajustes de la forja (cartas, copias que se conservan, pesos, bonos, topes, umbrales
// de los medidores) y las monedas de consuelo por rareza. La base vuelve a revisar todo.
export async function saveForgeSettings(values: unknown): Promise<ForgeActionResult> {
  await requireAdmin();
  const parsed = parseForgeSettings(values);
  if (!parsed.ok) return { ok: false, error: parsed.error };
  const s = parsed.value;

  const admin = createAdminClient();
  const { error } = await admin
    .from("game_settings")
    .update({
      forge_min_cards: s.minCards,
      forge_max_cards: s.maxCards,
      forge_keep_copies: s.keepCopies,
      forge_fail_floor: s.failFloor,
      forge_odds: s.odds,
    })
    .eq("id", true);
  if (error) return { ok: false, error: "No se pudo guardar. Intenta de nuevo." };

  for (const [rarity, coins] of Object.entries(s.consolation)) {
    const { error: consolationError } = await admin
      .from("forge_consolation_values")
      .update({ coins })
      .eq("rarity", rarity);
    if (consolationError) return { ok: false, error: "No se pudieron guardar las monedas de consuelo." };
  }

  revalidatePath(ADMIN.forja);
  revalidatePath(arcadePath("forja"));
  return { ok: true };
}

// Simula forjas con esas cartas SIN tocar ningún dato (sirve para calibrar los pesos).
export async function runForgeSimulation(cards: unknown, runs: unknown, itemId: unknown): Promise<SimulationResult> {
  await requireAdmin();
  const parsed = parseSimulation(cards, runs);
  if (!parsed.ok) return { ok: false, error: parsed.error };

  const admin = createAdminClient();
  const { data, error } = await admin.rpc("admin_forge_simulate", {
    p_inputs: parsed.value.inputs,
    p_runs: parsed.value.runs,
    p_item_id: typeof itemId === "string" && itemId !== "" ? itemId : null,
  });
  if (error || !data) return { ok: false, error: adminForgeError(error?.message) };
  return { ok: true, data: data as ForgeSimulation };
}

// Crea o edita un objeto de forja (con su imagen, si se eligió una). La base vuelve a revisar todo.
export async function saveForgeItem(formData: FormData): Promise<ForgeActionResult> {
  await requireAdmin();
  const parsed = parseForgeItemForm(formData);
  if (!parsed.ok) return { ok: false, error: parsed.error };
  const v = parsed.value;

  const admin = createAdminClient();
  let oldUrl: string | null = null;
  if (v.id) {
    const { data } = await admin.from("forge_items").select("image_url").eq("id", v.id).maybeSingle();
    oldUrl = (data as { image_url: string | null } | null)?.image_url ?? null;
  }

  const file = formData.get("image");
  let newUrl: string | null = null;
  try {
    if (file instanceof File && file.size > 0) newUrl = await uploadShopImage(admin, file, "forge-items");
  } catch (e) {
    return { ok: false, error: e instanceof Error ? e.message : "No se pudo subir la imagen." };
  }
  const imageUrl = newUrl ?? (formData.get("remove_image") === "on" ? null : oldUrl);

  const { error } = await admin.rpc("admin_save_forge_item", {
    p_id: v.id,
    p_name: v.name,
    p_image_url: imageUrl,
    p_mode: v.mode,
    p_target: v.target,
    p_multiplier: v.multiplier,
    p_points: v.points,
    p_max_quantity: v.maxQuantity,
    p_active: v.active,
  });
  if (error) {
    if (newUrl) await removeShopImage(admin, newUrl, "forge-items");
    return { ok: false, error: adminForgeItemError(error.message) };
  }
  if (oldUrl && imageUrl !== oldUrl) await removeShopImage(admin, oldUrl, "forge-items");

  revalidatePath(ADMIN.forja);
  revalidatePath(ADMIN.tienda);
  revalidatePath(arcadePath("forja"));
  revalidatePath(arcadePath("tienda"));
  return { ok: true };
}
