"use server";

import { revalidatePath } from "next/cache";
import { requireAdmin } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { deleteAccountEverywhere } from "@/lib/account/delete-account";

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

// Borra una cuenta desde /admin/usuarios. Devuelve el error como dato (no lo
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

  revalidatePath("/admin/usuarios");
  revalidatePath("/admin");
  return {};
}
