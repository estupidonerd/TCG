"use client";

import { useEffect, useRef, useState } from "react";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { PATHS } from "@/lib/nav/routes";
import { activeSectionId } from "@/lib/nav/sections";
import { HomeIcon, type HomeIconImage } from "./home-icon";
import { useNav } from "./nav-provider";
import { NoticeDot } from "./notice-dot";

// El menú de celular (menos de 768 px): un botón que abre Home y las cuatro secciones. El botón muestra punto rojo si
// alguna sección lo tiene.
export function MobileMenu({ homeIcon }: { homeIcon: HomeIconImage }) {
  const pathname = usePathname();
  const { sections, notices } = useNav();
  const current = activeSectionId(pathname);
  const [open, setOpen] = useState(false);
  const ref = useRef<HTMLDivElement>(null);
  const button = useRef<HTMLButtonElement>(null);

  useEffect(() => setOpen(false), [pathname]);

  useEffect(() => {
    if (!open) return;
    const onPointerDown = (event: PointerEvent) => {
      if (ref.current && !ref.current.contains(event.target as Node)) setOpen(false);
    };
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key !== "Escape") return;
      setOpen(false);
      button.current?.focus();
    };
    document.addEventListener("pointerdown", onPointerDown);
    document.addEventListener("keydown", onKeyDown);
    return () => {
      document.removeEventListener("pointerdown", onPointerDown);
      document.removeEventListener("keydown", onKeyDown);
    };
  }, [open]);

  const item = (active: boolean) =>
    `flex min-h-11 touch-manipulation items-center gap-3 rounded-lg px-3 text-base font-semibold ${
      active ? "bg-accent/10 text-accent" : "text-fg hover:bg-fg/5"
    }`;

  return (
    <div ref={ref} className="relative md:hidden">
      <button
        ref={button}
        type="button"
        onClick={() => setOpen((value) => !value)}
        aria-expanded={open}
        aria-controls="menu-movil"
        aria-label={notices.menu ? `Menú. ${notices.menu}` : "Menú"}
        className="relative inline-flex h-11 w-11 touch-manipulation items-center justify-center rounded-lg text-fg hover:bg-fg/5"
      >
        <svg aria-hidden="true" viewBox="0 0 20 20" className="h-6 w-6">
          <path
            d={open ? "M5 5l10 10M15 5L5 15" : "M3 6h14M3 10h14M3 14h14"}
            fill="none"
            stroke="currentColor"
            strokeWidth="2"
            strokeLinecap="round"
          />
        </svg>
        {notices.menu && (
          <span aria-hidden="true" data-menu-dot="" className="absolute right-1 top-1 h-2.5 w-2.5 rounded-full border-2 border-page bg-primary" />
        )}
      </button>

      {open && (
        <nav
          id="menu-movil"
          aria-label="Menú principal"
          className="absolute left-0 top-full z-50 mt-2 flex w-56 flex-col gap-1 rounded-lg border border-line bg-page p-2 shadow-lg"
        >
          <Link href={PATHS.home} onClick={() => setOpen(false)} className={item(pathname === PATHS.home)}>
            <HomeIcon {...homeIcon} />
            Inicio
          </Link>
          {sections.map((section) => {
            const dot = notices.sections[section.id];
            return (
              <Link
                key={section.id}
                href={section.href}
                onClick={() => setOpen(false)}
                aria-current={current === section.id ? "true" : undefined}
                className={item(current === section.id)}
              >
                {section.label}
                {dot && <NoticeDot label={dot} className="ml-auto h-2.5 w-2.5" />}
              </Link>
            );
          })}
        </nav>
      )}
    </div>
  );
}
