// El botón externo de la Tienda: lo que comparten la pantalla del jugador, la del admin y su acción. Todo
// puro. La base (restricción game_settings_shop_link_valid) vuelve a revisar lo mismo.

export const SHOP_LINK_LIMITS = { label: 24, url: 500 } as const;

export type ShopLink = { label: string; url: string };

type Result<T> = { ok: true; value: T } | { ok: false; error: string };

// Cuenta caracteres como los cuenta la base (no bytes ni unidades UTF-16): una tilde o un emoji es uno.
export function charCount(text: string): number {
  return Array.from(text).length;
}

// Revisa el texto y la dirección que escribe el admin. Devuelve los valores ya recortados.
export function validateShopLink(label: string, url: string): Result<ShopLink> {
  const l = label.trim();
  const u = url.trim();
  if (l === "" && u === "") return { ok: false, error: "Escribe el texto y la dirección, o usa «Quitar» para no mostrar el botón." };
  if (l === "") return { ok: false, error: `Escribe el texto del botón (de 1 a ${SHOP_LINK_LIMITS.label} caracteres).` };
  if (charCount(l) > SHOP_LINK_LIMITS.label) return { ok: false, error: `El texto puede tener hasta ${SHOP_LINK_LIMITS.label} caracteres.` };
  if (u === "") return { ok: false, error: "Escribe la dirección del botón." };
  if (!u.startsWith("https://") || /\s/.test(u) || u.length === "https://".length) {
    return { ok: false, error: "La dirección tiene que empezar por https:// y no puede llevar espacios." };
  }
  if (charCount(u) > SHOP_LINK_LIMITS.url) return { ok: false, error: `La dirección puede tener hasta ${SHOP_LINK_LIMITS.url} caracteres.` };
  try {
    const parsed = new URL(u);
    if (parsed.protocol !== "https:" || parsed.hostname === "") throw new Error("sin dominio");
  } catch {
    return { ok: false, error: "La dirección no es válida." };
  }
  return { ok: true, value: { label: l, url: u } };
}

// Lo que se lee de game_settings → el botón que se muestra, o null si no hay (o no es válido: nunca se
// pinta un enlace que no pase la misma revisión).
export function readShopLink(row: { shop_link_label?: string | null; shop_link_url?: string | null } | null | undefined): ShopLink | null {
  if (!row || !row.shop_link_label || !row.shop_link_url) return null;
  const result = validateShopLink(row.shop_link_label, row.shop_link_url);
  return result.ok ? result.value : null;
}

// Los errores de la base que se muestran al admin (la restricción es la última defensa).
export function adminShopLinkError(message: string | null | undefined): string {
  return (message ?? "").includes("game_settings_shop_link_valid")
    ? "El texto o la dirección no cumplen las reglas (texto de 1 a 24 caracteres y dirección con https://)."
    : "No se pudo guardar. Intenta de nuevo.";
}
