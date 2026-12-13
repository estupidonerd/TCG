"use client";

import { createClient } from "@/lib/supabase/client";
import type { ForgeCard, ForgePreview, ForgeResult } from "@/lib/forge/types";

// Llamadas a las funciones de la forja. Todo se decide en la base (qué cartas sobran, los
// medidores, el sorteo); aquí solo se separa el dato del error.
type Result<T> = { data: T; error: null } | { data: null; error: string };
export type ForgeInput = { card_id: string; quantity: number };

async function call<T>(name: string, args?: Record<string, unknown>): Promise<Result<T>> {
  const { data, error } = await createClient().rpc(name, args);
  if (error) return { data: null, error: error.message || error.code || "error" };
  return { data: data as T, error: null };
}

export const getMyForgeCards = () => call<ForgeCard[]>("get_my_forge_cards");
export const getForgePreview = (inputs: ForgeInput[]) => call<ForgePreview>("get_forge_preview", { p_inputs: inputs });
export const forgeCards = (inputs: ForgeInput[]) => call<ForgeResult>("forge_cards", { p_inputs: inputs });
