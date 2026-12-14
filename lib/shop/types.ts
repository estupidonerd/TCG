// Tienda: tipos de lo que devuelven las funciones de la base (get_shop, buy_shop_item,
// admin_shop_overview, admin_economy_check). Ver supabase/migrations/20261022000000_shop.sql.
import type { PackSkin, RedeemedCard, TradeDefault } from "@/lib/supabase/types";

// Los cuatro tipos que se venden hoy. La base acepta además «legendary» (día 2), «skin» y «back».
export type ShopKind = "pack" | "shield" | "random_card" | "forge_token";

export type ShopPeriod = "day" | "week" | "cycle" | "forever";

export type ShopStatus = "ok" | "agotado" | "limite_alcanzado" | "inventario_lleno" | "saldo_insuficiente";

// Un artículo tal como lo ve el jugador (sin la configuración de la carta misteriosa).
export type ShopItem = {
  id: string;
  kind: ShopKind;
  title: string;
  description: string | null;
  image_url: string | null;
  skin: PackSkin | null;
  price: number;
  quantity: number;
  per_user_limit: number | null;
  per_user_period: ShopPeriod | null;
  status: ShopStatus;
  stock_left: number | null;
  user_left: number | null;
};

export type ShopData = { balance: number; items: ShopItem[] };

export type ShopDelivery =
  | { pack_type_name: string; pack_image_url: string | null; skin: PackSkin; trade_default: TradeDefault; cards: RedeemedCard[] }
  | { card: RedeemedCard }
  | { item_key: string; quantity: number; inventory: number; max: number | null };

export type ShopPurchase = {
  purchase_id: string;
  kind: ShopKind;
  title: string;
  price_paid: number;
  balance: number;
  delivery: ShopDelivery;
};

// Lo que ve el admin de un artículo (la fila completa más sus ventas).
export type AdminShopItem = {
  id: string;
  kind: string;
  title: string;
  description: string | null;
  image_url: string | null;
  ref_id: string | null;
  quantity: number;
  config: { weights?: Record<string, number>; set_ids?: string[] };
  price: number;
  active: boolean;
  starts_at: string | null;
  ends_at: string | null;
  global_stock: number | null;
  global_sold: number;
  per_user_limit: number | null;
  per_user_period: string | null;
  sort_order: number;
  pack_name: string | null;
  purchases: number;
  purchases_7d: number;
  coins: number;
};

export type AdminShopOverview = {
  items: AdminShopItem[];
  by_kind: { kind: string; purchases: number; purchases_7d: number; coins: number; coins_7d: number }[];
  days: { day: string; purchases: number; coins: number }[];
};

export type EconomyCheck = { code: string; level: "ok" | "warning"; item_id: string | null; message: string };
