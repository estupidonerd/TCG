"use client";

import Image from "next/image";
import Link from "next/link";
import { useNav } from "@/components/nav/nav-provider";
import type { HomeBrand } from "@/lib/home/brand";
import { homeCards } from "@/lib/nav/home";

// Las cuatro tarjetas del Home: la imagen ocupa tres cuartas partes y el nombre va en una franja debajo, sobre el color
// del tema. Sin imagen, la zona queda en color sólido. Son enlaces de verdad. La forma de la cuadrícula está en
// globals.css (.home-grid), sin JavaScript.
export function HomeCards({ brand }: { brand: HomeBrand }) {
  const { sections, notices } = useNav();

  return (
    <ul className="home-grid">
      {homeCards(sections, brand, notices).map((card) => (
        <li key={card.id} className="relative min-h-0 min-w-0">
          <Link
            href={card.href}
            data-home-card={card.id}
            className="group grid h-full grid-rows-[minmax(0,3fr)_minmax(2.75rem,1fr)] rounded-2xl border border-line-strong bg-surface shadow-sm transition-colors hover:border-accent focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent"
          >
            <span data-home-image="" className="relative block overflow-hidden rounded-t-[0.9rem] bg-placeholder">
              {card.image && (
                <Image
                  src={card.image}
                  alt=""
                  fill
                  sizes="(min-width: 1400px) 340px, (orientation: landscape) 25vw, 50vw"
                  className="object-cover"
                />
              )}
            </span>
            <span className="flex min-w-0 items-center justify-center px-2 text-center text-base font-black uppercase leading-tight text-fg sm:text-xl">
              {card.name}
            </span>
            {card.dot && (
              <span
                role="img"
                aria-label={card.dot}
                data-card-dot=""
                className="absolute right-2 top-2 h-4 w-4 rounded-full border-2 border-on-primary bg-primary ring-2 ring-marca-noche"
              />
            )}
          </Link>
        </li>
      ))}
    </ul>
  );
}
