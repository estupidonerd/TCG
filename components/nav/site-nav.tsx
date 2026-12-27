"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { PATHS } from "@/lib/nav/routes";
import { activeSectionId } from "@/lib/nav/sections";
import { HomeIcon, type HomeIconImage } from "./home-icon";
import { useNav } from "./nav-provider";
import { NoticeDot } from "./notice-dot";

// La barra de escritorio (desde 768 px): Home y las cuatro secciones. Cada enlace mide 44 px de alto al tocarlo
// (la zona crece hacia arriba con ::after, sin mover el texto ni el conector de las subpestañas).
export function SiteNav({ homeIcon }: { homeIcon: HomeIconImage }) {
  const pathname = usePathname();
  const { sections, notices } = useNav();
  const current = activeSectionId(pathname);

  return (
    <nav aria-label="Menú principal" className="hidden items-center gap-x-5 text-sm font-semibold md:flex">
      <Link
        href={PATHS.home}
        aria-label="Inicio"
        className="inline-flex h-11 w-11 shrink-0 touch-manipulation items-center justify-center rounded-lg"
      >
        <HomeIcon {...homeIcon} />
      </Link>
      {sections.map((section) => {
        const active = current === section.id;
        const dot = notices.sections[section.id];
        return (
          <Link
            key={section.id}
            href={section.href}
            data-nav-href={section.href}
            aria-current={active ? "true" : undefined}
            className={`relative inline-flex items-center whitespace-nowrap after:absolute after:-inset-x-2 after:-top-6 after:bottom-0 ${
              active ? "text-accent underline underline-offset-2" : "text-fg/70 hover:text-accent"
            }`}
          >
            {section.label}
            {dot && <NoticeDot label={dot} className="ml-1.5 h-2.5 w-2.5" />}
          </Link>
        );
      })}
    </nav>
  );
}
