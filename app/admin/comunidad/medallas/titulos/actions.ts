"use server";

import { ADMIN } from "@/lib/admin/routes";
import { revalidatePath } from "next/cache";
import { requireAdmin } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { adminMedalError, UUID_RE } from "@/lib/medals/admin";
import { removeMedalIcon, uploadMedalMark } from "@/lib/medals/icon-storage";

export type SaveResult = { ok: true } | { ok: false; error: string };

function refresh() {
  revalidatePath(ADMIN.medallasTitulos);
  revalidatePath(ADMIN.medallasDiseno);
  revalidatePath("/medallas");
}

// Crea o edita un título (admin_save_medal_title), que además recalcula los nombres de todas las familias. La marca se
// revisa leyendo el archivo antes de subirlo. removeMedalIcon solo borra archivos subidos: las marcas de fábrica son del
// proyecto y no se tocan.
export async function saveTitle(formData: FormData): Promise<SaveResult> {
  await requireAdmin();

  const idRaw = String(formData.get("id") ?? "").trim();
  if (idRaw !== "" && !UUID_RE.test(idRaw)) return { ok: false, error: "Ese título no existe." };
  const id = idRaw === "" ? null : idRaw;
  const intensity = Number(String(formData.get("intensity") ?? "100").trim());
  if (!Number.isInteger(intensity) || intensity < 0 || intensity > 100) return { ok: false, error: "La intensidad va de 0 a 100." };
  const sortOrder = Number(String(formData.get("sort_order") ?? "0").trim() || "0");
  if (!Number.isInteger(sortOrder) || sortOrder < 0 || sortOrder > 10000) {
    return { ok: false, error: "El orden tiene que ser un número entero entre 0 y 10000." };
  }

  const admin = createAdminClient();
  let oldUrl: string | null = null;
  if (id) {
    const { data: before } = await admin.from("medal_titles").select("mark_url").eq("id", id).maybeSingle();
    oldUrl = (before as { mark_url: string | null } | null)?.mark_url ?? null;
  }

  const file = formData.get("mark");
  let newUrl: string | null = null;
  try {
    if (file instanceof File && file.size > 0) newUrl = await uploadMedalMark(admin, file);
  } catch (e) {
    return { ok: false, error: e instanceof Error ? e.message : "No se pudo subir la marca." };
  }
  const markUrl = newUrl ?? (formData.get("remove_mark") === "on" ? null : oldUrl);

  const { error } = await admin.rpc("admin_save_medal_title", {
    p_id: id,
    p_data: {
      name: String(formData.get("name") ?? ""),
      mark_url: markUrl,
      color_token: String(formData.get("color_token") ?? ""),
      color_hex: String(formData.get("color_hex") ?? ""),
      intensity,
      sort_order: sortOrder,
    },
  });
  if (error) {
    await removeMedalIcon(admin, newUrl);
    return { ok: false, error: adminMedalError(error.message) };
  }
  if (oldUrl && oldUrl !== markUrl) await removeMedalIcon(admin, oldUrl);
  refresh();
  return { ok: true };
}

export async function deleteTitle(titleId: string): Promise<SaveResult> {
  await requireAdmin();
  if (!UUID_RE.test(String(titleId))) return { ok: false, error: "Ese título no existe." };
  const admin = createAdminClient();
  const { data: before } = await admin.from("medal_titles").select("mark_url").eq("id", titleId).maybeSingle();
  const { error } = await admin.rpc("admin_delete_medal_title", { p_id: titleId });
  if (error) return { ok: false, error: adminMedalError(error.message, "No se pudo borrar el título. Intenta de nuevo.") };
  await removeMedalIcon(admin, (before as { mark_url: string | null } | null)?.mark_url ?? null);
  refresh();
  return { ok: true };
}
