// Tienda: lo que comparten la pantalla del admin y sus acciones (lectura de lo que llega del
// formulario, conversión de fechas y textos). Todo puro para poder probarlo.
import type { ShopKind, ShopPeriod } from "./types";

export const SHOP_KINDS: ShopKind[] = ["pack", "shield", "random_card", "forge_item"];
export const SHOP_PERIODS: ShopPeriod[] = ["day", "week", "cycle", "forever"];

export const SHOP_LIMITS = {
  title: 80,
  description: 300,
  price: { min: 1, max: 100000000 },
  quantity: { min: 1, max: 1000 },
  stock: { max: 1000000 },
  limit: { min: 1, max: 1000 },
} as const;

type Result<T> = { ok: true; value: T } | { ok: false; error: string };

export type ShopItemInput = {
  id: string | null;
  kind: ShopKind;
  title: string;
  description: string | null;
  refId: string | null;
  quantity: number;
  config: { weights: Record<string, number>; set_ids: string[] } | null;
  price: number;
  active: boolean;
  startsAt: string | null;
  endsAt: string | null;
  globalStock: number | null;
  perUserLimit: number | null;
  perUserPeriod: ShopPeriod | null;
  sortOrder: number;
};

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const text = (v: FormDataEntryValue | null | undefined) => String(v ?? "").trim();

function intOrNull(raw: string, label: string, min: number, max: number): Result<number | null> {
  if (raw === "") return { ok: true, value: null };
  const n = Number(raw.replace(",", "."));
  if (!Number.isInteger(n) || n < min || n > max) return { ok: false, error: `${label}: un número entero de ${min} a ${max}.` };
  return { ok: true, value: n };
}

// Colombia no tiene horario de verano: la hora del formulario se toma como UTC-5.
export function colombiaLocalToIso(local: string): string | null {
  const m = /^(\d{4}-\d{2}-\d{2})T(\d{2}:\d{2})$/.exec(local.trim());
  if (!m) return null;
  const date = new Date(`${m[1]}T${m[2]}:00-05:00`);
  return Number.isNaN(date.getTime()) ? null : date.toISOString();
}

// De un instante (ISO) a «aaaa-mm-ddThh:mm» en hora de Colombia (para el campo del formulario).
export function isoToColombiaLocal(iso: string | null): string {
  if (!iso) return "";
  const date = new Date(new Date(iso).getTime() - 5 * 3600 * 1000);
  return Number.isNaN(date.getTime()) ? "" : date.toISOString().slice(0, 16);
}

// Los pesos de la carta misteriosa: «comun, rara, epica» con su número. La base vuelve a revisar todo.
export function parseWeights(values: Record<string, string>): Result<Record<string, number>> {
  const weights: Record<string, number> = {};
  for (const rarity of ["comun", "rara", "epica", "legendaria"] as const) {
    const raw = (values[rarity] ?? "").trim();
    const n = raw === "" ? 0 : Number(raw.replace(",", "."));
    if (!Number.isFinite(n) || n < 0 || n > 100000) return { ok: false, error: "Los pesos van de 0 a 100000." };
    weights[rarity] = n;
  }
  if (Object.values(weights).every((n) => n === 0)) return { ok: false, error: "Al menos una rareza tiene que tener peso." };
  return { ok: true, value: weights };
}

export function parseShopItemForm(formData: FormData): Result<ShopItemInput> {
  const kind = text(formData.get("kind")) as ShopKind;
  if (!SHOP_KINDS.includes(kind)) return { ok: false, error: "Elige un tipo de artículo." };
  const idRaw = text(formData.get("id"));
  if (idRaw !== "" && !UUID.test(idRaw)) return { ok: false, error: "El artículo no es válido." };

  const title = text(formData.get("title"));
  if (title === "" || title.length > SHOP_LIMITS.title) return { ok: false, error: `El título es obligatorio (hasta ${SHOP_LIMITS.title} letras).` };
  const description = text(formData.get("description"));
  if (description.length > SHOP_LIMITS.description) return { ok: false, error: `La descripción puede tener hasta ${SHOP_LIMITS.description} letras.` };

  const price = Number(text(formData.get("price")).replace(",", "."));
  if (!Number.isInteger(price) || price < SHOP_LIMITS.price.min || price > SHOP_LIMITS.price.max) {
    return { ok: false, error: `El precio es un número entero de ${SHOP_LIMITS.price.min} en adelante.` };
  }

  const quantity = kind === "shield" || kind === "forge_item" ? Number(text(formData.get("quantity")) || "1") : 1;
  if (!Number.isInteger(quantity) || quantity < SHOP_LIMITS.quantity.min || quantity > SHOP_LIMITS.quantity.max) {
    return { ok: false, error: "La cantidad por compra tiene que ser un número entero de 1 en adelante." };
  }

  let refId: string | null = null;
  if (kind === "pack") {
    refId = text(formData.get("ref_id"));
    if (!UUID.test(refId)) return { ok: false, error: "Elige el tipo de sobre que se vende." };
  }
  if (kind === "forge_item") {
    refId = text(formData.get("forge_item_id"));
    if (!UUID.test(refId)) return { ok: false, error: "Elige el objeto de forja que se vende." };
  }

  let config: ShopItemInput["config"] = null;
  if (kind === "random_card") {
    const weights = parseWeights({
      comun: text(formData.get("w_comun")),
      rara: text(formData.get("w_rara")),
      epica: text(formData.get("w_epica")),
      legendaria: text(formData.get("w_legendaria")),
    });
    if (!weights.ok) return weights;
    const setIds = formData.getAll("set_ids").map((v) => String(v)).filter((v) => v !== "");
    if (setIds.some((v) => !UUID.test(v))) return { ok: false, error: "Alguna expansión no es válida." };
    config = { weights: weights.value, set_ids: setIds };
  }

  const stock = intOrNull(text(formData.get("global_stock")), "El stock", 0, SHOP_LIMITS.stock.max);
  if (!stock.ok) return stock;
  const limit = intOrNull(text(formData.get("per_user_limit")), "El límite por jugador", SHOP_LIMITS.limit.min, SHOP_LIMITS.limit.max);
  if (!limit.ok) return limit;
  const periodRaw = text(formData.get("per_user_period"));
  if (limit.value !== null && !SHOP_PERIODS.includes(periodRaw as ShopPeriod)) {
    return { ok: false, error: "Elige el período del límite por jugador." };
  }

  const startsRaw = text(formData.get("starts_at"));
  const endsRaw = text(formData.get("ends_at"));
  const startsAt = startsRaw === "" ? null : colombiaLocalToIso(startsRaw);
  const endsAt = endsRaw === "" ? null : colombiaLocalToIso(endsRaw);
  if ((startsRaw !== "" && !startsAt) || (endsRaw !== "" && !endsAt)) return { ok: false, error: "Alguna fecha no es válida." };
  if (startsAt && endsAt && new Date(endsAt) <= new Date(startsAt)) {
    return { ok: false, error: "La fecha de fin tiene que ser posterior a la de inicio." };
  }

  const sort = Number(text(formData.get("sort_order")) || "0");
  if (!Number.isInteger(sort) || sort < -100000 || sort > 100000) return { ok: false, error: "El orden es un número entero." };

  return {
    ok: true,
    value: {
      id: idRaw === "" ? null : idRaw,
      kind,
      title,
      description: description === "" ? null : description,
      refId,
      quantity,
      config,
      price,
      active: formData.get("active") === "on",
      startsAt,
      endsAt,
      globalStock: stock.value,
      perUserLimit: limit.value,
      perUserPeriod: limit.value === null ? null : (periodRaw as ShopPeriod),
      sortOrder: sort,
    },
  };
}

// Los textos de error de la base que se muestran al admin tal cual; el resto, uno genérico.
export function adminShopError(message: string | null | undefined): string {
  const t = message ?? "";
  const known = [
    "Disponible cuando existan las temporadas",
    "Disponible cuando existan los cosméticos.",
    "La legendaria del ciclo se crea desde su propia pestaña (llega después).",
    "Al menos una rareza de la carta misteriosa tiene que tener peso.",
    "Los pesos de la carta misteriosa tienen que ser números de 0 o más.",
    "Una de las expansiones elegidas no existe.",
    "Elige un tipo de sobre que exista.",
    "Elige un objeto de forja que exista.",
    "Ese objeto de forja está inactivo: actívalo antes de vender el artículo.",
    "Ese tipo de sobre está archivado.",
    "La cantidad por compra va de 1 a",
    "El stock no puede ser menor que lo ya vendido",
    "El límite por jugador necesita",
    "La fecha de fin tiene que ser posterior a la de inicio.",
    "El tipo de un artículo no se puede cambiar",
    "El precio tiene que ser",
    "El título es obligatorio",
  ];
  const hit = known.find((k) => t.includes(k));
  if (!hit) return "No se pudo guardar. Intenta de nuevo.";
  // Los mensajes que siguen con detalle (el máximo, lo ya vendido…) se devuelven completos.
  return t.replace(/^.*?(?=[A-ZÁÉÍÓÚ])/, "").trim() || hit;
}
