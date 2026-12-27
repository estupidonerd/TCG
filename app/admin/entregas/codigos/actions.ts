"use server";

import { requireAdmin } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { generateUniqueCodes } from "@/lib/admin/generate-codes";
import { colombiaDayEndIso } from "@/lib/utils/colombia-time";
import { fetchAllPages } from "@/lib/supabase/fetch-all-pages";
import type { CodeBatchStats } from "@/lib/supabase/types";

const MAX_QUANTITY = 2000;

export type GenerateCodesResult = {
  batchLabel: string;
  packTypeName: string;
  maxUses: number;
  onePerUser: boolean;
  // El DÍA de vencimiento elegido ("AAAA-MM-DD", hora de Colombia), o null.
  expiresDay: string | null;
  codes: string[];
};

// No redirige (a diferencia de las otras acciones de /admin): el resultado
// -incluidos los códigos generados en texto plano- se devuelve al cliente
// para armar el CSV. Es la única vez que los códigos viajan al navegador:
// después de esto, la tabla `codes` sigue sin ser legible por nadie salvo
// service_role.
export async function generateCodeBatch(
  formData: FormData,
): Promise<GenerateCodesResult> {
  await requireAdmin();

  const packTypeId = String(formData.get("pack_type_id") ?? "").trim();
  const quantity = Number(formData.get("quantity") ?? 0);
  const maxUses = Number(formData.get("max_uses") ?? 1);
  const onePerUser = formData.get("one_per_user") === "on";
  const batchLabelInput = String(formData.get("batch_label") ?? "").trim();
  // Llega como día ("AAAA-MM-DD"). Regla del proyecto: el código sirve ese día
  // completo, así que vence a las 23:59:59.999 de Colombia, nunca a las 00:00
  // UTC (que son las 19:00 del día anterior en Bogotá).
  const expiresDay = String(formData.get("expires_at") ?? "").trim() || null;
  const expiresAt = expiresDay ? colombiaDayEndIso(expiresDay) : null;
  if (expiresDay && !expiresAt) throw new Error("La fecha de vencimiento no es válida.");

  if (!packTypeId) throw new Error("Elige un tipo de sobre.");
  if (!Number.isInteger(quantity) || quantity < 1 || quantity > MAX_QUANTITY) {
    throw new Error(`La cantidad tiene que ser un entero entre 1 y ${MAX_QUANTITY}.`);
  }
  if (!Number.isInteger(maxUses) || maxUses < 1) {
    throw new Error("Los usos máximos tienen que ser un entero mayor o igual a 1.");
  }

  const admin = createAdminClient();

  const { data: packType, error: packError } = await admin
    .from("pack_types")
    .select("id, name, archived_at")
    .eq("id", packTypeId)
    .single();
  if (packError || !packType) throw new Error("El tipo de sobre elegido no existe.");
  if (packType.archived_at) {
    throw new Error("Ese tipo de sobre está archivado. Desarchívalo en Sobres o elige otro.");
  }

  const batchLabel =
    batchLabelInput || `${packType.name} ${new Date().toISOString().slice(0, 10)}`;
  const codes = generateUniqueCodes(quantity);

  const rows = codes.map((code) => ({
    code,
    pack_type_id: packTypeId,
    max_uses: maxUses,
    uses_count: 0,
    one_per_user: onePerUser,
    batch_label: batchLabel,
    expires_at: expiresAt,
    is_active: true,
  }));

  const { error } = await admin.from("codes").insert(rows);
  if (error) {
    throw new Error(
      error.code === "23505"
        ? "Colisión al azar generando un código (extremadamente improbable): intenta generar el lote de nuevo."
        : error.message,
    );
  }

  return {
    batchLabel,
    packTypeName: packType.name,
    maxUses,
    onePerUser,
    expiresDay,
    codes,
  };
}

export type CodeDetail = {
  id: string;
  code: string;
  uses_count: number;
  max_uses: number;
  is_active: boolean;
  one_per_user: boolean;
  expires_at: string | null;
  batch_label: string | null;
  pack_type_id: string;
};

// Nombre con el que las estadísticas muestran los códigos sin etiqueta
// (admin_code_batch_stats): para cargarlos hay que buscar batch_label nulo.
const NO_LABEL = "(sin etiqueta)";

// Todos los códigos del lote, aunque pasen de 1000 (Supabase entrega como
// máximo 1000 por consulta): se pide página por página. Sirve para la lista de
// la pantalla y para el CSV.
export async function getBatchCodes(batchLabel: string): Promise<CodeDetail[]> {
  await requireAdmin();
  const admin = createAdminClient();
  return fetchAllPages<CodeDetail>((from, to) =>
    admin
      .from("codes")
      .select("id, code, uses_count, max_uses, is_active, one_per_user, expires_at, batch_label, pack_type_id")
      .filter("batch_label", batchLabel === NO_LABEL ? "is" : "eq", batchLabel === NO_LABEL ? null : batchLabel)
      .order("created_at", { ascending: true })
      .order("id", { ascending: true })
      .range(from, to),
  );
}

// Inhabilitar es siempre seguro (redeem_code ya chequea is_active) y
// reversible. Sirve tanto para códigos nunca usados como ya canjeados.
export async function setCodeActive(codeId: string, isActive: boolean): Promise<void> {
  await requireAdmin();
  const admin = createAdminClient();
  const { error } = await admin.from("codes").update({ is_active: isActive }).eq("id", codeId);
  if (error) throw new Error(error.message);
}

// Borrar un código ya canjeado violaría la FK de redemptions.code_id (no
// tiene on delete cascade/set null a propósito: no queremos perder el
// historial de canjes). Se distingue ese caso con un mensaje claro en vez
// de un error crudo de Postgres.
export async function deleteCode(codeId: string): Promise<void> {
  await requireAdmin();
  const admin = createAdminClient();
  const { error } = await admin.from("codes").delete().eq("id", codeId);
  if (error) {
    throw new Error(
      error.code === "23503"
        ? "No se puede borrar: este código ya fue canjeado al menos una vez. Inhabilítalo en cambio."
        : error.message,
    );
  }
}

export async function setBatchActive(batchLabel: string, isActive: boolean): Promise<void> {
  await requireAdmin();
  const admin = createAdminClient();
  const { error } = await admin
    .from("codes")
    .update({ is_active: isActive })
    .eq("batch_label", batchLabel);
  if (error) throw new Error(error.message);
}

export type DeleteBatchResult = { deletedCount: number; disabledCount: number };

// Borra del lote los códigos que nunca se usaron; los ya canjeados no se
// pueden borrar (ver deleteCode), así que en cambio se inhabilitan, para que
// "borrar lote" igual deje todo el lote sin poder canjearse. Lo hace la base en
// una sola operación (admin_delete_code_batch), así no hay límite de 1000.
export async function deleteBatch(batchLabel: string): Promise<DeleteBatchResult> {
  await requireAdmin();
  const admin = createAdminClient();
  const { data, error } = await admin.rpc("admin_delete_code_batch", { p_batch_label: batchLabel });
  if (error) throw new Error(error.message);
  const result = data as { deleted_count: number; disabled_count: number };
  return { deletedCount: result.deleted_count, disabledCount: result.disabled_count };
}

// Las estadísticas por lote las calcula la base (admin_code_batch_stats), sin
// descargar los códigos: así un lote de más de 1000 códigos cuenta completo.
export async function getCodeBatchStats(): Promise<CodeBatchStats[]> {
  await requireAdmin();
  const admin = createAdminClient();
  const { data, error } = await admin.rpc("admin_code_batch_stats");
  if (error) throw new Error(error.message);
  return ((data as CodeBatchStats[] | null) ?? []).map((b) => ({
    ...b,
    total_codes: Number(b.total_codes),
    total_max_uses: Number(b.total_max_uses),
    total_uses_count: Number(b.total_uses_count),
    fully_redeemed_codes: Number(b.fully_redeemed_codes),
    active_codes: Number(b.active_codes),
  }));
}

// Edición de códigos ya creados (uno o muchos). Solo se envían los campos que
// el admin quiere cambiar; los demás quedan intactos en cada código. La fecha
// llega como DÍA ("AAAA-MM-DD") y se guarda como el final de ese día en hora de
// Colombia (23:59:59.999 America/Bogota), igual que al crear; "" = sin
// vencimiento. Lo hace admin_update_codes en la base, en una sola operación.
export type CodeEditFields = {
  max_uses?: number;
  one_per_user?: boolean;
  expires_day?: string; // "AAAA-MM-DD" o "" (sin vencimiento)
  is_active?: boolean;
  batch_label?: string; // "" = sin etiqueta
  code?: string; // solo un código y nunca canjeado
  pack_type_id?: string; // solo un código y nunca canjeado
};

export type UpdateCodesResult =
  | { updated: number }
  | { needsMergeConfirmation: { label: string; existingCount: number; movingCount: number } }
  | { error: string };

export async function updateCodes(
  codeIds: string[],
  fields: CodeEditFields,
  allowMerge = false,
): Promise<UpdateCodesResult> {
  await requireAdmin();

  const changes: Record<string, unknown> = {};
  if (fields.max_uses !== undefined) changes.max_uses = fields.max_uses;
  if (fields.one_per_user !== undefined) changes.one_per_user = fields.one_per_user;
  if (fields.is_active !== undefined) changes.is_active = fields.is_active;
  if (fields.batch_label !== undefined) changes.batch_label = fields.batch_label;
  if (fields.code !== undefined) changes.code = fields.code;
  if (fields.pack_type_id !== undefined) changes.pack_type_id = fields.pack_type_id;
  if (fields.expires_day !== undefined) {
    const day = fields.expires_day.trim();
    if (day === "") {
      changes.expires_at = null;
    } else {
      const iso = colombiaDayEndIso(day);
      if (!iso) return { error: "La fecha de vencimiento no es válida." };
      changes.expires_at = iso;
    }
  }
  if (Object.keys(changes).length === 0) return { error: "Marca al menos un campo para cambiar." };

  const admin = createAdminClient();
  const { data, error } = await admin.rpc("admin_update_codes", {
    p_code_ids: codeIds,
    p_changes: changes,
    p_allow_merge: allowMerge,
  });
  if (error) {
    return {
      error: error.code === "23505" ? "Ya existe otro código con ese texto. Elige uno distinto." : error.message,
    };
  }

  const result = data as {
    updated?: number;
    needs_merge_confirmation?: boolean;
    label?: string;
    existing_count?: number;
    moving_count?: number;
  };
  if (result.needs_merge_confirmation) {
    return {
      needsMergeConfirmation: {
        label: result.label ?? "",
        existingCount: result.existing_count ?? 0,
        movingCount: result.moving_count ?? codeIds.length,
      },
    };
  }
  return { updated: result.updated ?? 0 };
}
