"use client";

import Link from "next/link";

// La ficha «¿Tienes un código?» de la tienda (va después de la de la legendaria): lleva a Canjear,
// donde los códigos que llegan por mail se cambian por un sobre. No cobra nada.
export function CodeTile() {
  return (
    <li className="flex flex-col overflow-hidden rounded-2xl border border-line bg-surface shadow-sm">
      <Link
        href="/canjear"
        className="flex h-full flex-col focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent"
      >
        <div className="relative flex aspect-square items-center justify-center bg-page">
          <span className="px-3 text-center text-2xl font-black uppercase leading-tight text-muted" aria-hidden="true">
            Código
          </span>
          <span className="absolute left-2 top-2 rounded-full bg-accent-solid px-2.5 py-0.5 text-[11px] font-bold uppercase tracking-wide text-on-primary">
            Canjear
          </span>
        </div>
        <div className="flex flex-1 flex-col gap-1.5 p-3">
          <h3 className="text-base font-black uppercase leading-tight text-fg">¿Tienes un código?</h3>
          <p className="text-sm text-muted">Canjéalo por un sobre de cartas.</p>
          <div className="mt-auto pt-2">
            <span className="block min-h-11 w-full rounded-xl border-2 border-fg px-4 py-2.5 text-center text-sm font-bold text-fg">
              Canjear código
            </span>
          </div>
        </div>
      </Link>
    </li>
  );
}
