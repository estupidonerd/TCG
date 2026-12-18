// Reglas de los datos de una carta del catálogo. Una sola fuente para el servidor (createCard, updateCard
// y createCardFromRow) y para el cliente (la tabla de subida en masa), así no se contradicen. Pura: sin
// React, sin Next y sin Supabase.

import { slugify } from "../utils/slugify.ts";
import { CHAPTER_INFO_MAX_LENGTH, RARITIES, type Rarity } from "../supabase/types.ts";

export const SCREEN_MAX_BYTES = 8 * 1024 * 1024;
export const PRINT_MAX_BYTES = 25 * 1024 * 1024;
export const ALLOWED_IMAGE_MIME: readonly string[] = ["image/png", "image/jpeg", "image/webp"];

// Lo que el formulario (o una fila de la tabla) manda, tal cual lo manda un <form>: textos y números como
// texto, casillas como booleano.
export type CardFieldsInput = {
  name: string;
  slug: string;
  set_id: string;
  description: string;
  rarity: string;
  artist: string;
  is_active: boolean;
  is_fandom: boolean;
  released_at: string;
  sort_order: string;
  genre_id: string;
  trait_id: string;
  power: string;
  score: string;
  use_card_name_as_display: boolean;
  display_line_1: string;
  display_line_2: string;
  display_line_3: string;
  chapter_info: string;
  apply_art_template: boolean;
  name_shadow_intensity: string;
  name_font_size: string;
  name_line_height: string;
  variant_of: string;
  is_secret: boolean;
};

export type CardFieldKey =
  | "name"
  | "slug"
  | "set_id"
  | "rarity"
  | "sort_order"
  | "genre_id"
  | "trait_id"
  | "power"
  | "score"
  | "chapter_info"
  | "name_shadow_intensity"
  | "name_font_size"
  | "name_line_height";

export type CardFieldError = { field: CardFieldKey; message: string };

// Lo que se guarda en la tabla cards (sin id ni imágenes).
export type CardValues = {
  name: string;
  slug: string;
  set_id: string;
  description: string | null;
  rarity: Rarity;
  artist: string | null;
  is_active: boolean;
  is_fandom: boolean;
  released_at: string | null;
  sort_order: number;
  genre_id: string;
  trait_id: string;
  power: number;
  score: number | null;
  use_card_name_as_display: boolean;
  display_line_1: string | null;
  display_line_2: string | null;
  display_line_3: string | null;
  chapter_info: string | null;
  apply_art_template: boolean;
  name_shadow_intensity: number;
  name_font_size: number;
  name_line_height: number;
  variant_of: string | null;
  is_secret: boolean;
};

export type CardValidation =
  | { ok: true; values: CardValues; errors: [] }
  | { ok: false; errors: CardFieldError[] };

// Valida todos los campos y junta TODOS los errores, en el orden de siempre (el primero es el que lanzaba
// parseCardFields). Devuelve los valores listos para guardar cuando no hay ninguno.
export function validateCardFields(input: CardFieldsInput): CardValidation {
  const errors: CardFieldError[] = [];
  const add = (field: CardFieldKey, message: string) => errors.push({ field, message });

  const name = input.name.trim();
  const slugInput = input.slug.trim();
  const setId = input.set_id.trim();
  const rarity = input.rarity as Rarity;
  const genreId = input.genre_id.trim();
  const traitId = input.trait_id.trim();
  const chapterInfo = input.chapter_info.trim();

  // Orden vacío = 0, como siempre.
  const sortOrder = input.sort_order.trim() === "" ? 0 : Number(input.sort_order);
  // Poder es obligatorio: vacío ya no se toma como 0.
  const powerRaw = input.power.trim();
  const power = powerRaw === "" ? Number.NaN : Number(powerRaw);
  const nameShadowIntensity = Number(input.name_shadow_intensity);
  const nameFontSize = Number(input.name_font_size);
  const nameLineHeight = Number(input.name_line_height);

  const slug = slugify(slugInput || name);

  if (!name) add("name", "El nombre es obligatorio.");
  else if (!slug) add("slug", "El slug no puede quedar vacío: usa letras o números.");
  if (!setId) add("set_id", "Elige una expansión.");
  if (!RARITIES.includes(rarity)) add("rarity", "Rareza inválida.");
  if (!Number.isFinite(sortOrder)) add("sort_order", "El orden tiene que ser un número.");
  if (!genreId) add("genre_id", "Elige un Género.");
  if (!traitId) add("trait_id", "Elige un Rasgo.");
  if (!Number.isInteger(power) || power < 0 || power > 10) {
    add("power", "Poder tiene que ser un entero entre 0 y 10.");
  }

  // Puntaje es opcional -- a diferencia de Poder, no se exige. Si viene vacío queda null y el jugador ve "X".
  let score: number | null = null;
  const scoreRaw = input.score.trim();
  if (scoreRaw !== "") {
    const parsedScore = Number(scoreRaw);
    if (!Number.isFinite(parsedScore) || parsedScore < 0 || parsedScore > 10) {
      add("score", "Puntaje tiene que ser un número entre 0 y 10, o quedar vacío.");
    } else {
      score = parsedScore;
    }
  }

  if (chapterInfo.length > CHAPTER_INFO_MAX_LENGTH) {
    add("chapter_info", `El texto de capítulo no puede superar los ${CHAPTER_INFO_MAX_LENGTH} caracteres.`);
  }
  if (!Number.isFinite(nameShadowIntensity) || nameShadowIntensity < 0 || nameShadowIntensity > 100) {
    add("name_shadow_intensity", "La sombra del texto tiene que ser un número entre 0 y 100.");
  }
  if (!Number.isFinite(nameFontSize) || nameFontSize <= 0) {
    add("name_font_size", "El tamaño del nombre tiene que ser un número mayor que 0.");
  }
  if (!Number.isFinite(nameLineHeight) || nameLineHeight <= 0) {
    add("name_line_height", "El interlineado del nombre tiene que ser un número mayor que 0.");
  }

  if (errors.length > 0) return { ok: false, errors };

  return {
    ok: true,
    errors: [],
    values: {
      name,
      slug,
      set_id: setId,
      description: input.description.trim() || null,
      rarity,
      artist: input.artist.trim() || null,
      is_active: input.is_active,
      is_fandom: input.is_fandom,
      released_at: input.released_at.trim() || null,
      sort_order: sortOrder,
      genre_id: genreId,
      trait_id: traitId,
      power,
      score,
      use_card_name_as_display: input.use_card_name_as_display,
      display_line_1: input.display_line_1.trim() || null,
      display_line_2: input.display_line_2.trim() || null,
      display_line_3: input.display_line_3.trim() || null,
      chapter_info: chapterInfo || null,
      apply_art_template: input.apply_art_template,
      name_shadow_intensity: nameShadowIntensity,
      name_font_size: nameFontSize,
      name_line_height: nameLineHeight,
      variant_of: input.variant_of.trim() || null,
      is_secret: input.is_secret,
    },
  };
}

const text = (formData: FormData, key: string, fallback = "") => String(formData.get(key) ?? fallback);

// Lee el FormData que arma el formulario de una carta (o una fila de la tabla) con los mismos nombres de
// campo de siempre. Las casillas llegan como "on" solo si están marcadas.
export function cardInputFromFormData(formData: FormData): CardFieldsInput {
  return {
    name: text(formData, "name"),
    slug: text(formData, "slug"),
    set_id: text(formData, "set_id"),
    description: text(formData, "description"),
    rarity: text(formData, "rarity"),
    artist: text(formData, "artist"),
    is_active: formData.get("is_active") === "on",
    is_fandom: formData.get("is_fandom") === "on",
    released_at: text(formData, "released_at"),
    sort_order: text(formData, "sort_order", "0"),
    genre_id: text(formData, "genre_id"),
    trait_id: text(formData, "trait_id"),
    power: text(formData, "power"),
    score: text(formData, "score"),
    use_card_name_as_display: formData.get("use_card_name_as_display") === "on",
    display_line_1: text(formData, "display_line_1"),
    display_line_2: text(formData, "display_line_2"),
    display_line_3: text(formData, "display_line_3"),
    chapter_info: text(formData, "chapter_info"),
    apply_art_template: formData.get("apply_art_template") === "on",
    name_shadow_intensity: text(formData, "name_shadow_intensity", "50"),
    name_font_size: text(formData, "name_font_size", "10"),
    name_line_height: text(formData, "name_line_height", "110"),
    variant_of: text(formData, "variant_of"),
    // Carta secreta (2.19): solo se marca si el admin marca la casilla; nunca sola.
    is_secret: formData.get("is_secret") === "on",
  };
}

// Valida el FormData y lanza el primer error (mismos mensajes y mismo orden que antes).
export function parseCardFields(formData: FormData): CardValues {
  const result = validateCardFields(cardInputFromFormData(formData));
  if (!result.ok) throw new Error(result.errors[0].message);
  return result.values;
}
