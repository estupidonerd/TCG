"use client";

import { createClient } from "@/lib/supabase/client";
import type { ShopData, ShopPurchase } from "@/lib/shop/types";

// Llamadas a las funciones de la tienda. Todo se decide en la base (qué se puede comprar, el
// cobro, la entrega); aquí solo se separa el dato del error.
type Result<T> = { data: T; error: null } | { data: null; error: string };

async function call<T>(name: string, args?: Record<string, unknown>): Promise<Result<T>> {
  const { data, error } = await createClient().rpc(name, args);
  if (error) return { data: null, error: error.message || error.code || "error" };
  return { data: data as T, error: null };
}

export const getShop = () => call<ShopData>("get_shop");
export const buyShopItem = (itemId: string) => call<ShopPurchase>("buy_shop_item", { p_item_id: itemId });
