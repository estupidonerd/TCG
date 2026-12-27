"use server";

import { ADMIN } from "@/lib/admin/routes";
import { randomUUID } from "node:crypto";
import { revalidatePath } from "next/cache";
import { ARCADE_BASE } from "@/lib/challenges/routes";
import { requireAdmin } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { HEX_COLOR_PATTERN } from "@/lib/access/constants";
import { formatKb } from "@/lib/splash/types";
import {
  BANNER_ALLOWED_MIME,
  BANNER_BUCKET,
  BANNER_CACHE_CONTROL,
  BANNER_CONTENT_LINE_DEFAULT,
  BANNER_DEFAULT_TEXT_COLOR,
  BANNER_FOLDER,
  BANNER_MAX_BYTES,
  BANNER_SUBTITLE_MAX,
  BANNER_TITLE_MAX,
  parseContentLine,
  CHALLENGES_LABEL_MAX,
  CHALLENGE_SLOTS,
  bannerPathFromUrl,
  parseTabsEnabled,
  type ChallengeBanner,
  type ChallengeSlot,
  type TabsEnabled,
} from "@/lib/challenges/types";

type AdminClient = ReturnType<typeof createAdminClient>;
export type BannerResult = { ok: true; banner: ChallengeBanner } | { ok: false; error: string };
export type SimpleResult = { ok: true } | { ok: false; error: string };

const EXTENSIONS: Record<string, string> = { "image/webp": "webp", "image/jpeg": "jpg", "image/png": "png" };
const COLUMNS =
  "slot, title, subtitle, title_color, subtitle_color, image_url, alt_image_url, show_alt, content_below, alt_content_below, content_line, alt_content_line, updated_at";

function parseSlot(value: unknown): ChallengeSlot | null {
  return (CHALLENGE_SLOTS as readonly string[]).includes(String(value)) ? (String(value) as ChallengeSlot) : null;
}

function cleanText(value: FormDataEntryValue | null, max: number, label: string): string | null {
  const text = String(value ?? "").trim();
  if (text.length > max) throw new Error(`${label}: máximo ${max} caracteres.`);
  return text === "" ? null : text;
}

// Color #rrggbb; si no llega ninguno, blanco.
function cleanColor(value: FormDataEntryValue | null, label: string): string {
  const color = String(value ?? "").trim();
  if (color === "") return BANNER_DEFAULT_TEXT_COLOR;
  if (!HEX_COLOR_PATTERN.test(color)) throw new Error(`${label}: tiene que tener el formato #rrggbb.`);
  return color;
}

// Sin el campo (una pestaña del admin abierta antes de este cambio) se conserva la que había.
function cleanContentLine(value: FormDataEntryValue | null, current: number): number {
  if (value === null) return parseContentLine(current) ?? BANNER_CONTENT_LINE_DEFAULT;
  const line = parseContentLine(value);
  if (line === null) throw new Error("«Dónde empieza el contenido» tiene que ser un número entre 1 y 10.");
  return line;
}

function pickFile(formData: FormData, key: string): File | null {
  const file = formData.get(key);
  return file instanceof File && file.size > 0 ? file : null;
}

// Mismas reglas que las portadas: WebP, JPG o PNG tal cual, hasta 1 MB. Nombre
// único por archivo (nunca se pisa uno existente) y caché larga.
async function uploadImage(admin: AdminClient, file: File, label: string): Promise<{ url: string; path: string }> {
  if (!(BANNER_ALLOWED_MIME as readonly string[]).includes(file.type)) {
    throw new Error(`${label}: tiene que ser WebP, JPG o PNG.`);
  }
  if (file.size > BANNER_MAX_BYTES) {
    throw new Error(`${label} pesa ${formatKb(file.size)} y el máximo es 1 MB. Comprímela o conviértela a WebP.`);
  }
  const path = `${BANNER_FOLDER}/${randomUUID()}.${EXTENSIONS[file.type]}`;
  const { error } = await admin.storage.from(BANNER_BUCKET).upload(path, file, {
    contentType: file.type,
    cacheControl: BANNER_CACHE_CONTROL,
    upsert: false,
  });
  if (error) throw new Error(`Error subiendo la imagen: ${error.message}`);
  return { url: admin.storage.from(BANNER_BUCKET).getPublicUrl(path).data.publicUrl, path };
}

// Borra un archivo de Storage por su URL. Solo toca challenge-banners/ y solo si
// ninguna otra ranura lo sigue usando. Un fallo al borrar no rompe la acción: lo
// peor que pasa es un archivo huérfano, nunca un banner roto.
async function removeFile(admin: AdminClient, url: string | null, exceptSlot?: ChallengeSlot) {
  const path = bannerPathFromUrl(url);
  if (!path || !url) return;
  for (const column of ["image_url", "alt_image_url"] as const) {
    let query = admin.from("challenge_banners").select("slot", { count: "exact", head: true }).eq(column, url);
    if (exceptSlot) query = query.neq("slot", exceptSlot);
    const { count } = await query;
    if ((count ?? 0) > 0) return;
  }
  const { error } = await admin.storage.from(BANNER_BUCKET).remove([path]);
  if (error) console.error("[retos] No se pudo borrar la imagen:", error.message);
}

async function readBanner(admin: AdminClient, slot: ChallengeSlot): Promise<ChallengeBanner | null> {
  const { data } = await admin.from("challenge_banners").select(COLUMNS).eq("slot", slot).maybeSingle();
  return (data as ChallengeBanner | null) ?? null;
}

function refresh() {
  revalidatePath(ADMIN.sitio, "layout");
  revalidatePath(ARCADE_BASE, "layout");
}

// Guarda el texto, el interruptor y las imágenes nuevas que se hayan elegido.
export async function saveBanner(formData: FormData): Promise<BannerResult> {
  await requireAdmin();
  const slot = parseSlot(formData.get("slot"));
  if (!slot) return { ok: false, error: "Esa ranura no existe." };

  const admin = createAdminClient();
  const uploaded: string[] = [];
  try {
    const title = cleanText(formData.get("title"), BANNER_TITLE_MAX, "Título");
    const subtitle = cleanText(formData.get("subtitle"), BANNER_SUBTITLE_MAX, "Subtítulo");
    const titleColor = cleanColor(formData.get("title_color"), "El color del título");
    const subtitleColor = cleanColor(formData.get("subtitle_color"), "El color del subtítulo");
    const current = await readBanner(admin, slot);
    if (!current) return { ok: false, error: "No se encontró la ranura. ¿Ya corriste la migración de retos?" };

    const mainFile = pickFile(formData, "image");
    const altFile = pickFile(formData, "alt_image");
    const newMain = mainFile ? await uploadImage(admin, mainFile, "La imagen") : null;
    if (newMain) uploaded.push(newMain.path);
    const newAlt = altFile ? await uploadImage(admin, altFile, "La imagen especial") : null;
    if (newAlt) uploaded.push(newAlt.path);

    const imageUrl = newMain?.url ?? current.image_url;
    const altUrl = newAlt?.url ?? current.alt_image_url;
    // La imagen especial solo se puede mostrar si existe.
    const showAlt = (formData.get("show_alt") === "on" || formData.get("show_alt") === "true") && Boolean(altUrl);
    // «Contenido debajo de la imagen»: una casilla por imagen, y solo cuenta si la imagen existe.
    const contentBelow = formData.get("content_below") === "true" && Boolean(imageUrl);
    const altContentBelow = formData.get("alt_content_below") === "true" && Boolean(altUrl);
    // La línea donde empieza el contenido, una por imagen. Sin imagen vuelve a la de siempre.
    const contentLine = cleanContentLine(formData.get("content_line"), current.content_line);
    const altContentLine = cleanContentLine(formData.get("alt_content_line"), current.alt_content_line);

    const { data, error } = await admin
      .from("challenge_banners")
      .update({
        title,
        subtitle,
        title_color: titleColor,
        subtitle_color: subtitleColor,
        image_url: imageUrl,
        alt_image_url: altUrl,
        show_alt: showAlt,
        content_below: contentBelow,
        alt_content_below: altContentBelow,
        content_line: imageUrl ? contentLine : BANNER_CONTENT_LINE_DEFAULT,
        alt_content_line: altUrl ? altContentLine : BANNER_CONTENT_LINE_DEFAULT,
        updated_at: new Date().toISOString(),
      })
      .eq("slot", slot)
      .select(COLUMNS)
      .single();
    if (error) throw new Error("No se pudo guardar el banner. Intenta de nuevo.");

    // Ya está guardado: se borran las imágenes que reemplazó.
    if (newMain) await removeFile(admin, current.image_url, slot);
    if (newAlt) await removeFile(admin, current.alt_image_url, slot);

    refresh();
    return { ok: true, banner: data as ChallengeBanner };
  } catch (err) {
    // Si algo falló, no se dejan archivos subidos sin usar.
    if (uploaded.length > 0) await admin.storage.from(BANNER_BUCKET).remove(uploaded);
    return { ok: false, error: err instanceof Error ? err.message : "No se pudo guardar. Intenta de nuevo." };
  }
}

// «Quitar imagen»: deja la ranura en la base (sin la imagen) y borra el archivo.
export async function removeBannerImage(slotValue: string, which: "main" | "alt"): Promise<BannerResult> {
  await requireAdmin();
  const slot = parseSlot(slotValue);
  if (!slot || (which !== "main" && which !== "alt")) return { ok: false, error: "Dato no válido." };

  const admin = createAdminClient();
  const current = await readBanner(admin, slot);
  if (!current) return { ok: false, error: "No se encontró la ranura." };
  const url = which === "main" ? current.image_url : current.alt_image_url;
  if (!url) return { ok: false, error: "Esa ranura no tiene esa imagen." };

  const patch =
    which === "main"
      ? { image_url: null, content_below: false, content_line: BANNER_CONTENT_LINE_DEFAULT, updated_at: new Date().toISOString() }
      : {
          alt_image_url: null,
          show_alt: false,
          alt_content_below: false,
          alt_content_line: BANNER_CONTENT_LINE_DEFAULT,
          updated_at: new Date().toISOString(),
        };
  const { data, error } = await admin.from("challenge_banners").update(patch).eq("slot", slot).select(COLUMNS).single();
  if (error) return { ok: false, error: "No se pudo quitar la imagen. Intenta de nuevo." };

  await removeFile(admin, url, slot);
  refresh();
  return { ok: true, banner: data as ChallengeBanner };
}

// Nombre del elemento del menú y subpestañas activas.
export async function saveTabsConfig(label: string, enabled: TabsEnabled): Promise<SimpleResult> {
  await requireAdmin();
  const name = String(label ?? "").trim();
  if (name === "") return { ok: false, error: "Escribe el nombre que va en el menú." };
  if (name.length > CHALLENGES_LABEL_MAX) {
    return { ok: false, error: `El nombre puede tener hasta ${CHALLENGES_LABEL_MAX} caracteres.` };
  }
  // Solo las seis claves conocidas, cada una true o false.
  const clean = parseTabsEnabled(enabled);

  const admin = createAdminClient();
  const { error } = await admin
    .from("game_settings")
    .update({ challenges_tab_label: name, challenges_tabs_enabled: clean })
    .eq("id", true);
  if (error) return { ok: false, error: "No se pudo guardar. Intenta de nuevo." };

  revalidatePath("/", "layout");
  return { ok: true };
}
