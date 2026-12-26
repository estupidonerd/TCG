"use client";

import Image from "next/image";
import { CoinAmount } from "@/components/coins/coin-amount";
import { KIND_SINGULAR, buyButton, leftText, limitText, quantityText } from "@/lib/shop/format";
import type { ShopItem } from "@/lib/shop/types";

// Un artículo de la tienda, como una vitrina: la imagen grande, el tipo, el título, el precio y el
// botón. El estado (agotado, límite, inventario lleno, saldo) lo calcula la base; aquí solo se muestra.
export function ShopItemCard({ item, busy, onBuy }: { item: ShopItem; busy: boolean; onBuy: () => void }) {
  const button = buyButton(item);
  const quantity = quantityText(item);
  const notes = [limitText(item), leftText(item)].filter(Boolean).join(" · ");
  const unavailable = button.disabled && item.status !== "saldo_insuficiente";

  return (
    <li className="flex flex-col overflow-hidden rounded-2xl border border-line bg-surface shadow-sm">
      <div className="relative flex aspect-square items-center justify-center bg-page">
        {item.image_url ? (
          <Image
            src={item.image_url}
            alt=""
            fill
            sizes="(min-width: 1024px) 25vw, (min-width: 768px) 33vw, 50vw"
            className={`object-contain p-3 ${unavailable ? "opacity-50" : ""}`}
            draggable={false}
          />
        ) : (
          <span className="px-3 text-center text-xl font-black uppercase text-muted">{KIND_SINGULAR[item.kind]}</span>
        )}
        <span className="absolute left-2 top-2 rounded-full bg-marca-noche px-2.5 py-0.5 text-[11px] font-bold uppercase tracking-wide text-on-primary-soft">
          {KIND_SINGULAR[item.kind]}
        </span>
        {quantity && (
          <span className="absolute right-2 top-2 rounded-full bg-accent-solid px-2.5 py-0.5 text-xs font-bold text-on-primary">
            {quantity}
          </span>
        )}
      </div>
      <div className="flex flex-1 flex-col gap-1.5 p-3">
        <h3 className="text-base font-black uppercase leading-tight text-fg">{item.title}</h3>
        {item.description && <p className="text-sm text-muted">{item.description}</p>}
        {notes && <p className="text-xs text-muted">{notes}</p>}
        <div className="mt-auto flex flex-col gap-2 pt-2">
          <span className="text-lg font-bold text-fg">
            <CoinAmount amount={item.price} />
          </span>
          <button
            type="button"
            onClick={onBuy}
            disabled={button.disabled || busy}
            className="min-h-11 w-full touch-manipulation rounded-xl bg-primary px-4 text-sm font-bold text-on-primary-soft transition-opacity hover:opacity-90 disabled:cursor-not-allowed disabled:opacity-50"
          >
            {button.label}
          </button>
        </div>
      </div>
    </li>
  );
}
