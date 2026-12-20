// Pesos dentro de la rareza en el sorteo de sobres (game_settings.variant_draw_weight y
// game_settings.weekly_featured_multiplier, migración 20261107). La base los vuelve a validar con un CHECK:
// esto es para dar un mensaje claro antes de guardar.

export const VARIANT_WEIGHT_MIN = 0;
export const VARIANT_WEIGHT_MAX = 1;
export const FEATURED_MULTIPLIER_MIN = 1;
export const FEATURED_MULTIPLIER_MAX = 10;

export type DrawWeights = { variant: number; weekly: number };

// Acepta número o texto (también con coma decimal, como se escribe en Colombia). Vacío o no numérico = null.
function toNumber(raw: unknown): number | null {
  if (typeof raw === "number") return Number.isFinite(raw) ? raw : null;
  if (typeof raw !== "string") return null;
  const text = raw.trim().replace(",", ".");
  if (text === "") return null;
  const value = Number(text);
  return Number.isFinite(value) ? value : null;
}

export function parseDrawWeights(
  variantRaw: unknown,
  weeklyRaw: unknown,
): { ok: true; weights: DrawWeights } | { ok: false; error: string } {
  const variant = toNumber(variantRaw);
  if (variant === null || variant < VARIANT_WEIGHT_MIN || variant > VARIANT_WEIGHT_MAX) {
    return { ok: false, error: "El peso de las variantes tiene que ser un número entre 0 y 1." };
  }
  const weekly = toNumber(weeklyRaw);
  if (weekly === null || weekly < FEATURED_MULTIPLIER_MIN || weekly > FEATURED_MULTIPLIER_MAX) {
    return { ok: false, error: "El multiplicador de la carta de la semana tiene que ser un número entre 1 y 10." };
  }
  return { ok: true, weights: { variant, weekly } };
}
