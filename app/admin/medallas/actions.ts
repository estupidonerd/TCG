"use server";

import { revalidatePath } from "next/cache";
import { requireAdmin } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { adminMedalError, UUID_RE } from "@/lib/medals/admin";
import { removeMedalIcon, uploadMedalIcon } from "@/lib/medals/icon-storage";
import { ruleDef, ruleFromFields, type RuleFieldValues } from "@/lib/medals/rules";

export type SaveMedalResult = { ok: true } | { ok: false; error: string };
export type ReevaluateResult = { ok: true; checked: number; awarded: number; failed: number } | { ok: false; error: string };

function refresh() {
  revalidatePath("/admin/medallas");
  revalidatePath("/medallas");
}

// Crea o edita una medalla con todos sus datos (admin_save_medal) y sube su ícono. El ícono vive en
// card-images/medals/<uuid>.<ext>: al reemplazarlo se borra el anterior DESPUÉS de guardar; si el guardado falla, se
// borra el nuevo. No existe borrar medallas: se desactivan.
export async function saveMedal(formData: FormData): Promise<SaveMedalResult> {
  await requireAdmin();

  const idRaw = String(formData.get("id") ?? "").trim();
  if (idRaw !== "" && !UUID_RE.test(idRaw)) return { ok: false, error: "Esa medalla no existe." };
  const id = idRaw === "" ? null : idRaw;

  const isAutomatic = formData.get("is_automatic") === "on";
  let rule: Record<string, unknown> | null = null;
  if (isAutomatic) {
    const type = String(formData.get("rule_type") ?? "");
    const def = ruleDef(type);
    if (!def) return { ok: false, error: "Elige el tipo de regla." };
    const values: RuleFieldValues = {};
    for (const field of def.fields) {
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
    const parsed = ruleFromFields(type, values);
    if (!parsed.ok) return { ok: false, error: parsed.error };
    rule = parsed.rule;
  }

  const rewardRaw = String(formData.get("reward_card_id") ?? "").trim();
  if (rewardRaw !== "" && !UUID_RE.test(rewardRaw)) return { ok: false, error: "La carta de recompensa no es válida." };
  const sortRaw = String(formData.get("sort_order") ?? "").trim();
  const sortOrder = sortRaw === "" ? 0 : Number(sortRaw);
  if (!Number.isInteger(sortOrder) || sortOrder < 0 || sortOrder > 10000) {
    return { ok: false, error: "El orden tiene que ser un número entero entre 0 y 10000." };
  }

  const admin = createAdminClient();
  let oldUrl: string | null = null;
  if (id) {
    const { data: before } = await admin.from("medals").select("icon_url").eq("id", id).maybeSingle();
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

  const { error } = await admin.rpc("admin_save_medal", {
    p_id: id,
    p_data: {
      name: String(formData.get("name") ?? ""),
      description: String(formData.get("description") ?? ""),
      icon_url: iconUrl,
      is_automatic: isAutomatic,
      auto_rule: rule,
      reward_card_id: rewardRaw === "" ? null : rewardRaw,
      is_active: formData.get("is_active") === "on",
      sort_order: sortOrder,
    },
  });
  if (error) {
    await removeMedalIcon(admin, newUrl);
    return { ok: false, error: adminMedalError(error.message) };
  }
  if (oldUrl && oldUrl !== iconUrl) await removeMedalIcon(admin, oldUrl);
  refresh();
  return { ok: true };
}

// «Volver a evaluar ahora»: revisa a TODOS los jugadores contra una regla que no se revisa sola (hoy, el evento por
// tiempo limitado) y otorga la medalla a quien la cumple y todavía no la tiene.
export async function reevaluateMedal(medalId: string): Promise<ReevaluateResult> {
  await requireAdmin();
  if (!UUID_RE.test(String(medalId))) return { ok: false, error: "Esa medalla no existe." };
  const admin = createAdminClient();
  const { data, error } = await admin.rpc("admin_reevaluate_medal", { p_medal_id: medalId });
  if (error) return { ok: false, error: adminMedalError(error.message, "No se pudo revisar a los jugadores. Intenta de nuevo.") };
  const result = (data ?? {}) as { checked?: number; awarded?: number; failed?: number };
  refresh();
  return { ok: true, checked: result.checked ?? 0, awarded: result.awarded ?? 0, failed: result.failed ?? 0 };
}
