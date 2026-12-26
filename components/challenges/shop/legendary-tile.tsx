"use client";

import Image from "next/image";
import Link from "next/link";
import { CardShield } from "@/components/cards/card-shield";
import { CoinAmount } from "@/components/coins/coin-amount";
import { arcadePath } from "@/lib/challenges/routes";
import { OWNED_TEXT } from "@/lib/shop/legendary";
import type { LegendaryState } from "@/lib/shop/types";

// La ficha «Legendaria del ciclo» de la tienda: arte pequeño, nombre y precio. Solo lleva a su
// subpestaña; comprarla se hace allí, nunca aquí.
export function LegendaryTile({ legendary }: { legendary: LegendaryState }) {
  const card = legendary.card;
  if (!card || legendary.price === null) return null;

  return (
    <li className="flex flex-col overflow-hidden rounded-2xl border-2 border-highlight bg-surface shadow-sm">
      <Link
        href={arcadePath("ciclo")}
        className="flex h-full flex-col focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent"
      >
        <div className="relative flex aspect-square items-center justify-center bg-page p-3">
          <div className="relative h-full max-h-full aspect-[5/7] overflow-hidden rounded-md border-2 border-highlight bg-placeholder">
            {card.image_front_url && (
              <>
                <Image src={card.image_front_url} alt="" fill sizes="160px" className="card-no-save object-cover" draggable={false} onContextMenu={(event) => event.preventDefault()} />
                <CardShield />
              </>
            )}
          </div>
          <span className="absolute left-2 top-2 rounded-full bg-highlight px-2.5 py-0.5 text-[11px] font-bold uppercase tracking-wide text-marca-noche">
            Legendaria del ciclo
          </span>
        </div>
        <div className="flex flex-1 flex-col gap-1.5 p-3">
          <h3 className="text-base font-black uppercase leading-tight text-fg">{card.name}</h3>
          <div className="mt-auto flex flex-col gap-1 pt-2">
            {legendary.status === "ya_la_compraste" ? (
              <span className="text-sm font-bold text-accent">{OWNED_TEXT}</span>
            ) : (
              <span className="text-lg font-bold text-fg">
                <CoinAmount amount={legendary.price} />
              </span>
            )}
            <span className="min-h-11 w-full rounded-xl border-2 border-fg px-4 py-2.5 text-center text-sm font-bold text-fg">
              Ver la legendaria
            </span>
          </div>
        </div>
      </Link>
    </li>
  );
}
