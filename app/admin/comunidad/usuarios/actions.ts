"use server";

import { ADMIN } from "@/lib/admin/routes";
import { revalidatePath } from "next/cache";
import { requireAdmin } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { deleteAccountEverywhere } from "@/lib/account/delete-account";
import { adminMedalError, UUID_RE } from "@/lib/medals/admin";
import type { AdminUserMedal, GivableMedal } from "@/lib/medals/types";

// current_date + N días, calculado en UTC (mismo criterio que usa Postgres
// por defecto para current_date) para que coincida exactamente con
// is_banned() del lado de la base: banear hoy por 1 día deja banned_until
// en mañana, y la persona puede volver a entrar apenas empiece ese día.
function bannedUntilInDays(days: number): string {
  const today = new Date();
  const target = new Date(
    Date.UTC(today.getUTCFullYear(), today.getUTCMonth(), today.getUTCDate() + days),
  );
  return target.toISOString().slice(0, 10);
}

export async function banPlayer(userId: string, days: number): Promise<string> {
  const { user } = await requireAdmin();

  if (userId === user.id) {
    throw new Error("No puedes banearte a ti mismo.");
  }

  if (!Number.isInteger(days) || days < 1) {
    throw new Error("La cantidad de días tiene que ser un entero mayor o igual a 1.");
  }

  const bannedUntil = bannedUntilInDays(days);
  const admin = createAdminClient();
  const { error } = await admin
    .from("profiles")
    .update({ banned_until: bannedUntil })
    .eq("id", userId);

  if (error) throw new Error(error.message);
  return bannedUntil;
}

export async function unbanPlayer(userId: string): Promise<void> {
  await requireAdmin();
  const admin = createAdminClient();
  const { error } = await admin.from("profiles").update({ banned_until: null }).eq("id", userId);
  if (error) throw new Error(error.message);
}

// Lo que el admin tiene que escribir para confirmar: el correo exacto de la
// cuenta. Si el método de acceso no compartió correo (Twitch, por ejemplo), su
// código de jugador; y si ya no tiene perfil (quedó a medio borrar), su id.
async function confirmTargetFor(userId: string): Promise<string> {
  const admin = createAdminClient();
  const [{ data: authData }, { data: profile }] = await Promise.all([
    admin.auth.admin.getUserById(userId),
    admin.from("profiles").select("player_code").eq("id", userId).maybeSingle(),
  ]);
  return authData?.user?.email || (profile?.player_code as string | null) || userId;
}

export type DeletePlayerResult = { error?: string };

// Borra una cuenta desde /admin/comunidad/usuarios. Devuelve el error como dato (no lo
// lanza) para que el mensaje llegue tal cual a la pantalla.
export async function deletePlayerAccount(
  userId: string,
  confirmText: string,
): Promise<DeletePlayerResult> {
  const { user } = await requireAdmin();
  if (userId === user.id) {
    return { error: "No puedes eliminar tu propia cuenta desde aquí." };
  }

  const admin = createAdminClient();
  const [{ data: authData }, { data: profile }] = await Promise.all([
    admin.auth.admin.getUserById(userId),
    admin.from("profiles").select("is_admin").eq("id", userId).maybeSingle(),
  ]);
  if (!authData?.user && !profile) {
    return { error: "Esa cuenta ya no existe." };
  }
  if (profile?.is_admin) {
    return { error: "No se puede eliminar una cuenta de administrador." };
  }

  const expected = (await confirmTargetFor(userId)).trim().toLowerCase();
  if (confirmText.trim().toLowerCase() !== expected) {
    return { error: "Lo que escribiste no coincide. Revisa y vuelve a intentarlo." };
  }

  const outcome = await deleteAccountEverywhere(userId, "admin");
  if (!outcome.ok) {
    return {
      error:
        outcome.stage === "auth"
          ? "Los datos de la cuenta ya se borraron, pero no se pudo borrar en Auth. Vuelve a intentarlo: la cuenta sigue en la lista."
          : outcome.message,
    };
  }

  revalidatePath(ADMIN.usuarios);
  revalidatePath(ADMIN.inicio);
  return {};
}

// ---------------------------------------------------------------------------
// Medallas de un jugador (1.3): ver las que tiene, otorgar una manual (con una nota opcional; si la medalla tiene carta
// de recompensa se entrega en el mismo momento) y quitar una manual. Desactivadas y automáticas no se otorgan ni se
// quitan a mano (la base lo rechaza); quitar una manual no quita la carta que dio.
// ---------------------------------------------------------------------------
export type UserMedalsInfo = { medals: AdminUserMedal[]; givable: GivableMedal[] };

export async function getUserMedals(userId: string): Promise<{ ok: true; info: UserMedalsInfo } | { ok: false; error: string }> {
  await requireAdmin();
  if (!UUID_RE.test(String(userId))) return { ok: false, error: "Ese jugador no existe." };
  const admin = createAdminClient();
  const [mine, catalog] = await Promise.all([
    admin
      .from("user_medals")
      .select("medal_id, awarded_at, note, medals(name, icon_url, is_automatic, is_active)")
      .eq("user_id", userId)
      .order("awarded_at"),
    admin
      .from("medals")
      .select("id, name, reward_card_id")
      .eq("is_automatic", false)
      .eq("is_active", true)
      .order("sort_order")
      .order("family_id")
      .order("level_order")
      .order("created_at"),
  ]);
  if (mine.error || catalog.error) return { ok: false, error: "No se pudieron leer las medallas de este jugador." };

  type Row = {
    medal_id: string;
    awarded_at: string;
    note: string | null;
    medals: { name: string; icon_url: string | null; is_automatic: boolean; is_active: boolean } | { name: string; icon_url: string | null; is_automatic: boolean; is_active: boolean }[] | null;
  };
  const medals: AdminUserMedal[] = ((mine.data ?? []) as unknown as Row[]).map((r) => {
    const m = Array.isArray(r.medals) ? r.medals[0] : r.medals;
    return {
      medal_id: r.medal_id,
      name: m?.name ?? "Medalla que ya no existe",
      icon_url: m?.icon_url ?? null,
      is_automatic: m?.is_automatic ?? false,
      is_active: m?.is_active ?? false,
      awarded_at: r.awarded_at,
      note: r.note,
    };
  });
  const owned = new Set(medals.map((m) => m.medal_id));
  const givable: GivableMedal[] = ((catalog.data ?? []) as { id: string; name: string; reward_card_id: string | null }[])
    .filter((m) => !owned.has(m.id))
    .map((m) => ({ id: m.id, name: m.name, has_reward_card: m.reward_card_id !== null }));
  return { ok: true, info: { medals, givable } };
}

export async function giveMedalToUser(
  userId: string,
  medalId: string,
  note: string,
): Promise<{ ok: true } | { ok: false; error: string }> {
  await requireAdmin();
  if (!UUID_RE.test(String(userId)) || !UUID_RE.test(String(medalId))) return { ok: false, error: "Elige una medalla." };
  const admin = createAdminClient();
  const { error } = await admin.rpc("admin_give_medal", { p_user_id: userId, p_medal_id: medalId, p_note: note.trim() === "" ? null : note });
  if (error) return { ok: false, error: adminMedalError(error.message, "No se pudo otorgar la medalla. Intenta de nuevo.") };
  revalidatePath(ADMIN.medallasDiseno);
  return { ok: true };
}

export async function revokeMedalFromUser(userId: string, medalId: string): Promise<{ ok: true } | { ok: false; error: string }> {
  await requireAdmin();
  if (!UUID_RE.test(String(userId)) || !UUID_RE.test(String(medalId))) return { ok: false, error: "Elige una medalla." };
  const admin = createAdminClient();
  const { error } = await admin.rpc("admin_revoke_medal", { p_user_id: userId, p_medal_id: medalId });
  if (error) return { ok: false, error: adminMedalError(error.message, "No se pudo quitar la medalla. Intenta de nuevo.") };
  revalidatePath(ADMIN.medallasDiseno);
  return { ok: true };
}
