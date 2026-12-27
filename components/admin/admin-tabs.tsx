"use client";

import { useEffect, useRef } from "react";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { isAdminActive, type AdminTab } from "@/lib/admin/routes";
import { useScrollFade } from "./use-scroll-fade";

// La única barra de pestañas del admin: las de cada menú y las internas de una pantalla. La activa es la de su ruta o
// subruta. Si no caben, se deslizan y el borde donde queda algo por ver se desvanece, como las del jugador.
export function AdminTabs({ tabs, label }: { tabs: AdminTab[]; label: string }) {
  const pathname = usePathname();
  const navRef = useRef<HTMLElement>(null);
  const fade = useScrollFade(navRef);

  // La pestaña en la que se está, siempre a la vista (sin mover la página hacia arriba o abajo).
  useEffect(() => {
    const nav = navRef.current;
    const active = nav?.querySelector<HTMLElement>('[aria-current="page"]');
    if (!nav || !active) return;
    const box = nav.getBoundingClientRect();
    const item = active.getBoundingClientRect();
    if (item.right > box.right - 40) nav.scrollLeft += item.right - box.right + 40;
    else if (item.left < box.left) nav.scrollLeft -= box.left - item.left + 40;
  }, [pathname]);

  return (
    <div className="border-b border-line">
      <nav
        ref={navRef}
        aria-label={label}
        data-fade={fade}
        className="sub-nav-fade flex gap-x-1 overflow-x-auto whitespace-nowrap [scrollbar-width:none] [&::-webkit-scrollbar]:hidden"
      >
        {tabs.map((tab) => {
          const active = isAdminActive(tab.href, pathname);
          return (
            <Link
              key={tab.href}
              href={tab.href}
              aria-current={active ? "page" : undefined}
              className={`flex min-h-11 shrink-0 touch-manipulation items-center border-b-2 px-3 text-sm font-semibold transition-colors motion-reduce:transition-none ${
                active ? "border-accent text-accent" : "border-transparent text-fg/70 hover:text-fg"
              }`}
            >
              {tab.label}
            </Link>
          );
        })}
      </nav>
    </div>
  );
}
