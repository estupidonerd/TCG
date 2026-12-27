"use client";

import { useState } from "react";
import { CoinAmount } from "@/components/coins/coin-amount";
import { KIND_LABELS, PERIOD_LABELS } from "@/lib/shop/format";
import type { AdminShopItem, ShopKind, ShopPeriod } from "@/lib/shop/types";
import { ItemForm, type ForgeItemOption, type PackOption, type SetOption } from "./item-form";

function statusBadges(item: AdminShopItem): string[] {
  const out: string[] = [item.active ? "Activo" : "Apagado"];
  if (item.global_stock !== null) out.push(`Stock ${item.global_sold}/${item.global_stock}`);
  if (item.per_user_limit !== null && item.per_user_period) {
    out.push(`Límite ${item.per_user_limit} ${PERIOD_LABELS[item.per_user_period as ShopPeriod] ?? item.per_user_period}`);
  }
  return out;
}

// Las skins y los dorsos son artículos de la tienda, pero se editan solo desde Mercado > Estilos (su artículo se crea y
// se actualiza con el cosmético): aquí se ven, sin formulario.
const isCosmetic = (item: AdminShopItem) => item.kind === "skin" || item.kind === "back";

// Los artículos con su formulario desplegable, y el de uno nuevo.
export function ItemList({
  items,
  packs,
  sets,
  forgeItems,
}: {
  items: AdminShopItem[];
  packs: PackOption[];
  sets: SetOption[];
  forgeItems: ForgeItemOption[];
}) {
  const [openId, setOpenId] = useState<string | null>(null);
  const [creating, setCreating] = useState(false);

  return (
    <div className="flex flex-col gap-3">
      {items.length === 0 && (
        <p className="rounded-lg border border-line bg-surface px-4 py-6 text-center text-sm text-muted">
          Todavía no hay artículos. Crea el primero.
        </p>
      )}
      <ul className="flex flex-col gap-2">
        {items.map((item) => (
          <li key={item.id} className="flex flex-col gap-2">
            <button
              type="button"
              onClick={() => (isCosmetic(item) ? undefined : setOpenId(openId === item.id ? null : item.id))}
              aria-expanded={isCosmetic(item) ? undefined : openId === item.id}
              disabled={isCosmetic(item)}
              className="flex min-h-14 flex-wrap items-center justify-between gap-x-4 gap-y-1 rounded-lg border border-line bg-surface px-4 py-2 text-left transition-colors hover:border-accent disabled:cursor-default disabled:hover:border-line"
            >
              <span className="flex min-w-0 flex-col">
                <span className="truncate text-sm font-bold text-fg">{item.title}</span>
                <span className="text-xs text-muted">
                  {KIND_LABELS[item.kind as ShopKind] ?? item.kind}
                  {item.pack_name ? ` · ${item.pack_name}` : ""}
                  {item.forge_item_name ? ` · ${item.forge_item_name}` : ""} · {statusBadges(item).join(" · ")}
                  {isCosmetic(item) ? " · Se edita en Mercado > Estilos" : ""}
                </span>
              </span>
              <span className="flex items-center gap-4 text-sm text-fg">
                <span className="text-xs text-muted">
                  {item.purchases} compras ({item.purchases_7d} en 7 días)
                </span>
                <span className="font-bold">
                  <CoinAmount amount={item.price} />
                </span>
              </span>
            </button>
            {openId === item.id && <ItemForm item={item} packs={packs} sets={sets} forgeItems={forgeItems} onDone={() => setOpenId(null)} />}
          </li>
        ))}
      </ul>

      {creating ? (
        <ItemForm item={null} packs={packs} sets={sets} forgeItems={forgeItems} onDone={() => setCreating(false)} />
      ) : (
        <button
          type="button"
          onClick={() => setCreating(true)}
          className="min-h-11 self-start rounded border border-line-strong bg-surface px-4 text-sm font-semibold text-fg transition-colors hover:border-accent hover:text-accent"
        >
          Nuevo artículo
        </button>
      )}
    </div>
  );
}
