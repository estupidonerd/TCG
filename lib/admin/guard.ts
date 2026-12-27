// Qué se hace con quien pide algo del admin. Puro: lo usa lib/admin/require-admin.ts y se prueba solo.
export type AdminDecision = "login" | "home" | "ok";

export function adminDecision(hasUser: boolean, profile: { is_admin?: boolean | null } | null | undefined): AdminDecision {
  if (!hasUser) return "login";
  // Sin perfil o sin la marca de admin es un jugador normal: con duda, no entra.
  return profile?.is_admin === true ? "ok" : "home";
}
