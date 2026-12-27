// Filas de la subida en masa de cartas (/admin/coleccion/cartas/subida-masa): el modelo de una fila, su validación (con
// las mismas reglas de card-fields.ts), los slugs repetidos y las ayudas para llenar rápido. Puro: sin React ni
// Next, para poder probarlo con Node.

import {
  ALLOWED_IMAGE_MIME,
  SCREEN_MAX_BYTES,
  validateCardFields,
  type CardFieldKey,
  type CardFieldsInput,
} from "./card-fields.ts";
import { slugify } from "../utils/slugify.ts";
import type { BaseCardOption } from "../supabase/types.ts";

export const BULK_MAX_FILES = 50;
// Por encima de esto se avisa (no se bloquea): Vercel puede cortar una petición de más de 4,5 MB.
export const HEAVY_IMAGE_BYTES = 4 * 1024 * 1024;

export const HEAVY_IMAGE_WARNING =
  "Esta imagen pesa más de 4 MB: si la subida falla, prueba con una más liviana.";
export const UPLOAD_FAILED_MESSAGE =
  "La imagen pesa demasiado o se cortó la conexión. Prueba con una más liviana.";

export type BulkRow = {
  // Clave de React y número de fila que ve el admin (#n): no cambian al quitar otras filas.
  key: string;
  n: number;
  // Id de la carta, generado en el navegador: un reintento no la crea dos veces.
  cardId: string;
  file: File;
  name: string;
  slug: string;
  slugTouched: boolean;
  set_id: string;
  rarity: string;
  genre_id: string;
  trait_id: string;
  power: string;
  score: string;
  artist: string;
  released_at: string;
  sort_order: string;
  is_active: boolean;
  is_fandom: boolean;
  is_secret: boolean;
  is_variant: boolean;
  variant_of: string;
  description: string;
  chapter_info: string;
  use_card_name_as_display: boolean;
  display_line_1: string;
  display_line_2: string;
  display_line_3: string;
  apply_art_template: boolean;
  name_shadow_intensity: string;
  name_font_size: string;
  name_line_height: string;
  // Error que dejó el último intento de guardar (del servidor); se borra al editar la fila.
  error: string | null;
};

// Valores iniciales de una fila nueva: los del formulario, salvo expansión, rareza, género, rasgo y poder, que
// arrancan vacíos para no colar un valor por descuido.
export function newRow(init: { key: string; n: number; cardId: string; file: File }): BulkRow {
  return {
    ...init,
    name: "",
    slug: "",
    slugTouched: false,
    set_id: "",
    rarity: "",
    genre_id: "",
    trait_id: "",
    power: "",
    score: "",
    artist: "",
    released_at: "",
    sort_order: "0",
    is_active: true,
    is_fandom: false,
    is_secret: false,
    is_variant: false,
    variant_of: "",
    description: "",
    chapter_info: "",
    use_card_name_as_display: true,
    display_line_1: "",
    display_line_2: "",
    display_line_3: "",
    apply_art_template: true,
    name_shadow_intensity: "50",
    name_font_size: "10",
    name_line_height: "110",
    error: null,
  };
}

export function rowToInput(row: BulkRow): CardFieldsInput {
  return {
    name: row.name,
    slug: row.slug,
    set_id: row.set_id,
    description: row.description,
    rarity: row.rarity,
    artist: row.artist,
    is_active: row.is_active,
    is_fandom: row.is_fandom,
    released_at: row.released_at,
    sort_order: row.sort_order,
    genre_id: row.genre_id,
    trait_id: row.trait_id,
    power: row.power,
    score: row.score,
    use_card_name_as_display: row.use_card_name_as_display,
    display_line_1: row.display_line_1,
    display_line_2: row.display_line_2,
    display_line_3: row.display_line_3,
    chapter_info: row.chapter_info,
    apply_art_template: row.apply_art_template,
    name_shadow_intensity: row.name_shadow_intensity,
    name_font_size: row.name_font_size,
    name_line_height: row.name_line_height,
    variant_of: row.is_variant ? row.variant_of : "",
    is_secret: row.is_secret,
  };
}

// El FormData de una fila, con los MISMOS nombres de campo que arma el formulario de una carta (las casillas
// como "on" solo si están marcadas): así el servidor la valida con parseCardFields, igual que al formulario.
// No lleva archivo de impresión.
export function rowToFormData(row: BulkRow): FormData {
  const input = rowToInput(row);
  const fd = new FormData();
  const checkboxes = new Set(["is_active", "is_fandom", "use_card_name_as_display", "apply_art_template", "is_secret"]);
  for (const [key, value] of Object.entries(input)) {
    if (checkboxes.has(key)) {
      if (value === true) fd.set(key, "on");
    } else {
      fd.set(key, String(value));
    }
  }
  fd.set("card_id", row.cardId);
  fd.set("image_front", row.file);
  return fd;
}

export type RowField = CardFieldKey | "image" | "variant_of";
export type RowErrors = Partial<Record<RowField, string>>;

// Errores de una fila, por campo: los de card-fields.ts, más los de la imagen y de la variante sin carta base.
export function validateRow(row: BulkRow): RowErrors {
  const errors: RowErrors = {};
  const result = validateCardFields(rowToInput(row));
  for (const { field, message } of result.errors) {
    if (!(field in errors)) errors[field] = message;
  }
  if (row.is_variant && !row.variant_of) {
    errors.variant_of = "Elige la carta base de la variante.";
  }
  if (!ALLOWED_IMAGE_MIME.includes(row.file.type)) {
    errors.image = `Formato de imagen no soportado: ${row.file.type || "desconocido"}.`;
  } else if (row.file.size > SCREEN_MAX_BYTES) {
    errors.image = `La imagen supera el tamaño máximo permitido (${Math.round(SCREEN_MAX_BYTES / 1024 / 1024)}MB).`;
  }
  return errors;
}

// El slug que se guardaría: el escrito, o el del nombre.
export function effectiveSlug(row: Pick<BulkRow, "slug" | "name">): string {
  return slugify(row.slug.trim() || row.name.trim());
}

// Slugs repetidos: dentro de la tanda (marca todas las filas del grupo) y contra los que ya existen en el
// catálogo. Devuelve el mensaje por clave de fila. Las filas sin slug no se marcan acá (ya fallan por nombre).
export function findSlugProblems(
  rows: Pick<BulkRow, "key" | "n" | "slug" | "name">[],
  existingSlugs: ReadonlySet<string>,
): Map<string, string> {
  const groups = new Map<string, number[]>();
  for (const row of rows) {
    const slug = effectiveSlug(row);
    if (!slug) continue;
    groups.set(slug, [...(groups.get(slug) ?? []), row.n]);
  }
  const problems = new Map<string, string>();
  for (const row of rows) {
    const slug = effectiveSlug(row);
    if (!slug) continue;
    const group = groups.get(slug) ?? [];
    if (group.length > 1) {
      problems.set(row.key, `Slug repetido en la tanda (filas ${group.join(", ")}).`);
    } else if (existingSlugs.has(slug)) {
      problems.set(row.key, "Ese slug ya existe en el catálogo.");
    }
  }
  return problems;
}

// Sugerencia de slug para una variante: <nombre>-variante, y -variante-2, -variante-3… si ya está tomado.
export function suggestVariantSlug(name: string, taken: ReadonlySet<string>): string {
  const base = `${slugify(name)}-variante`;
  if (base === "-variante") return "";
  if (!taken.has(base)) return base;
  for (let i = 2; ; i += 1) {
    const candidate = `${base}-${i}`;
    if (!taken.has(candidate)) return candidate;
  }
}

// Prellena la fila con los datos de la carta base, como lo hace el formulario de una carta: nombre, descripción,
// capítulo, género, rasgo, poder, puntaje, expansión, orden y fecha. Rareza e imagen no se tocan. Si el slug no se
// escribió a mano, sugiere <nombre>-variante (el nombre igual al de la base daría el mismo slug).
export function applyBaseCard(
  row: BulkRow,
  base: BaseCardOption,
  taken: ReadonlySet<string>,
): BulkRow {
  const next: BulkRow = {
    ...row,
    variant_of: base.id,
    error: null,
    name: base.name,
    description: base.description ?? "",
    chapter_info: base.chapter_info ?? "",
    genre_id: base.genre_id ?? "",
    trait_id: base.trait_id ?? "",
    power: base.power != null ? String(base.power) : "",
    score: base.score != null ? String(base.score) : "",
    set_id: base.set_id,
    sort_order: String(base.sort_order),
    released_at: base.released_at?.slice(0, 10) ?? "",
  };
  if (!next.slugTouched) next.slug = suggestVariantSlug(base.name, taken);
  return next;
}

export type ApplyAllField =
  | "set_id"
  | "rarity"
  | "genre_id"
  | "trait_id"
  | "power"
  | "score"
  | "artist"
  | "released_at"
  | "is_active"
  | "is_fandom"
  | "is_secret";

// "Aplicar a todas": pone el mismo valor en una columna de todas las filas.
export function applyToAll<K extends ApplyAllField>(rows: BulkRow[], field: K, value: BulkRow[K]): BulkRow[] {
  return rows.map((row) => ({ ...row, [field]: value, error: null }));
}

// "Numerar desde N": orden N, N+1, N+2… en el orden de las filas.
export function numberFrom(rows: BulkRow[], start: number): BulkRow[] {
  return rows.map((row, index) => ({ ...row, sort_order: String(start + index), error: null }));
}

// "Copiar de la fila anterior": todo menos imagen, nombre, slug e id. Si la anterior es variante, también copia su
// carta base, pero sin volver a prellenar el nombre.
export function copyFromPrevious(rows: BulkRow[], index: number): BulkRow[] {
  if (index <= 0 || index >= rows.length) return rows;
  const prev = rows[index - 1];
  const current = rows[index];
  const next: BulkRow = {
    ...prev,
    key: current.key,
    n: current.n,
    cardId: current.cardId,
    file: current.file,
    name: current.name,
    slug: current.slug,
    slugTouched: current.slugTouched,
    error: null,
  };
  return rows.map((row, i) => (i === index ? next : row));
}

const collator = new Intl.Collator("es", { numeric: true, sensitivity: "base" });

// Orden natural por nombre de archivo ("carta 2" antes que "carta 10").
export function sortFilesNatural<T extends { name: string }>(files: readonly T[]): T[] {
  return [...files].sort((a, b) => collator.compare(a.name, b.name));
}

export type FileSelection = {
  accepted: File[];
  // Archivos que no son PNG, JPEG ni WebP.
  wrongType: string[];
  // Cuántos sobraron por pasar de BULK_MAX_FILES.
  overflow: number;
};

// Qué archivos entran: solo los formatos admitidos, en orden natural por nombre, hasta completar BULK_MAX_FILES entre
// las filas que ya hay y las nuevas (se conservan las primeras).
export function selectFiles(files: readonly File[], currentCount: number): FileSelection {
  const wrongType = files.filter((f) => !ALLOWED_IMAGE_MIME.includes(f.type)).map((f) => f.name);
  const valid = sortFilesNatural(files.filter((f) => ALLOWED_IMAGE_MIME.includes(f.type)));
  const room = Math.max(0, BULK_MAX_FILES - currentCount);
  return { accepted: valid.slice(0, room), wrongType, overflow: Math.max(0, valid.length - room) };
}
