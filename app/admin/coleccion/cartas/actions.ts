"use server";

import { ADMIN } from "@/lib/admin/routes";
import { randomUUID } from "node:crypto";
import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { requireAdmin } from "@/lib/admin/require-admin";
import { adminMedalError } from "@/lib/medals/admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { PRINT_MAX_BYTES, SCREEN_MAX_BYTES, parseCardFields } from "@/lib/cards/card-fields";
import {
  hasNewFile,
  pathFromPublicUrl,
  removeFromStorage,
  uploadIfPresent,
  type CardAdmin,
} from "@/lib/cards/card-storage";
import { createCardCore, friendlyDbMessage } from "@/lib/cards/create-card";
import { RARITIES } from "@/lib/supabase/types";
import {
  BULK_MAX_CARDS,
  type BulkCardChanges,
  type BulkUpdateResult,
  type CardActionResult,
  type CreateRowResult,
} from "./bulk-types";

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

// El cliente de service_role cumple lo mínimo que usa el código de las cartas (CardAdmin).
function cardAdmin(): CardAdmin {
  return createAdminClient() as unknown as CardAdmin;
}

const messageOf = (err: unknown) => (err instanceof Error ? err.message : "Error inesperado.");

// Los errores se devuelven como dato (no se lanzan) para que el mensaje llegue tal cual a la pantalla también
// en producción: Next oculta el texto de un error lanzado desde una Server Action. En éxito redirige.
export async function createCard(formData: FormData): Promise<CardActionResult> {
  try {
    await requireAdmin();
    const fields = parseCardFields(formData);
    const result = await createCardCore(cardAdmin(), {
      id: randomUUID(),
      fields,
      imageFile: formData.get("image_front"),
      printFile: formData.get("print_front"),
    });
    if (!result.ok) return { error: result.error };
  } catch (err) {
    return { error: messageOf(err) };
  }

  revalidatePath(ADMIN.cartas);
  redirect(ADMIN.cartas);
}

// Una carta de la tabla de subida en masa. Mismo parseo y misma lógica que createCard, pero sin redirigir y sin
// lanzar: devuelve la carta creada o el motivo. La imagen es la web; no hay archivo de impresión.
export async function createCardFromRow(formData: FormData): Promise<CreateRowResult> {
  try {
    await requireAdmin();
    const id = String(formData.get("card_id") ?? "");
    if (!UUID_RE.test(id)) return { ok: false, error: "Falta el identificador de la carta." };
    const fields = parseCardFields(formData);
    return await createCardCore(cardAdmin(), {
      id,
      fields,
      imageFile: formData.get("image_front"),
      printFile: null,
    });
  } catch (err) {
    return { ok: false, error: messageOf(err) };
  }
}

// Al terminar una tanda: se revalida el listado una sola vez (por carta no, cada revalidación vuelve a
// mandar la página).
export async function finishBulkUpload(): Promise<void> {
  await requireAdmin();
  revalidatePath(ADMIN.cartas);
}

export async function updateCard(id: string, formData: FormData): Promise<CardActionResult> {
  try {
    await saveCardChanges(id, formData);
  } catch (err) {
    return { error: messageOf(err) };
  }

  revalidatePath(ADMIN.cartas);
  redirect(ADMIN.cartas);
}

async function saveCardChanges(id: string, formData: FormData): Promise<void> {
  await requireAdmin();
  const fields = parseCardFields(formData);
  const admin = createAdminClient();
  const store = admin as unknown as CardAdmin;

  const { data: current, error: currentError } = await admin
    .from("cards")
    .select("image_front_url, print_front_url")
    .eq("id", id)
    .single();
  if (currentError || !current) throw new Error("La carta no existe.");

  const oldImageUrl = (current.image_front_url as string | null) ?? null;
  const oldPrintPath = (current.print_front_url as string | null) ?? null;

  // La imagen web es obligatoria: o viene una nueva, o la carta ya tiene una.
  if (!hasNewFile(formData.get("image_front")) && !oldImageUrl?.trim()) {
    throw new Error("La imagen web es obligatoria.");
  }

  const removePrint = formData.get("remove_print_front") === "1";

  // Se esperan las dos subidas: si una falla, lo que la otra subió y no existía antes se borra (antes quedaba
  // suelto).
  const [image, print] = await Promise.allSettled([
    uploadIfPresent(store, "card-images", `${id}/image-front`, formData.get("image_front"), SCREEN_MAX_BYTES),
    uploadIfPresent(store, "card-print", `${id}/print-front`, formData.get("print_front"), PRINT_MAX_BYTES),
  ]);
  const imageFront = image.status === "fulfilled" ? image.value : undefined;
  const printFront = print.status === "fulfilled" ? print.value : undefined;
  const uploadFailure = image.status === "rejected" ? image.reason : print.status === "rejected" ? print.reason : null;
  if (uploadFailure) {
    const newImagePath = pathFromPublicUrl(imageFront);
    if (newImagePath && newImagePath !== pathFromPublicUrl(oldImageUrl)) {
      await removeFromStorage(store, "card-images", [newImagePath]);
    }
    if (printFront && printFront !== oldPrintPath) {
      await removeFromStorage(store, "card-print", [printFront]);
    }
    throw uploadFailure instanceof Error ? uploadFailure : new Error(String(uploadFailure));
  }

  const update: Record<string, unknown> = { ...fields };
  if (imageFront !== undefined) update.image_front_url = imageFront;
  // Un archivo nuevo manda sobre "quitar": reemplazar es quitar y poner.
  if (printFront !== undefined) update.print_front_url = printFront;
  else if (removePrint) update.print_front_url = null;

  const { error } = await admin.from("cards").update(update).eq("id", id);
  if (error) {
    // No se guardó: borra solo lo que acabamos de subir y no existía antes.
    const newImagePath = pathFromPublicUrl(imageFront);
    if (newImagePath && newImagePath !== pathFromPublicUrl(oldImageUrl)) {
      await removeFromStorage(store, "card-images", [newImagePath]);
    }
    if (printFront && printFront !== oldPrintPath) {
      await removeFromStorage(store, "card-print", [printFront]);
    }
    throw new Error(friendlyDbMessage(error));
  }

  // Ya guardado: ahora sí, borra los archivos anteriores que quedaron sin
  // uso (la extensión depende del formato, así que reemplazar un .png por
  // un .jpg dejaría el viejo huérfano). Si el path no cambió, el upsert ya
  // lo reemplazó y no hay nada que borrar.
  const newImagePath = pathFromPublicUrl(imageFront);
  const oldImagePath = pathFromPublicUrl(oldImageUrl);
  if (newImagePath && oldImagePath && newImagePath !== oldImagePath) {
    await removeFromStorage(store, "card-images", [oldImagePath]);
  }
  if (oldPrintPath && (removePrint || printFront !== undefined) && printFront !== oldPrintPath) {
    await removeFromStorage(store, "card-print", [oldPrintPath]);
  }

}

// Edición en masa desde el listado: aplica SOLO los campos recibidos (los que el
// admin marcó) a todas las cartas seleccionadas, en un único UPDATE (o se
// cambian todas o ninguna). Cualquier otro campo que llegue se ignora: Poder y
// chapter_info nunca se cambian en masa. Devuelve el error como dato
// para que el mensaje llegue tal cual a la pantalla.
export async function bulkUpdateCards(
  ids: string[],
  changes: BulkCardChanges,
): Promise<BulkUpdateResult> {
  await requireAdmin();

  const cleanIds = Array.from(new Set((ids ?? []).filter((id) => UUID_RE.test(id))));
  if (cleanIds.length === 0) return { error: "Selecciona al menos una carta." };
  if (cleanIds.length > BULK_MAX_CARDS) {
    return { error: `Máximo ${BULK_MAX_CARDS} cartas a la vez.` };
  }

  const admin = createAdminClient();
  const update: Record<string, unknown> = {};

  if (changes.set_id !== undefined) {
    if (!UUID_RE.test(changes.set_id)) return { error: "Elige una expansión." };
    const { data } = await admin.from("card_sets").select("id").eq("id", changes.set_id).maybeSingle();
    if (!data) return { error: "La expansión elegida no existe." };
    update.set_id = changes.set_id;
  }
  if (changes.rarity !== undefined) {
    if (!RARITIES.includes(changes.rarity)) return { error: "Rareza inválida." };
    update.rarity = changes.rarity;
  }
  if (changes.is_active !== undefined) {
    if (typeof changes.is_active !== "boolean") return { error: "Elige activa o inactiva." };
    update.is_active = changes.is_active;
  }
  if (changes.is_secret !== undefined) {
    if (typeof changes.is_secret !== "boolean") return { error: "Elige secreta o no secreta." };
    update.is_secret = changes.is_secret;
  }
  if (changes.trait_id !== undefined) {
    if (!UUID_RE.test(changes.trait_id)) return { error: "Elige un Rasgo." };
    const { data } = await admin.from("traits").select("id").eq("id", changes.trait_id).maybeSingle();
    if (!data) return { error: "El Rasgo elegido no existe." };
    update.trait_id = changes.trait_id;
  }

  if (changes.genre_id !== undefined) {
    if (!UUID_RE.test(changes.genre_id)) return { error: "Elige un Género." };
    const { data } = await admin.from("genres").select("id").eq("id", changes.genre_id).maybeSingle();
    if (!data) return { error: "El Género elegido no existe." };
    update.genre_id = changes.genre_id;
  }

  if (Object.keys(update).length === 0) {
    return { error: "Marca al menos un campo para cambiar." };
  }

  const { data: updated, error } = await admin
    .from("cards")
    .update(update)
    .in("id", cleanIds)
    .select("id");
  if (error) return { error: error.message };

  revalidatePath(ADMIN.cartas);
  return { updated: (updated ?? []).length };
}

// Quita la marca «carta de medalla» (admin_release_medal_card): la base solo lo permite si ninguna medalla la usa.
export async function releaseMedalCard(cardId: string): Promise<{ ok: true } | { ok: false; error: string }> {
  await requireAdmin();
  if (!UUID_RE.test(String(cardId))) return { ok: false, error: "Esa carta no existe." };
  const admin = createAdminClient();
  const { error } = await admin.rpc("admin_release_medal_card", { p_card_id: cardId });
  if (error) return { ok: false, error: adminMedalError(error.message, "No se pudo quitar la marca. Intenta de nuevo.") };
  revalidatePath(ADMIN.cartas);
  revalidatePath(`${ADMIN.cartas}/${cardId}`);
  return { ok: true };
}
