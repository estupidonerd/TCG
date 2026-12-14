"use client";

import Image from "next/image";
import { CoinAmount } from "@/components/coins/coin-amount";
import { buyButton, leftText, limitText, quantityText } from "@/lib/shop/format";
import type { ShopItem } from "@/lib/shop/types";

const KIND_FALLBACK: Record<ShopItem["kind"], string> = {
  pack: "Sobre",
  random_card: "Carta misteriosa",
  shield: "Escudo",
  forge_token: "Forja extra",
};

// Un artículo de la tienda: imagen, título, descripción, precio y el botón. El estado (agotado,
// límite, inventario lleno, saldo) lo calcula la base; aquí solo se muestra.
export function ShopItemCard({ item, busy, onBuy }: { item: ShopItem; busy: boolean; onBuy: () => void }) {
  const button = buyButton(item);
  const quantity = quantityText(item);
  const limit = limitText(item);
  const left = leftText(item);

  return (
    <li className="flex flex-col overflow-hidden rounded-2xl border border-line bg-surface">
      <div className="relative flex aspect-[4/3] items-center justify-center bg-page">
        {item.image_url ? (
          <Image src={item.image_url} alt="" fill sizes="(min-width: 768px) 33vw, 50vw" className="object-contain p-3" draggable={false} />
        ) : (
          <span className="px-3 text-center text-lg font-black uppercase text-muted">{KIND_FALLBACK[item.kind]}</span>
        )}
        {quantity && (
          <span className="absolute right-2 top-2 rounded-full bg-accent px-2 py-0.5 text-xs font-bold text-on-primary">{quantity}</span>
        )}
      </div>
      <div className="flex flex-1 flex-col gap-2 p-3">
        <h3 className="text-base font-black uppercase leading-tight text-fg">{item.title}</h3>
        {item.description && <p className="text-sm text-muted">{item.description}</p>}
        {(limit || left) && (
          <p className="text-xs text-muted">{[limit, left].filter(Boolean).join(" · ")}</p>
        )}
        <div className="mt-auto flex items-center justify-between gap-2 pt-2">
          <span className="text-base font-bold text-fg">
            <CoinAmount amount={item.price} />
          </span>
          <button
            type="button"
            onClick={onBuy}
            disabled={button.disabled || busy}
            className="min-h-11 touch-manipulation rounded-xl bg-primary px-4 text-sm font-bold text-on-primary-soft transition-opacity hover:opacity-90 disabled:cursor-not-allowed disabled:opacity-50"
          >
            {button.label}
          </button>
        </div>
      </div>
    </li>
  );
}
