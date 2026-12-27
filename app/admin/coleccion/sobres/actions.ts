"use server";

import { ADMIN } from "@/lib/admin/routes";
import { randomUUID } from "node:crypto";
import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { requireAdmin } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { packImageExt, packImageFileError } from "@/lib/packs/image-rules";
import { PACK_SKINS, RARITIES, type PackSkin, type Rarity } from "@/lib/supabase/types";

// Devuelve undefined si no vino archivo nuevo (no tocar la columna), o la
// URL pública si se subió uno.
async function uploadPackImageIfPresent(
  admin: ReturnType<typeof createAdminClient>,
  packId: string,
  file: FormDataEntryValue | null,
): Promise<string | null | undefined> {
  if (!(file instanceof File) || file.size === 0) return undefined;

  const problem = packImageFileError(file);
  if (problem) throw new Error(problem);

  const fullPath = `pack-types/${packId}/image.${packImageExt(file.type)}`;
  const { error } = await admin.storage.from("card-images").upload(fullPath, file, {
    upsert: true,
    contentType: file.type,
  });
  if (error) throw new Error(`Error subiendo imagen: ${error.message}`);

  return admin.storage.from("card-images").getPublicUrl(fullPath).data.publicUrl;
}

function parsePackInput(formData: FormData) {
  const name = String(formData.get("name") ?? "").trim();
  const cardsCount = Number(formData.get("cards_count") ?? 0);
  const guaranteedRarity = String(formData.get("guaranteed_rarity") ?? "");
  const allowedSetIds = formData.getAll("allowed_set_ids").map(String);
  const skinRaw = String(formData.get("skin") ?? "normal");
  const skin: PackSkin = (PACK_SKINS as readonly string[]).includes(skinRaw)
    ? (skinRaw as PackSkin)
    : "normal";

  if (!name) throw new Error("El nombre es obligatorio.");
  if (!Number.isInteger(cardsCount) || cardsCount <= 0) {
    throw new Error("La cantidad de cartas tiene que ser un entero positivo.");
  }
  if (allowedSetIds.length === 0) {
    throw new Error("Elige al menos una expansión permitida.");
  }

  const rarityWeights: Record<string, number> = {};
  for (const rarity of RARITIES) {
    const weight = Number(formData.get(`weight_${rarity}`) ?? 0);
    if (!Number.isFinite(weight) || weight < 0) {
      throw new Error(`El peso de "${rarity}" tiene que ser un número mayor o igual a 0.`);
    }
    rarityWeights[rarity] = weight;
  }
  if (Object.values(rarityWeights).every((weight) => weight === 0)) {
    throw new Error("Al menos una rareza tiene que tener peso mayor a 0.");
  }

  return {
    name,
    cards_count: cardsCount,
    rarity_weights: rarityWeights,
    allowed_set_ids: allowedSetIds,
    guaranteed_rarity: (RARITIES as string[]).includes(guaranteedRarity)
      ? (guaranteedRarity as Rarity)
      : null,
    skin,
  };
}

export async function createPackType(formData: FormData) {
  await requireAdmin();
  const input = parsePackInput(formData);
  const admin = createAdminClient();
  const packId = randomUUID();

  const imageUrl = await uploadPackImageIfPresent(admin, packId, formData.get("image"));

  const { error } = await admin.from("pack_types").insert({
    id: packId,
    ...input,
    image_url: imageUrl ?? null,
  });
  if (error) throw new Error(error.message);

  revalidatePath(ADMIN.sobres);
  redirect(ADMIN.sobres);
}

export async function updatePackType(id: string, formData: FormData) {
  await requireAdmin();
  const input = parsePackInput(formData);
  const admin = createAdminClient();

  const imageUrl = await uploadPackImageIfPresent(admin, id, formData.get("image"));

  const update: Record<string, unknown> = { ...input };
  if (imageUrl !== undefined) update.image_url = imageUrl;

  const { error } = await admin.from("pack_types").update(update).eq("id", id);
  if (error) throw new Error(error.message);

  revalidatePath(ADMIN.sobres);
  redirect(ADMIN.sobres);
}

// ---------------------------------------------------------------------------
// Eliminar o archivar un tipo de sobre sin perder historial.
// ---------------------------------------------------------------------------
export type PackUsage = {
  codes: number;
  redemptions: number;
  giftBatches: number;
  activeUnusedCodes: number;
  // Sobres automáticos: reglas y programaciones de jugadores que usan el tipo.
  rules: number;
  schedules: number;
  archivedAt: string | null;
};

// Cuántos códigos, canjes, regalos, reglas y programaciones tiene, y cuántos códigos activos sin
// canjear (para avisar antes de archivar). Lo calcula la base.
export async function getPackUsage(id: string): Promise<PackUsage> {
  await requireAdmin();
  const admin = createAdminClient();
  const { data, error } = await admin.rpc("admin_pack_type_usage", { p_pack_type_id: id });
  if (error) throw new Error(error.message);
  const u = data as {
    codes: number;
    redemptions: number;
    gift_batches: number;
    active_unused_codes: number;
    rules?: number;
    schedules?: number;
    archived_at: string | null;
  };
  return {
    codes: Number(u.codes),
    redemptions: Number(u.redemptions),
    giftBatches: Number(u.gift_batches),
    activeUnusedCodes: Number(u.active_unused_codes),
    rules: Number(u.rules ?? 0),
    schedules: Number(u.schedules ?? 0),
    archivedAt: u.archived_at,
  };
}

export type DeletePackResult =
  | { deleted: true }
  | { deleted: false; usage: PackUsage }
  | { error: string };

// Se elimina de verdad SOLO si no tiene ningún código, canje, regalo, regla ni programación (lo
// decide la base con la fila bloqueada). Si se eliminó, borra su carpeta de
// imágenes en Storage (pack-types/<id>/), salvo que otro tipo de sobre o los
// ajustes usen esa misma imagen. Si está usado, no borra nada y devuelve los
// números para ofrecer archivarlo.
export async function deletePackType(id: string): Promise<DeletePackResult> {
  await requireAdmin();
  const admin = createAdminClient();
  const { data, error } = await admin.rpc("admin_delete_pack_type", { p_pack_type_id: id });
  if (error) return { error: error.message };

  const r = data as {
    deleted: boolean;
    image_url?: string | null;
    codes?: number;
    redemptions?: number;
    gift_batches?: number;
    active_unused_codes?: number;
    rules?: number;
    schedules?: number;
  };
  if (!r.deleted) {
    return {
      deleted: false,
      usage: {
        codes: Number(r.codes ?? 0),
        redemptions: Number(r.redemptions ?? 0),
        giftBatches: Number(r.gift_batches ?? 0),
        activeUnusedCodes: Number(r.active_unused_codes ?? 0),
        rules: Number(r.rules ?? 0),
        schedules: Number(r.schedules ?? 0),
        archivedAt: null,
      },
    };
  }

  await removePackImages(admin, id, r.image_url ?? null);
  revalidatePath(ADMIN.sobres);
  return { deleted: true };
}

async function removePackImages(
  admin: ReturnType<typeof createAdminClient>,
  packId: string,
  imageUrl: string | null,
) {
  // Si otro tipo de sobre o los ajustes apuntan a la misma imagen, no se toca.
  if (imageUrl) {
    const [{ count: otherPacks }, { data: settings }] = await Promise.all([
      admin.from("pack_types").select("id", { count: "exact", head: true }).eq("image_url", imageUrl),
      admin.from("game_settings").select("pack_image_url").eq("id", true).maybeSingle(),
    ]);
    if ((otherPacks ?? 0) > 0 || settings?.pack_image_url === imageUrl) return;
  }
  // Toda la carpeta del sobre: al reemplazar la imagen por otro formato, la
  // vieja quedaba suelta ahí.
  const folder = `pack-types/${packId}`;
  const { data: files, error } = await admin.storage.from("card-images").list(folder, { limit: 100 });
  if (error || !files || files.length === 0) return;
  const { error: removeError } = await admin.storage
    .from("card-images")
    .remove(files.map((f) => `${folder}/${f.name}`));
  if (removeError) console.error("[sobres] No se pudo borrar la imagen:", removeError.message);
}

// Archivar: lo oculta de la lista y de los selectores, pero conserva todo (sus
// códigos se siguen canjeando y sus regalos pendientes se siguen abriendo).
export async function setPackArchived(id: string, archived: boolean): Promise<{ error?: string }> {
  await requireAdmin();
  const admin = createAdminClient();
  const { error } = await admin
    .from("pack_types")
    .update({ archived_at: archived ? new Date().toISOString() : null })
    .eq("id", id);
  if (error) return { error: error.message };
  revalidatePath(ADMIN.sobres);
  revalidatePath(ADMIN.codigos);
  revalidatePath(ADMIN.regalos);
  return {};
}
