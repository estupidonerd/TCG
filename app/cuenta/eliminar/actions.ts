"use server";

import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { deleteAccountEverywhere } from "@/lib/account/delete-account";

export type DeleteAccountResult = { error: string };

// La palabra de confirmación se revalida aquí: el navegador ya la exige para
// activar el botón, pero esta es la verificación que cuenta. El borrado lo hace
// deleteAccountEverywhere (base -> Storage -> Auth), igual que desde el admin.
// Devuelve el error como dato (no lo lanza) para que el mensaje llegue tal cual.
export async function deleteAccount(confirmText: string): Promise<DeleteAccountResult | void> {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) {
    redirect("/login");
  }

  if (confirmText.trim().toLowerCase() !== "borrar") {
    return { error: "Escribe borrar para confirmar." };
  }

  const outcome = await deleteAccountEverywhere(user.id, "player");

  if (!outcome.ok) {
    if (outcome.stage === "auth") {
      return {
        error:
          "Tus datos ya se borraron, pero no pudimos terminar de cerrar tu cuenta. Vuelve a intentarlo.",
      };
    }
    if (/administrador/i.test(outcome.message)) {
      return { error: "Las cuentas de administrador no se pueden eliminar desde aquí." };
    }
    return { error: "No pudimos eliminar tu cuenta. Vuelve a intentarlo." };
  }

  try {
    await supabase.auth.signOut();
  } catch {
    // La cuenta ya no existe: el cierre de sesión en el servidor puede fallar,
    // pero las cookies locales ya se limpiaron. No es crítico.
  }

  redirect("/?cuenta_eliminada=1");
}
