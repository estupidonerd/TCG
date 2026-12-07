import type { Rarity } from "@/lib/supabase/types";

// Campos que se pueden cambiar en masa. A propósito NO están Género, Poder ni
// el texto de capítulo (chapter_info): esos se editan siempre carta por carta.
// Va en un archivo aparte porque un archivo "use server" solo exporta funciones.
export type BulkCardChanges = {
  set_id?: string;
  rarity?: Rarity;
  is_active?: boolean;
  trait_id?: string;
};

export type BulkUpdateResult = { updated: number; error?: undefined } | { updated?: undefined; error: string };

export const BULK_MAX_CARDS = 1000;
