// Skins y dorsos en el admin: lo que comparten la pantalla y sus acciones (lectura de lo que llega del formulario, qué
// archivos quedan y mensajes). Todo puro para poder probarlo.
import { cosmeticFilesError } from "./validate.ts";
import type { CosmeticKind } from "./types.ts";

export const COSMETIC_LIMITS = {
  name: 80,
  description: 300,
  price: { min: 1, max: 100000000 },
  stock: { max: 1000000 },
  limit: { min: 1, max: 1000 },
} as const;

export const COSMETIC_PERIODS = ["day", "week", "cycle", "forever"] as const;
export type CosmeticPeriod = (typeof COSMETIC_PERIODS)[number];

type Result<T> = { ok: true; value: T } | { ok: false; error: string };

export type CosmeticInput = {
  id: string | null;
  kind: CosmeticKind;
  name: string;
  description: string | null;
  active: boolean;
  // Vacío = solo premio (sin artículo en la tienda).
  price: number | null;
  globalStock: number | null;
  perUserLimit: number | null;
  perUserPeriod: CosmeticPeriod | null;
};

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export const isUuid = (v: unknown): v is string => typeof v === "string" && UUID.test(v);
const text = (v: FormDataEntryValue | null | undefined) => String(v ?? "").trim();

function intOrNull(raw: string, label: string, min: number, max: number): Result<number | null> {
  if (raw === "") return { ok: true, value: null };
  const n = Number(raw.replace(",", "."));
  if (!Number.isInteger(n) || n < min || n > max) return { ok: false, error: `${label}: un número entero de ${min} a ${max}.` };
  return { ok: true, value: n };
}

export function parseCosmeticForm(formData: FormData): Result<CosmeticInput> {
  const idRaw = text(formData.get("id"));
  if (idRaw !== "" && !isUuid(idRaw)) return { ok: false, error: "El cosmético no es válido." };
  const kind = text(formData.get("kind"));
  if (kind !== "skin" && kind !== "back") return { ok: false, error: "El tipo tiene que ser skin o dorso." };
  const name = text(formData.get("name"));
  if (name.length < 1 || name.length > COSMETIC_LIMITS.name) {
    return { ok: false, error: `El nombre es obligatorio y puede tener hasta ${COSMETIC_LIMITS.name} letras.` };
  }
  const description = text(formData.get("description"));
  if (description.length > COSMETIC_LIMITS.description) {
    return { ok: false, error: `La descripción puede tener hasta ${COSMETIC_LIMITS.description} letras.` };
  }
  const price = intOrNull(text(formData.get("price")), "El precio", COSMETIC_LIMITS.price.min, COSMETIC_LIMITS.price.max);
  if (!price.ok) return price;
  const stock = intOrNull(text(formData.get("global_stock")), "El stock", 0, COSMETIC_LIMITS.stock.max);
  if (!stock.ok) return stock;
  const limit = intOrNull(text(formData.get("per_user_limit")), "El límite por jugador", COSMETIC_LIMITS.limit.min, COSMETIC_LIMITS.limit.max);
  if (!limit.ok) return limit;
  const periodRaw = text(formData.get("per_user_period"));
  if (periodRaw !== "" && !(COSMETIC_PERIODS as readonly string[]).includes(periodRaw)) {
    return { ok: false, error: "El período del límite no es válido." };
  }
  return {
    ok: true,
    value: {
      id: idRaw === "" ? null : idRaw,
      kind,
      name,
      description: description === "" ? null : description,
      active: formData.get("active") === "on",
      price: price.value,
      globalStock: stock.value,
      perUserLimit: limit.value,
      perUserPeriod: limit.value === null ? null : ((periodRaw || "forever") as CosmeticPeriod),
    },
  };
}

// Los archivos que quedan: uno nuevo reemplaza al anterior, «quitar» lo borra y, sin ninguna de las dos cosas, se
// conserva el que ya estaba.
export type FileChange = { newUrl: string | null; remove: boolean };

export function finalUrl(oldUrl: string | null, change: FileChange): string | null {
  if (change.newUrl) return change.newUrl;
  return change.remove ? null : oldUrl;
}

// Los archivos viejos que ya no se usan tras el cambio (para borrarlos del almacén, si nadie más los usa).
export function replacedUrls(olds: (string | null)[], finals: (string | null)[]): string[] {
  const keep = new Set(finals.filter((u): u is string => !!u));
  return olds.filter((u): u is string => !!u && !keep.has(u));
}

// ¿Quedan los archivos que pide el tipo? (una skin, al menos el cover o el mat; un dorso, su archivo)
export function filesLeftError(kind: CosmeticKind, urls: { cover: string | null; mat: string | null; back: string | null }): string | null {
  return cosmeticFilesError(kind, { cover: !!urls.cover, mat: !!urls.mat, back: !!urls.back });
}

// Los mensajes de la base que se muestran tal cual al admin.
const KNOWN = [
  "El tipo tiene que ser skin o dorso.",
  "El nombre es obligatorio y puede tener hasta 80 letras.",
  "La descripción puede tener hasta 300 letras.",
  "Una de las direcciones de archivo no es válida",
  "Una skin necesita al menos el cover o el mat.",
  "Una skin no lleva dorso.",
  "Un dorso necesita su archivo.",
  "Un dorso no lleva cover ni mat.",
  "El precio tiene que ser de 1 moneda o más.",
  "El stock no puede ser negativo.",
  "El stock no puede ser menor que lo ya vendido",
  "Disponible cuando existan las temporadas",
  "El límite por jugador tiene que ser de 1 o más.",
  "El tipo de un cosmético no se puede cambiar: crea uno nuevo.",
  "Ese cosmético no existe.",
  "Ese jugador no existe.",
  "Ese cosmético no es una skin.",
  "Ese cosmético no es un dorso.",
  "Este ciclo ya tiene compras: no se puede cambiar el extra.",
  "Esa no es la legendaria de un ciclo.",
];

export function adminCosmeticError(message: string | null | undefined): string {
  const text = message ?? "";
  const known = KNOWN.find((k) => text.includes(k));
  if (known) return text;
  return text ? `No se pudo guardar: ${text}` : "No se pudo guardar. Intenta de nuevo.";
}

// El texto de la confirmación de borrar: dice cuántos jugadores lo tienen y qué pasa con su artículo.
export function deleteConfirmText(name: string, owners: number, itemHasPurchases: boolean): string {
  const who =
    owners === 0
      ? "Nadie lo tiene todavía."
      : owners === 1
        ? "Lo tiene 1 jugador y se le quitará."
        : `Lo tienen ${owners} jugadores y se les quitará.`;
  const shop = itemHasPurchases
    ? " Su artículo de la tienda ya tiene compras: se queda apagado para conservar el historial."
    : "";
  return `Vas a borrar «${name}». ${who}${shop} Esta acción no se puede deshacer.`;
}

// Los extras de una legendaria se ELIGEN entre los cosméticos creados. Cómo se ve cada opción en el selector y el aviso al
// elegir uno apagado (no se entrega mientras siga apagado).
export function extraOptionLabel(c: { name: string; active: boolean; item: { price: number } | null }): string {
  const parts = [c.name];
  if (!c.active) parts.push("apagado");
  if (c.item) parts.push("en venta");
  return parts.length === 1 ? parts[0] : `${parts[0]} (${parts.slice(1).join(", ")})`;
}

export function extraChoiceWarning(c: { name: string; active: boolean } | null | undefined): string | null {
  if (!c || c.active) return null;
  return `«${c.name}» está apagado: no se entregará al comprar mientras siga apagado. Enciéndelo en «Skins y dorsos».`;
}
