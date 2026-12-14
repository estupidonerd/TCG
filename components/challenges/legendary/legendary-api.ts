"use client";

import { createClient } from "@/lib/supabase/client";
import type { LegendaryState, ShopPurchase } from "@/lib/shop/types";

// Llamadas a las funciones de la legendaria. Todo se decide en la base (el ciclo, el estado, el
// cobro y la entrega); aquí solo se separa el dato del error.
type Result<T> = { data: T; error: null } | { data: null; error: string };

async function call<T>(name: string, args?: Record<string, unknown>): Promise<Result<T>> {
  const { data, error } = await createClient().rpc(name, args);
  if (error) return { data: null, error: error.message || error.code || "error" };
  return { data: data as T, error: null };
}

export const getMyLegendary = () => call<LegendaryState>("get_my_legendary");
// La compra es la misma función de toda la tienda; el artículo lo elige la base por el ciclo.
export const buyLegendary = (itemId: string) => call<ShopPurchase>("buy_shop_item", { p_item_id: itemId });
