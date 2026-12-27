"use server";

import { ADMIN } from "@/lib/admin/routes";
import { randomUUID } from "node:crypto";
import { revalidatePath } from "next/cache";
import { requireAdmin } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import {
  BANNER_TEXT_MAX,
  BRAND_BUCKET,
  BRAND_FOLDER,
  BRAND_MAX_BYTES,
  BRAND_MIME,
  brandPathFromUrl,
  isBrandSlot,
  isHexColor,
  isPaintFlag,
} from "@/lib/home/brand";

type Result = { ok: true; url?: string | null } | { error: string };

type Admin = ReturnType<typeof createAdminClient>;

// Guarda la dirección nueva y borra el archivo anterior (solo si estaba en la carpeta site/).
async function setImage(admin: Admin, slot: string, url: string | null): Promise<Result> {
  const { data: previous } = await admin.from("game_settings").select(slot).eq("id", true).single();
  const { error } = await admin.from("game_settings").update({ [slot]: url }).eq("id", true);
  if (error) return { error: `No se pudo guardar (${error.message}). ¿Ya corriste la migración 20261129000000_home_brand?` };
  const oldPath = brandPathFromUrl((previous as Record<string, string | null> | null)?.[slot] ?? null);
  if (oldPath) await admin.storage.from(BRAND_BUCKET).remove([oldPath]);
  revalidatePath(ADMIN.home);
  return { ok: true, url };
}

export async function uploadBrandImage(formData: FormData): Promise<Result> {
  await requireAdmin();
  const slot = formData.get("slot");
  const file = formData.get("image");
  if (!isBrandSlot(slot)) return { error: "No se reconoce qué imagen es." };
  if (!(file instanceof File) || file.size === 0) return { error: "Elige una imagen." };
  const extension = BRAND_MIME[file.type];
  if (!extension) return { error: "Solo se aceptan imágenes WebP, PNG o JPG." };
  if (file.size > BRAND_MAX_BYTES) return { error: "La imagen supera los 4 MB." };

  const admin = createAdminClient();
  const path = `${BRAND_FOLDER}/${randomUUID()}.${extension}`;
  const { error } = await admin.storage.from(BRAND_BUCKET).upload(path, file, {
    contentType: file.type,
    cacheControl: "31536000", // cada archivo tiene nombre único
    upsert: false,
  });
  if (error) return { error: "No se pudo subir la imagen. Intenta de nuevo." };
  const saved = await setImage(admin, slot, admin.storage.from(BRAND_BUCKET).getPublicUrl(path).data.publicUrl);
  if ("error" in saved) await admin.storage.from(BRAND_BUCKET).remove([path]);
  return saved;
}

export async function removeBrandImage(slot: string): Promise<Result> {
  await requireAdmin();
  if (!isBrandSlot(slot)) return { error: "No se reconoce qué imagen es." };
  return setImage(createAdminClient(), slot, null);
}

const STYLE_HINT = "¿Ya corriste la migración 20261130000000_home_brand_style?";

// El texto del banner y sus colores. Vacío = el texto y el rojo de siempre.
export async function updateBanner(input: {
  text: string;
  color: string;
  darkDistinct: boolean;
  darkColor: string;
}): Promise<Result> {
  await requireAdmin();
  const text = String(input.text).trim();
  if (text.length > BANNER_TEXT_MAX) return { error: `El texto admite hasta ${BANNER_TEXT_MAX} caracteres.` };
  const color = String(input.color).trim();
  const darkColor = String(input.darkColor).trim();
  // Los colores van a estilos: solo #RRGGBB (la base lo vuelve a exigir).
  if ([color, darkColor].some((value) => value !== "" && !isHexColor(value))) {
    return { error: "Cada color tiene que ser # y seis dígitos, por ejemplo #FF3333." };
  }
  const { error } = await createAdminClient()
    .from("game_settings")
    .update({
      home_banner_text: text === "" ? null : text,
      home_banner_color: color === "" ? null : color,
      home_banner_dark_distinct: input.darkDistinct === true,
      home_banner_color_dark: darkColor === "" ? null : darkColor,
    })
    .eq("id", true);
  if (error) return { error: `No se pudo guardar (${error.message}). ${STYLE_HINT}` };
  revalidatePath(ADMIN.home);
  return { ok: true };
}

// «Pintar en oscuro», uno por cada logo y uno para el ícono.
export async function setPaintDark(flag: string, value: boolean): Promise<Result> {
  await requireAdmin();
  if (!isPaintFlag(flag)) return { error: "No se reconoce qué interruptor es." };
  const { error } = await createAdminClient()
    .from("game_settings")
    .update({ [flag]: value === true })
    .eq("id", true);
  if (error) return { error: `No se pudo guardar (${error.message}). ${STYLE_HINT}` };
  revalidatePath(ADMIN.home);
  return { ok: true };
}
