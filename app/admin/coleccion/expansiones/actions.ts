"use server";

import { ADMIN } from "@/lib/admin/routes";
import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { requireAdmin } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { slugify } from "@/lib/utils/slugify";
import { FRAME_MIME, parseSetFrame } from "@/lib/cards/frame-admin";

type Admin = ReturnType<typeof createAdminClient>;

// Valida lo del marco y, solo si todo está bien, sube la imagen nueva. Devuelve las columnas a escribir.
async function frameColumns(admin: Admin, formData: FormData, currentUrl: string | null) {
  const parsed = parseSetFrame(formData, currentUrl);
  if (!parsed.ok) throw new Error(parsed.error);
  const { update, file } = parsed.value;
  if (!file) return update;

  // Un archivo nuevo por subida: la URL cambia y ninguna caché sirve el marco anterior.
  const path = `card-sets/frame-${crypto.randomUUID()}.${FRAME_MIME[file.type]}`;
  const { error } = await admin.storage.from("card-images").upload(path, file, { contentType: file.type });
  if (error) throw new Error(`Error subiendo el marco: ${error.message}`);
  return { ...update, frame_url: admin.storage.from("card-images").getPublicUrl(path).data.publicUrl };
}

function parseSetInput(formData: FormData) {
  const name = String(formData.get("name") ?? "").trim();
  const slugInput = String(formData.get("slug") ?? "").trim();
  const description = String(formData.get("description") ?? "").trim();
  const releasedAt = String(formData.get("released_at") ?? "").trim();
  const isActive = formData.get("is_active") === "on";
  // Grupo especial (2.19): su anillo de progreso no se muestra hasta que el jugador tenga una carta.
  const hideProgressUntilOwned = formData.get("hide_progress_until_owned") === "on";

  if (!name) throw new Error("El nombre es obligatorio.");

  return {
    name,
    slug: slugify(slugInput || name),
    description: description || null,
    released_at: releasedAt || null,
    is_active: isActive,
    hide_progress_until_owned: hideProgressUntilOwned,
  };
}

export async function createSet(formData: FormData) {
  await requireAdmin();
  const input = parseSetInput(formData);

  const admin = createAdminClient();
  const frame = await frameColumns(admin, formData, null);
  const { error } = await admin.from("card_sets").insert({ ...input, ...frame });
  if (error) throw new Error(error.message);

  revalidatePath(ADMIN.expansiones);
  redirect(ADMIN.expansiones);
}

export async function updateSet(id: string, formData: FormData) {
  await requireAdmin();
  const input = parseSetInput(formData);

  const admin = createAdminClient();
  const { data: current, error: fetchError } = await admin.from("card_sets").select("*").eq("id", id).single();
  if (fetchError) throw new Error(fetchError.message);
  const frame = await frameColumns(admin, formData, (current?.frame_url as string | null | undefined) ?? null);
  const { error } = await admin.from("card_sets").update({ ...input, ...frame }).eq("id", id);
  if (error) throw new Error(error.message);

  revalidatePath(ADMIN.expansiones);
  redirect(ADMIN.expansiones);
}
