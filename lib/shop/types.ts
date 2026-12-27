// Tienda: tipos de lo que devuelven las funciones de la base (get_shop, buy_shop_item,
// admin_shop_overview, admin_economy_check). Ver supabase/migrations/20261022000000_shop.sql.
import type { PackSkin, RedeemedCard, TradeDefault } from "@/lib/supabase/types";
import type { CosmeticBrief, LegendaryExtra } from "@/lib/cosmetics/types";

// Los tipos que se ven en la tienda: sobres, cartas misteriosas, escudos, objetos de forja (2.8.B) y, desde 2.10, skins y dorsos
// (cosméticos). La base acepta además «legendary», que tiene su propia subpestaña.
export type ShopKind = "pack" | "shield" | "random_card" | "forge_item" | "skin" | "back";

export type ShopPeriod = "day" | "week" | "cycle" | "forever";

export type ShopStatus = "ok" | "agotado" | "limite_alcanzado" | "inventario_lleno" | "saldo_insuficiente" | "ya_lo_tienes";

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

export type ShopData = { balance: number; items: ShopItem[]; legendary: LegendaryState | null };

// La legendaria del ciclo actual (get_my_legendary y el resumen de get_shop).
export type LegendaryStatus = "ok" | "saldo_insuficiente" | "ya_la_compraste" | "sin_legendaria";

export type LegendaryState = {
  cycle_number: number;
  starts_at: string;
  ends_at: string;
  // Segundos que faltan hasta que termine el ciclo, según la hora del juego (la calcula la base).
  seconds_left: number;
  status: LegendaryStatus;
  // El artículo del ciclo (para comprarlo con buy_shop_item); nulo si no hay legendaria.
  item_id: string | null;
  balance: number;
  price: number | null;
  missing: number | null;
  banner_url: string | null;
  card: RedeemedCard | null;
  extra: null;
  // ¿Hay alguna legendaria puesta en algún ciclo? Si no, la subpestaña dice «Muy pronto».
  any_cycle: boolean;
};

// Un ciclo en la pantalla del admin (admin_list_legendary_cycles).
export type LegendaryCycleStatus = "sin carta" | "lista" | "activa" | "cerrada";

export type LegendaryCycleRow = {
  cycle_number: number;
  starts_at: string;
  ends_at: string;
  starts_day: string;
  ends_day: string;
  item_id: string | null;
  card: { card_id: string; name: string; rarity: string; image_front_url: string | null; visible: boolean } | null;
  price: number;
  banner_url: string | null;
  // El sobre con que se abre la compra (2.26): imagen propia del ciclo (nula = la base de /admin/sitio/ajustes o el degradado) y
  // piel. Solo lo ve el admin: los jugadores no ven nada del sobre antes de comprar.
  pack_image_url: string | null;
  pack_skin: PackSkin;
  // El extra sorpresa del ciclo (skin y dorso); null si no tiene. Solo lo ve el admin.
  extra: LegendaryExtra | null;
  status: LegendaryCycleStatus;
  purchases: number;
};

export type LegendaryCycles = { current_cycle: number; cycles: LegendaryCycleRow[] };

export type ShopDelivery =
  | { pack_type_name: string; pack_image_url: string | null; skin: PackSkin; trade_default: TradeDefault; cards: RedeemedCard[] }
  // Una compra de carta (misteriosa o legendaria). En la legendaria puede traer extras (skin y dorso sorpresa).
  // La legendaria trae además el sobre en que se abre (2.26): la imagen YA resuelta (la del ciclo, si no la base de
  // /admin/sitio/ajustes, si no nula = el degradado) y la piel del ciclo.
  | { card: RedeemedCard; extras?: CosmeticBrief[]; pack_image_url?: string | null; skin?: PackSkin }
  | { cosmetic: CosmeticBrief }
  // Escudo u objeto de forja (este último trae su nombre e imagen).
  | { item_key: string; quantity: number; inventory: number; max: number | null; name?: string; image_url?: string | null };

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
  forge_item_name: string | null;
  purchases: number;
  purchases_7d: number;
  coins: number;
};

export type AdminShopOverview = {
  items: AdminShopItem[];
  by_kind: { kind: string; purchases: number; purchases_7d: number; coins: number; coins_7d: number }[];
  days: { day: string; purchases: number; coins: number }[];
};

export type EconomyCheck = { code: string; level: "ok" | "warning" | "info"; item_id: string | null; message: string };
