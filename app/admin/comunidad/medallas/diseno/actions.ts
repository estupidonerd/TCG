"use server";

import { ADMIN } from "@/lib/admin/routes";
import { revalidatePath } from "next/cache";
import { requireAdmin } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { adminMedalError, UUID_RE } from "@/lib/medals/admin";
import { removeMedalIcon, uploadMedalIcon } from "@/lib/medals/icon-storage";
import { isVisibility } from "@/lib/medals/progress";
import { fixedFields, paramsFromFields, ruleDef, type RuleFieldValues } from "@/lib/medals/rules";

export type SaveResult = { ok: true } | { ok: false; error: string };
export type ReevaluateResult = { ok: true; checked: number; awarded: number; failed: number } | { ok: false; error: string };

function refresh() {
  revalidatePath(ADMIN.medallasDiseno);
  revalidatePath(ADMIN.medallasTitulos);
  revalidatePath("/medallas");
}

type LevelInput = {
  id: string | null;
  value: string;
  starts_title_id: string;
  manual_name: string;
  description: string;
  reward_card_id: string;
  is_active: boolean;
};

// Los niveles como vienen del formulario, ya revisados de forma. Las reglas de negocio las valida la base.
function parseLevels(raw: string): Record<string, unknown>[] | string {
  let list: unknown;
  try {
    list = JSON.parse(raw);
  } catch {
    return "Faltan los datos de un nivel.";
  }
  if (!Array.isArray(list) || list.length === 0) return "Agrega al menos un nivel.";
  const out: Record<string, unknown>[] = [];
  for (const item of list) {
    if (!item || typeof item !== "object") return "Faltan los datos de un nivel.";
    const level = item as LevelInput;
    for (const id of [level.id, level.starts_title_id, level.reward_card_id]) {
      if (id && !UUID_RE.test(String(id))) return "Faltan los datos de un nivel.";
    }
    const value = String(level.value ?? "").trim();
    if (value !== "" && !/^\d{1,6}$/.test(value)) return "Cada nivel necesita un número entero mayor que cero.";
    out.push({
      id: level.id || null,
      value: value === "" ? null : Number(value),
      starts_title_id: level.starts_title_id || null,
      manual_name: String(level.manual_name ?? ""),
      description: String(level.description ?? ""),
      reward_card_id: level.reward_card_id || null,
      is_active: level.is_active !== false,
    });
  }
  return out;
}

// Crea o edita una familia con todos sus niveles (admin_save_medal_family) y sube su ícono. Al reemplazar el ícono se
// borra el anterior DESPUÉS de guardar, salvo que sea el que tenía alguna medalla antes de las familias (lo necesita el
// rollback). Guardar no borra niveles: para eso está deleteMedalLevel.
export async function saveFamily(formData: FormData): Promise<SaveResult> {
  await requireAdmin();

  const idRaw = String(formData.get("id") ?? "").trim();
  if (idRaw !== "" && !UUID_RE.test(idRaw)) return { ok: false, error: "Esa familia no existe." };
  const id = idRaw === "" ? null : idRaw;

  const visibility = String(formData.get("visibility") ?? "");
  if (!isVisibility(visibility)) return { ok: false, error: "Elige cómo se ve en Medallas." };

  const ruleType = String(formData.get("rule_type") ?? "");
  let params: Record<string, unknown> = {};
  if (ruleType !== "") {
    const def = ruleDef(ruleType);
    if (!def) return { ok: false, error: "Ese tipo de regla no existe." };
    const values: RuleFieldValues = {};
    for (const field of fixedFields(def)) {
      if (field.kind === "cards") {
        let ids: unknown = [];
        try {
          ids = JSON.parse(String(formData.get(`rule_${field.key}`) ?? "[]"));
        } catch {
          return { ok: false, error: "La lista de cartas no es válida." };
        }
        values[field.key] = Array.isArray(ids) ? ids.map(String) : [];
      } else {
        values[field.key] = String(formData.get(`rule_${field.key}`) ?? "");
      }
    }
    const parsed = paramsFromFields(ruleType, values);
    if (!parsed.ok) return { ok: false, error: parsed.error };
    params = parsed.params;
  }

  const levels = parseLevels(String(formData.get("levels") ?? "[]"));
  if (typeof levels === "string") return { ok: false, error: levels };
  const sortRaw = String(formData.get("sort_order") ?? "").trim();
  const sortOrder = sortRaw === "" ? 0 : Number(sortRaw);
  if (!Number.isInteger(sortOrder) || sortOrder < 0 || sortOrder > 10000) {
    return { ok: false, error: "El orden tiene que ser un número entero entre 0 y 10000." };
  }

  const admin = createAdminClient();
  let oldUrl: string | null = null;
  if (id) {
    const { data: before } = await admin.from("medal_families").select("icon_url").eq("id", id).maybeSingle();
    oldUrl = (before as { icon_url: string | null } | null)?.icon_url ?? null;
  }

  const file = formData.get("icon");
  const removeRequested = formData.get("remove_icon") === "on";
  let newUrl: string | null = null;
  try {
    if (file instanceof File && file.size > 0) newUrl = await uploadMedalIcon(admin, file);
  } catch (e) {
    return { ok: false, error: e instanceof Error ? e.message : "No se pudo subir el ícono." };
  }
  const iconUrl = newUrl ?? (removeRequested ? null : oldUrl);

  const { error } = await admin.rpc("admin_save_medal_family", {
    p_id: id,
    p_data: {
      name: String(formData.get("name") ?? ""),
      icon_url: iconUrl,
      rule_type: ruleType === "" ? null : ruleType,
      rule_params: params,
      visibility,
      is_active: formData.get("is_active") === "on",
      sort_order: sortOrder,
      levels,
    },
  });
  if (error) {
    await removeMedalIcon(admin, newUrl);
    return { ok: false, error: adminMedalError(error.message) };
  }
  if (oldUrl && oldUrl !== iconUrl) await removeIconIfUnused(admin, oldUrl);
  refresh();
  return { ok: true };
}

// El ícono genérico de /medallas (para las que no tienen uno propio): mismas reglas de archivo que los de familia. Al
// reemplazarlo o quitarlo se borra el anterior.
export async function saveGenericIcon(formData: FormData): Promise<SaveResult> {
  await requireAdmin();
  const file = formData.get("icon");
  const remove = formData.get("remove") === "on";
  const hasFile = file instanceof File && file.size > 0;
  if (!remove && !hasFile) return { ok: false, error: "Elige un archivo." };

  const admin = createAdminClient();
  const { data: before, error: readError } = await admin.from("game_settings").select("medal_generic_icon_url").eq("id", true).maybeSingle();
  if (readError) return { ok: false, error: "No se pudo guardar. Intenta de nuevo." };
  const oldUrl = (before as { medal_generic_icon_url: string | null } | null)?.medal_generic_icon_url ?? null;

  let newUrl: string | null = null;
  if (!remove && hasFile) {
    try {
      newUrl = await uploadMedalIcon(admin, file as File);
    } catch (e) {
      return { ok: false, error: e instanceof Error ? e.message : "No se pudo subir el ícono." };
    }
  }
  const { error } = await admin.from("game_settings").update({ medal_generic_icon_url: newUrl }).eq("id", true);
  if (error) {
    await removeMedalIcon(admin, newUrl);
    return { ok: false, error: "No se pudo guardar. Intenta de nuevo." };
  }
  if (oldUrl && oldUrl !== newUrl) await removeMedalIcon(admin, oldUrl);
  refresh();
  return { ok: true };
}

async function removeIconIfUnused(admin: ReturnType<typeof createAdminClient>, url: string) {
  const [kept, shared] = await Promise.all([
    admin.from("medals").select("id", { count: "exact", head: true }).eq("before_icon_url", url),
    admin.from("medal_families").select("id", { count: "exact", head: true }).eq("icon_url", url),
  ]);
  // Si no se pudo comprobar, se deja: un archivo de más no estorba.
  if (kept.error || shared.error || (kept.count ?? 0) > 0 || (shared.count ?? 0) > 0) return;
  await removeMedalIcon(admin, url);
}

// «Volver a evaluar ahora» de una familia: revisa a todos contra cada nivel activo y otorga lo que ya cumplen.
export async function reevaluateFamily(familyId: string): Promise<ReevaluateResult> {
  await requireAdmin();
  if (!UUID_RE.test(String(familyId))) return { ok: false, error: "Esa familia no existe." };
  const admin = createAdminClient();
  const { data, error } = await admin.rpc("admin_reevaluate_medal_family", { p_family_id: familyId });
  if (error) return { ok: false, error: adminMedalError(error.message, "No se pudo revisar a los jugadores. Intenta de nuevo.") };
  const result = (data ?? {}) as { checked?: number; awarded?: number; failed?: number };
  refresh();
  return { ok: true, checked: result.checked ?? 0, awarded: result.awarded ?? 0, failed: result.failed ?? 0 };
}

export type DeleteLevelResult = { ok: true; familyDeleted: boolean } | { ok: false; error: string };

// Borra un nivel (admin_delete_medal_level): lo pierde quien lo tenga. Si alguien lo tiene, la base exige su nombre.
export async function deleteMedalLevel(medalId: string, confirmName: string): Promise<DeleteLevelResult> {
  await requireAdmin();
  if (!UUID_RE.test(String(medalId))) return { ok: false, error: "Ese nivel no existe." };
  const admin = createAdminClient();
  const { data, error } = await admin.rpc("admin_delete_medal_level", { p_medal_id: medalId, p_confirm_name: String(confirmName) });
  // También si falla: la cuenta de jugadores que se ve en la pantalla puede estar vieja.
  refresh();
  if (error) return { ok: false, error: adminMedalError(error.message, "No se pudo borrar. Intenta de nuevo.") };
  return { ok: true, familyDeleted: (data as { family_deleted?: boolean } | null)?.family_deleted === true };
}
