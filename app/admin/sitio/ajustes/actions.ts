"use server";

import { ADMIN } from "@/lib/admin/routes";
import { randomUUID } from "node:crypto";
import { revalidatePath } from "next/cache";
import { requireAdmin } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { parseGenreFrame, type GenreFrameUpdate } from "@/lib/cards/frame-admin";
import { parseCoord } from "@/lib/cards/template";
import { indexSetFrames } from "@/lib/cards/frame";
import { parseDrawWeights } from "@/lib/packs/draw-weights";
import { colombiaLocalToIso } from "@/lib/shop/admin";
import { guidePdfError, guidePdfSizeError } from "@/lib/help/pdf";
import type { Genre, Trait } from "@/lib/supabase/types";
import { SAMPLE_CARD_COLUMNS, toSampleCard, type TemplateSampleCard } from "@/lib/admin/sample-cards";

const SCREEN_MAX_BYTES = 8 * 1024 * 1024;
const PRINT_MAX_BYTES = 25 * 1024 * 1024;
const ALLOWED_MIME = new Set(["image/png", "image/jpeg", "image/webp"]);
const HEX_PATTERN = /^#[0-9a-fA-F]{6}$/;

function extFromMime(mime: string) {
  if (mime === "image/png") return "png";
  if (mime === "image/webp") return "webp";
  return "jpg";
}

async function uploadIfPresent(
  admin: ReturnType<typeof createAdminClient>,
  bucket: "card-images" | "card-print",
  path: string,
  file: FormDataEntryValue | null,
  maxBytes: number,
): Promise<string | null | undefined> {
  if (!(file instanceof File) || file.size === 0) return undefined;

  if (!ALLOWED_MIME.has(file.type)) {
    throw new Error(`Formato de imagen no soportado: ${file.type || "desconocido"}.`);
  }
  if (file.size > maxBytes) {
    throw new Error(
      `La imagen supera el tamaño máximo permitido (${Math.round(maxBytes / 1024 / 1024)}MB).`,
    );
  }

  const fullPath = `${path}.${extFromMime(file.type)}`;
  const { error } = await admin.storage.from(bucket).upload(fullPath, file, {
    upsert: true,
    contentType: file.type,
  });
  if (error) throw new Error(`Error subiendo imagen: ${error.message}`);

  if (bucket === "card-images") {
    // El path es siempre el mismo (upsert a propósito, para no acumular
    // archivos huérfanos) -- sin esto, el navegador (o un CDN de por medio)
    // sigue sirviendo la imagen vieja desde caché porque la URL no cambió,
    // aunque el archivo en Storage ya se haya reemplazado.
    const publicUrl = admin.storage.from(bucket).getPublicUrl(fullPath).data.publicUrl;
    return `${publicUrl}?v=${Date.now()}`;
  }
  return fullPath;
}

// Dorso único para todo el juego: siempre pisa el mismo path (upsert),
// nunca se crea un archivo nuevo por carta.
export async function updateGameSettings(formData: FormData) {
  await requireAdmin();
  const admin = createAdminClient();

  const [screenUrl, printPath, postalBackPath, packImageUrl] = await Promise.all([
    uploadIfPresent(
      admin,
      "card-images",
      "game-settings/card-back-screen",
      formData.get("card_back_screen"),
      SCREEN_MAX_BYTES,
    ),
    uploadIfPresent(
      admin,
      "card-print",
      "game-settings/card-back-print",
      formData.get("card_back_print"),
      PRINT_MAX_BYTES,
    ),
    uploadIfPresent(
      admin,
      "card-print",
      "game-settings/postal-back-print",
      formData.get("postal_back_print"),
      PRINT_MAX_BYTES,
    ),
    uploadIfPresent(
      admin,
      "card-images",
      "game-settings/pack-image",
      formData.get("pack_image"),
      SCREEN_MAX_BYTES,
    ),
  ]);

  const update: Record<string, unknown> = {};
  if (screenUrl !== undefined) update.card_back_screen_url = screenUrl;
  if (printPath !== undefined) update.card_back_print_url = printPath;
  if (postalBackPath !== undefined) update.postal_back_print_url = postalBackPath;
  if (packImageUrl !== undefined) update.pack_image_url = packImageUrl;

  if (Object.keys(update).length === 0) {
    throw new Error("Elige al menos una imagen para actualizar.");
  }

  const { error } = await admin.from("game_settings").update(update).eq("id", true);
  if (error) throw new Error(error.message);

  revalidatePath(ADMIN.ajustes);
}

function parseHex(raw: FormDataEntryValue | null, label: string): string | null {
  const value = String(raw ?? "").trim();
  if (!value) return null;
  if (!HEX_PATTERN.test(value)) {
    throw new Error(`${label}: el color tiene que tener el formato #rrggbb.`);
  }
  return value;
}

// Catálogo cerrado (10 filas): se editan todas juntas en un solo submit,
// cada una con su propio ícono (opcional, sube solo si vino un archivo
// nuevo) y su color_hex.
export async function updateGenres(formData: FormData) {
  await requireAdmin();
  const admin = createAdminClient();

  const { data: genres, error: fetchError } = await admin
    .from("genres")
    .select("id, name");
  if (fetchError) throw new Error(fetchError.message);

  // Se valida el marco de todos antes de escribir ninguno.
  const frames = new Map<string, GenreFrameUpdate>();
  for (const genre of genres ?? []) {
    const parsed = parseGenreFrame(formData, genre.id as string, genre.name as string);
    if (!parsed.ok) throw new Error(parsed.error);
    frames.set(genre.id as string, parsed.value);
  }

  await Promise.all(
    (genres ?? []).map(async (genre) => {
      const id = genre.id as string;
      const color_hex = parseHex(formData.get(`color_${id}`), genre.name as string);
      const iconUrl = await uploadIfPresent(
        admin,
        "card-images",
        `game-settings/genre-icons/${id}`,
        formData.get(`icon_${id}`),
        SCREEN_MAX_BYTES,
      );

      const update: Record<string, unknown> = { color_hex, ...frames.get(id) };
      if (iconUrl !== undefined) update.icon_url = iconUrl;

      const { error } = await admin.from("genres").update(update).eq("id", id);
      if (error) throw new Error(error.message);
    }),
  );

  revalidatePath(ADMIN.diseno);
  revalidatePath(ADMIN.cartas);
  revalidatePath("/coleccion");
}

// Catálogo cerrado (5 filas): mismo patrón que updateGenres.
export async function updateTraits(formData: FormData) {
  await requireAdmin();
  const admin = createAdminClient();

  const { data: traits, error: fetchError } = await admin
    .from("traits")
    .select("id, name");
  if (fetchError) throw new Error(fetchError.message);

  await Promise.all(
    (traits ?? []).map(async (trait) => {
      const id = trait.id as string;
      const iconUrl = await uploadIfPresent(
        admin,
        "card-images",
        `game-settings/trait-icons/${id}`,
        formData.get(`icon_${id}`),
        SCREEN_MAX_BYTES,
      );

      // Los Rasgos ya no tienen color propio -- sus íconos se recolorean
      // con el color del Género de cada carta, así que acá solo se
      // actualiza el ícono.
      if (iconUrl === undefined) return;

      const { error } = await admin.from("traits").update({ icon_url: iconUrl }).eq("id", id);
      if (error) throw new Error(error.message);
    }),
  );

  revalidatePath(ADMIN.diseno);
  revalidatePath(ADMIN.cartas);
  revalidatePath("/coleccion");
}

function parsePercent(formData: FormData, name: string): number {
  const value = Number(formData.get(name));
  if (!Number.isFinite(value)) throw new Error(`${name}: tiene que ser un número.`);
  return value;
}

const FONT_MAX_BYTES = 5 * 1024 * 1024;
const ALLOWED_FONT_EXT = new Set(["woff2", "woff", "ttf", "otf"]);

// La fuente del nombre la sube el admin (no un asset estático del
// proyecto): así un cambio de fuente se aplica a todo el juego sin tocar
// código. Se valida por extensión, no por MIME -- los navegadores/SO
// reportan tipos MIME de fuentes de forma inconsistente (muchos mandan
// application/octet-stream).
async function uploadFontIfPresent(
  admin: ReturnType<typeof createAdminClient>,
  path: string,
  file: FormDataEntryValue | null,
): Promise<string | null | undefined> {
  if (!(file instanceof File) || file.size === 0) return undefined;

  const ext = file.name.split(".").pop()?.toLowerCase() ?? "";
  if (!ALLOWED_FONT_EXT.has(ext)) {
    throw new Error(
      `Formato de fuente no soportado: .${ext || "desconocido"}. Usa woff2, woff, ttf u otf.`,
    );
  }
  if (file.size > FONT_MAX_BYTES) {
    throw new Error(
      `La fuente supera el tamaño máximo permitido (${Math.round(FONT_MAX_BYTES / 1024 / 1024)}MB).`,
    );
  }

  const fullPath = `${path}.${ext}`;
  const { error } = await admin.storage.from("card-images").upload(fullPath, file, {
    upsert: true,
    contentType: file.type || "application/octet-stream",
  });
  if (error) throw new Error(`Error subiendo fuente: ${error.message}`);

  const publicUrl = admin.storage.from("card-images").getPublicUrl(fullPath).data.publicUrl;
  return `${publicUrl}?v=${Date.now()}`;
}

// Centro de un elemento de la carta: x e y de -100 a 100 (0,0 = centro de la carta).
function readCenter(formData: FormData, key: string, label: string) {
  return {
    x: parseCoord(formData.get(`${key}_x`), `${label} (X)`),
    y: parseCoord(formData.get(`${key}_y`), `${label} (Y)`),
  };
}

// Plantilla general de composición del arte de carta -- todo en porcentaje
// relativo al tamaño de la carta, nunca píxeles fijos. El marco y la fuente
// son opcionales (suben solo si vino un archivo nuevo, upsert sobre el
// mismo path).
export async function updateCardTemplate(formData: FormData) {
  await requireAdmin();
  const admin = createAdminClient();

  // Se validan las posiciones ANTES de subir nada: si una está mal, no queda un marco o una fuente
  // subidos sin que se guarde la plantilla.
  const posiciones = {
    icono_genero: readCenter(formData, "icono_genero", "Ícono de Género"),
    icono_rasgo: readCenter(formData, "icono_rasgo", "Ícono de Rasgo"),
    poder: readCenter(formData, "poder", "Poder"),
    score: readCenter(formData, "score", "Puntaje"),
  };

  const [marcoUrl, fontUrl] = await Promise.all([
    uploadIfPresent(
      admin,
      "card-images",
      "game-settings/card-template-marco",
      formData.get("marco"),
      SCREEN_MAX_BYTES,
    ),
    uploadFontIfPresent(admin, "game-settings/card-name-font", formData.get("card_name_font")),
  ]);

  const { data: current, error: fetchError } = await admin
    .from("game_settings")
    .select("card_template")
    .eq("id", true)
    .single();
  if (fetchError) throw new Error(fetchError.message);

  const cardTemplate = {
    marco_url: marcoUrl !== undefined ? marcoUrl : ((current?.card_template as { marco_url: string | null } | null)?.marco_url ?? null),
    zona_nombre: {
      x: parsePercent(formData, "zona_nombre_x"),
      y: parsePercent(formData, "zona_nombre_y"),
      ancho: parsePercent(formData, "zona_nombre_ancho"),
      alto: parsePercent(formData, "zona_nombre_alto"),
      angulo: parsePercent(formData, "zona_nombre_angulo"),
    },
    "tamaño_iconos": parsePercent(formData, "tamano_iconos"),
    "tamaño_poder": parsePercent(formData, "tamano_poder"),
    "tamaño_score": parsePercent(formData, "tamano_score"),
    "altura_poder_score": parsePercent(formData, "altura_poder_score"),
    ...posiciones,
    credito: {
      offset_y: parsePercent(formData, "credito_offset_y"),
      "tamaño": parsePercent(formData, "credito_tamano"),
    },
  };

  const update: Record<string, unknown> = { card_template: cardTemplate };
  if (fontUrl !== undefined) update.card_name_font_url = fontUrl;

  const { error } = await admin.from("game_settings").update(update).eq("id", true);
  if (error) throw new Error(error.message);

  revalidatePath(ADMIN.diseno);
  revalidatePath(ADMIN.cartas);
  revalidatePath("/coleccion");
  revalidatePath("/imprimir");
  revalidatePath("/", "layout");
}

// Límite de mazos que un jugador puede crear (game_settings.max_decks_per_user).
// save_deck lo aplica en el servidor; quien ya tenga más mazos los conserva.
// Devuelve el error en vez de lanzarlo para que el mensaje llegue tal cual
// a la pantalla también en producción.
export async function updateMaxDecks(value: number): Promise<{ error: string } | { ok: true }> {
  await requireAdmin();
  if (!Number.isInteger(value) || value < 1 || value > 1000) {
    return { error: "El máximo de mazos tiene que ser un número entero entre 1 y 1000." };
  }
  const admin = createAdminClient();
  const { error } = await admin.from("game_settings").update({ max_decks_per_user: value }).eq("id", true);
  if (error) return { error: "No se pudo guardar el máximo de mazos. Intenta de nuevo." };
  revalidatePath(ADMIN.ajustes);
  revalidatePath("/mazos");
  return { ok: true };
}

// Pesos del sorteo de sobres dentro de cada rareza (game_settings.variant_draw_weight y weekly_featured_multiplier).
// Los lee open_pack_for_user al abrir cada sobre: el cambio vale para los sobres que se abran desde ahora.
// No cambia las probabilidades entre rarezas. Devuelve el error en vez de lanzarlo para que el mensaje llegue tal
// cual a la pantalla también en producción.
export async function updatePackDrawWeights(
  variantRaw: string,
  weeklyRaw: string,
): Promise<{ error: string } | { ok: true }> {
  await requireAdmin();
  const parsed = parseDrawWeights(variantRaw, weeklyRaw);
  if (!parsed.ok) return { error: parsed.error };
  const admin = createAdminClient();
  const { error } = await admin
    .from("game_settings")
    .update({ variant_draw_weight: parsed.weights.variant, weekly_featured_multiplier: parsed.weights.weekly })
    .eq("id", true);
  if (error) return { error: "No se pudieron guardar los pesos del sorteo. Intenta de nuevo." };
  revalidatePath(ADMIN.ajustes);
  return { ok: true };
}

// Carga la carta de ejemplo que el admin elige en el buscador de Diseño. Devuelve el error como dato (no lo lanza)
// para que el mensaje llegue tal cual a la pantalla también en producción.
export async function loadSampleCard(
  id: string,
): Promise<{ card: TemplateSampleCard } | { error: string }> {
  try {
    await requireAdmin();
    if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id)) {
      return { error: "Esa carta no existe." };
    }
    const admin = createAdminClient();
    const [{ data: card }, { data: genres }, { data: traits }, { data: sets }] = await Promise.all([
      admin.from("cards").select(SAMPLE_CARD_COLUMNS).eq("id", id).maybeSingle(),
      admin.from("genres").select("*"),
      admin.from("traits").select("id, slug, name, sort_order, ability_name, ability_text, color_hex, icon_url"),
      admin.from("card_sets").select("*"),
    ]);
    if (!card) return { error: "Esa carta no existe." };
    const genresById = new Map(((genres ?? []) as Genre[]).map((g) => [g.id, g]));
    const traitsById = new Map(((traits ?? []) as Trait[]).map((t) => [t.id, t]));
    return {
      card: toSampleCard(card as unknown as Record<string, unknown>, genresById, traitsById, indexSetFrames(sets)),
    };
  } catch (err) {
    return { error: err instanceof Error ? err.message : "No se pudo cargar la carta." };
  }
}

// Desde cuándo cuentan las medallas de historial (game_settings.medals_count_since). Vacío: cuenta todo.
export async function updateMedalsCountSince(local: string): Promise<{ ok: true } | { error: string }> {
  await requireAdmin();
  const text = String(local).trim();
  const since = text === "" ? null : colombiaLocalToIso(text);
  if (text !== "" && since === null) return { error: "Elige una fecha y hora válidas." };
  const admin = createAdminClient();
  const { error } = await admin.from("game_settings").update({ medals_count_since: since }).eq("id", true);
  if (error) return { error: "No se pudo guardar la fecha. Intenta de nuevo." };
  revalidatePath(ADMIN.ajustes);
  return { ok: true };
}

// ---------------------------------------------------------------- Ayuda (2.17): correo de contacto y PDF de la guía

type HelpResult = { ok: true } | { error: string };

const GUIDE_FOLDER = "guide";
const EMAIL_PATTERN = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

function refreshHelp() {
  revalidatePath(ADMIN.ajustes);
  revalidatePath("/ayuda");
}

export async function updateContactEmail(value: string): Promise<HelpResult> {
  await requireAdmin();
  const email = String(value).trim();
  if (email !== "" && (email.length > 200 || !EMAIL_PATTERN.test(email))) return { error: "Escribe un correo válido." };
  const admin = createAdminClient();
  const { error } = await admin.from("game_settings").update({ contact_email: email === "" ? null : email }).eq("id", true);
  if (error) return { error: "No se pudo guardar el correo. Intenta de nuevo." };
  refreshHelp();
  return { ok: true };
}

// Guarda la dirección nueva (o ninguna) y borra el archivo anterior, para que no quede publicado.
async function setGuidePdf(admin: ReturnType<typeof createAdminClient>, url: string | null): Promise<HelpResult> {
  const { data: before, error: readError } = await admin.from("game_settings").select("guide_pdf_url").eq("id", true).maybeSingle();
  if (readError) return { error: "No se pudo guardar. Intenta de nuevo." };
  const oldUrl = (before as { guide_pdf_url: string | null } | null)?.guide_pdf_url ?? null;
  const { error } = await admin.from("game_settings").update({ guide_pdf_url: url }).eq("id", true);
  if (error) return { error: "No se pudo guardar. Intenta de nuevo." };
  const old = oldUrl?.match(/\/card-images\/guide\/([0-9a-f-]{36}\.pdf)$/)?.[1];
  if (old && oldUrl !== url) await admin.storage.from("card-images").remove([`${GUIDE_FOLDER}/${old}`]);
  refreshHelp();
  return { ok: true };
}

export async function uploadGuidePdf(formData: FormData): Promise<HelpResult> {
  await requireAdmin();
  const file = formData.get("guide_pdf");
  if (!(file instanceof File) || file.size === 0) return { error: "Elige un archivo PDF." };
  const tooBig = guidePdfSizeError(file.size);
  if (tooBig) return { error: tooBig };
  const bytes = new Uint8Array(await file.arrayBuffer());
  const invalid = guidePdfError(bytes);
  if (invalid) return { error: invalid };

  const admin = createAdminClient();
  const path = `${GUIDE_FOLDER}/${randomUUID()}.pdf`;
  const { error } = await admin.storage.from("card-images").upload(path, bytes, {
    contentType: "application/pdf",
    cacheControl: "31536000", // cada archivo tiene nombre único
    upsert: false,
  });
  if (error) return { error: "No se pudo subir el PDF. Intenta de nuevo." };
  const saved = await setGuidePdf(admin, admin.storage.from("card-images").getPublicUrl(path).data.publicUrl);
  if ("error" in saved) await admin.storage.from("card-images").remove([path]);
  return saved;
}

export async function removeGuidePdf(): Promise<HelpResult> {
  await requireAdmin();
  return setGuidePdf(createAdminClient(), null);
}
