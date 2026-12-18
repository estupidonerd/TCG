import type { Rarity } from "@/lib/supabase/types";

// Campos que se pueden cambiar en masa. A propósito NO están Poder ni el texto
// de capítulo (chapter_info): esos se editan siempre carta por carta. Género sí.
// «Secreta» (2.19) también: marcar o desmarcar no modifica las colecciones de nadie.
// Va en un archivo aparte porque un archivo "use server" solo exporta funciones.
export type BulkCardChanges = {
  set_id?: string;
  rarity?: Rarity;
  is_active?: boolean;
  trait_id?: string;
  genre_id?: string;
  is_secret?: boolean;
};

export type BulkUpdateResult = { updated: number; error?: undefined } | { updated?: undefined; error: string };

export const BULK_MAX_CARDS = 1000;

// Resultado de createCard y updateCard: solo trae algo si falló (en éxito redirigen).
export type CardActionResult = { error: string } | undefined;

// Resultado de crear una carta desde la tabla de subida en masa (createCardFromRow).
export type CreateRowResult =
  | { ok: true; id: string; alreadyExisted: boolean }
  | { ok: false; error: string };
