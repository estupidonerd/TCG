import "server-only";
import { cache } from "react";
import { createClient } from "@/lib/supabase/server";
import { BRAND_COLUMNS, BRAND_STYLE_COLUMNS, parseBrand, type HomeBrand } from "./brand";

// Una sola lectura por petición (la usan el layout y el Home). Son dos consultas a propósito: si una migración todavía
// no está en ese proyecto, lo de la otra sigue funcionando y lo que falte usa sus valores por defecto.
export const getHomeBrand = cache(async (): Promise<HomeBrand> => {
  const supabase = await createClient();
  const read = (columns: string) => supabase.from("game_settings").select(columns).eq("id", true).maybeSingle();
  const [images, style] = await Promise.all([read(BRAND_COLUMNS), read(BRAND_STYLE_COLUMNS)]);
  return parseBrand({ ...((images.data ?? {}) as object), ...((style.data ?? {}) as object) });
});
