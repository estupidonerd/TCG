import "server-only";
import { cache } from "react";
import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import type { User } from "@supabase/supabase-js";
import { adminDecision } from "./guard";

export type AdminContext = {
  user: User;
};

// Para usar en el layout del admin y, además, en TODA pantalla o barra que lea con la service_role: el layout no
// basta como única barrera. Sin sesión, manda a /login; con sesión sin ser admin, al inicio. No lanza error porque en
// un Server Component lo normal es redirigir. `cache` evita repetir la consulta dentro de la misma petición.
export const requireAdminOrRedirect = cache(async (): Promise<AdminContext> => {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();

  const { data: profile } = user
    ? await supabase.from("profiles").select("is_admin").eq("id", user.id).single()
    : { data: null };

  const decision = adminDecision(Boolean(user), profile);
  if (decision === "login") redirect("/login?next=/admin");
  if (decision === "home") redirect("/");

  return { user: user! };
});

// Para usar al principio de TODO Server Action del panel /admin. Un Server
// Action es un endpoint propio: que la página que lo llama esté detrás de
// app/admin/layout.tsx NO alcanza para protegerlo, porque se puede invocar
// directo. Por eso cada acción tiene que repetir esta verificación.
export async function requireAdmin(): Promise<AdminContext> {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) {
    throw new Error("No autorizado: sesión requerida.");
  }

  const { data: profile } = await supabase
    .from("profiles")
    .select("is_admin")
    .eq("id", user.id)
    .single();

  if (adminDecision(true, profile) !== "ok") {
    throw new Error("No autorizado: se requiere acceso de administrador.");
  }

  return { user };
}
