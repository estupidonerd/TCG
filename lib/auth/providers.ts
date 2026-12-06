import type { User } from "@supabase/supabase-js";

// Nombres amigables de los métodos de acceso. Hoy se entra con Google, Discord
// y Twitch; el resto está por si Supabase reporta otro proveedor.
const LABELS: Record<string, string> = {
  google: "Google",
  discord: "Discord",
  twitch: "Twitch",
  email: "Correo y contraseña",
  github: "GitHub",
  apple: "Apple",
  facebook: "Facebook",
  twitter: "X (Twitter)",
};

export function providerLabel(provider: string): string {
  const key = provider.trim().toLowerCase();
  return LABELS[key] ?? (key ? key.charAt(0).toUpperCase() + key.slice(1) : "Desconocido");
}

// Métodos de acceso de la cuenta, tal como los reporta el sistema de
// autenticación para la sesión actual (identities); si no vienen, cae a los
// metadatos de la cuenta. Sin duplicados.
export function providersOfUser(user: User): string[] {
  const fromIdentities = (user.identities ?? []).map((identity) => identity.provider);
  const fromMeta = Array.isArray(user.app_metadata?.providers)
    ? (user.app_metadata.providers as string[])
    : user.app_metadata?.provider
      ? [user.app_metadata.provider as string]
      : [];
  return [...new Set((fromIdentities.length ? fromIdentities : fromMeta).filter(Boolean))];
}

// El correo de la cuenta; si el método principal no lo compartió, el de alguna
// identidad vinculada que sí lo tenga. null = ningún método compartió un correo.
export function emailOfUser(user: User): string | null {
  if (user.email) return user.email;
  for (const identity of user.identities ?? []) {
    const email = (identity.identity_data as { email?: unknown } | undefined)?.email;
    if (typeof email === "string" && email.trim()) return email;
  }
  return null;
}
