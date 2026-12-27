"use server";

import { ADMIN } from "@/lib/admin/routes";
import { revalidatePath } from "next/cache";
import { requireAdmin } from "@/lib/admin/require-admin";
import { listUsers } from "@/lib/admin/list-users";
import { createAdminClient } from "@/lib/supabase/admin";
import { pngSize, svgSize, unsafeSvgReason, webpSize, type ImageSize } from "@/lib/utils/image-dimensions";
import type { AdminUserWallet } from "@/lib/supabase/types";

const BUCKET = "currency";
const FOLDER = "icon";
const ICON_MAX_BYTES = 512 * 1024;
const MIN_SIDE = 32;
const MAX_SIDE = 1024;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const EXT: Record<string, string> = { "image/png": "png", "image/webp": "webp", "image/svg+xml": "svg" };

type Fail = { error: string };

// Traduce los errores de las funciones de la base a texto para el admin.
function friendly(message: string): string {
  if (message.includes("saldo_insuficiente")) return "El jugador no tiene saldo suficiente para restar esa cifra.";
  if (message.includes("nota_obligatoria")) return "Escribe una nota: es obligatoria.";
  if (message.includes("nota_muy_larga")) return "La nota no puede superar los 300 caracteres.";
  if (message.includes("monto_invalido")) return "La cifra tiene que ser un entero distinto de 0 (hasta 100 millones).";
  if (message.includes("usuario_inexistente")) return "Ese jugador ya no existe.";
  if (message.includes("limite_alcanzado")) return "Ese jugador ya tiene el máximo de ese objeto.";
  if (message.includes("objeto_inexistente")) return "Ese objeto no existe.";
  if (message.includes("objeto_inactivo")) return "Ese objeto está retirado: no se puede dar.";
  if (message.includes("cantidad_invalida")) return "La cantidad tiene que ser un entero entre 1 y 1000.";
  return "No se pudo completar. Intenta de nuevo.";
}

// ---- Ícono de la moneda --------------------------------------------------

export async function updateCurrencyIcon(formData: FormData): Promise<Fail | { ok: true; url: string }> {
  await requireAdmin();
  const file = formData.get("icon");
  if (!(file instanceof File) || file.size === 0) return { error: "Elige una imagen." };
  const ext = EXT[file.type];
  if (!ext) return { error: "El ícono tiene que ser WebP, PNG o SVG." };
  if (file.size > ICON_MAX_BYTES) return { error: "El ícono no puede pesar más de 512 KB." };

  const bytes = new Uint8Array(await file.arrayBuffer());
  let size: ImageSize | null;
  if (ext === "svg") {
    const text = new TextDecoder().decode(bytes);
    const unsafe = unsafeSvgReason(text);
    if (unsafe) return { error: `Ese SVG no se puede usar: tiene ${unsafe}.` };
    size = svgSize(text);
    if (!size) return { error: "El SVG necesita un viewBox, o ancho y alto, para saber si es cuadrado." };
  } else {
    size = ext === "png" ? pngSize(bytes) : webpSize(bytes);
    if (!size) return { error: "No se pudo leer la imagen. Prueba con otro archivo." };
  }
  if (Math.abs(size.width - size.height) > Math.max(size.width, size.height) * 0.01) {
    return { error: `La imagen tiene que ser cuadrada (la tuya mide ${Math.round(size.width)} × ${Math.round(size.height)}).` };
  }
  if (ext !== "svg" && (size.width < MIN_SIDE || size.width > MAX_SIDE)) {
    return { error: `El lado tiene que medir entre ${MIN_SIDE} y ${MAX_SIDE} píxeles.` };
  }

  const admin = createAdminClient();
  const path = `${FOLDER}/icon.${ext}`;
  const { error: uploadError } = await admin.storage.from(BUCKET).upload(path, bytes, {
    upsert: true,
    contentType: file.type,
  });
  if (uploadError) return { error: "No se pudo subir el ícono. Intenta de nuevo." };

  // Si antes había uno en otro formato, se borra para no dejar archivos sueltos.
  const { data: existing } = await admin.storage.from(BUCKET).list(FOLDER);
  const stale = (existing ?? []).map((f) => `${FOLDER}/${f.name}`).filter((p) => p !== path);
  if (stale.length > 0) await admin.storage.from(BUCKET).remove(stale);

  // El archivo conserva su ruta (upsert): la versión en la dirección evita que el
  // navegador siga mostrando el ícono anterior desde caché.
  const url = `${admin.storage.from(BUCKET).getPublicUrl(path).data.publicUrl}?v=${Date.now()}`;
  const { error } = await admin.from("game_settings").update({ currency_icon_url: url }).eq("id", true);
  if (error) return { error: "El ícono se subió pero no se pudo guardar. Intenta de nuevo." };

  revalidatePath(ADMIN.ajustes);
  revalidatePath("/", "layout");
  return { ok: true, url };
}

export async function removeCurrencyIcon(): Promise<Fail | { ok: true }> {
  await requireAdmin();
  const admin = createAdminClient();
  const { error } = await admin.from("game_settings").update({ currency_icon_url: null }).eq("id", true);
  if (error) return { error: "No se pudo quitar el ícono. Intenta de nuevo." };

  const { data: existing } = await admin.storage.from(BUCKET).list(FOLDER);
  const files = (existing ?? []).map((f) => `${FOLDER}/${f.name}`);
  if (files.length > 0) await admin.storage.from(BUCKET).remove(files);

  revalidatePath(ADMIN.ajustes);
  revalidatePath("/", "layout");
  return { ok: true };
}

// ---- Jugadores -----------------------------------------------------------

export type PlayerHit = { id: string; email: string; display_name: string | null; player_code: string | null };

export async function searchPlayers(term: string): Promise<Fail | { users: PlayerHit[] }> {
  await requireAdmin();
  const text = term.trim();
  if (text.length < 2) return { error: "Escribe al menos 2 letras del correo, el nombre o el código." };
  try {
    const { users } = await listUsers(text, 1);
    return {
      users: users.map((u) => ({
        id: u.id,
        email: u.email,
        display_name: u.display_name,
        player_code: u.player_code,
      })),
    };
  } catch {
    return { error: "No se pudo buscar. Intenta de nuevo." };
  }
}

export async function getPlayerWallet(userId: string): Promise<Fail | { wallet: AdminUserWallet }> {
  await requireAdmin();
  if (!UUID.test(userId)) return { error: "Jugador no válido." };
  const admin = createAdminClient();
  const { data, error } = await admin.rpc("admin_get_user_wallet", { p_user_id: userId });
  if (error) return { error: friendly(error.message) };
  return { wallet: data as AdminUserWallet };
}

export async function adjustPlayerCoins(userId: string, amount: number, note: string): Promise<Fail | { balance: number }> {
  await requireAdmin();
  if (!UUID.test(userId)) return { error: "Jugador no válido." };
  if (!Number.isInteger(amount) || amount === 0) return { error: friendly("monto_invalido") };
  if (note.trim() === "") return { error: friendly("nota_obligatoria") };
  const admin = createAdminClient();
  const { data, error } = await admin.rpc("admin_adjust_coins", { p_user_id: userId, p_amount: amount, p_note: note });
  if (error) return { error: friendly(error.message) };
  return { balance: data as number };
}

export async function grantPlayerItem(
  userId: string,
  itemKey: string,
  qty: number,
  note: string,
): Promise<Fail | { delivered: number }> {
  await requireAdmin();
  if (!UUID.test(userId)) return { error: "Jugador no válido." };
  if (!Number.isInteger(qty) || qty < 1) return { error: friendly("cantidad_invalida") };
  if (note.trim() === "") return { error: friendly("nota_obligatoria") };
  const admin = createAdminClient();
  const { data, error } = await admin.rpc("admin_grant_item", {
    p_user_id: userId,
    p_item_key: itemKey,
    p_qty: qty,
    p_note: note,
  });
  if (error) return { error: friendly(error.message) };
  return { delivered: data as number };
}
