"use client";

import { usePathname } from "next/navigation";
import { usePackOpening } from "@/components/providers/pack-opening-provider";
import { isTabActive } from "@/lib/nav/sections";
import { useNav } from "./nav-provider";
import { CountBadge, NoticeDot } from "./notice-dot";
import { SubNav } from "./sub-nav";

// El segundo renglón: las pestañas de la sección donde se está. Aparece en las rutas de sus pestañas (no en el detalle
// de una carta).
export function SectionSubNav() {
  const pathname = usePathname();
  const { isOpeningPack } = usePackOpening();
  const { sections, notices } = useNav();

  // Mientras se abre un sobre el segundo renglón no se muestra.
  if (isOpeningPack) return null;

  const section = sections.find((s) => s.tabs.some((tab) => isTabActive(tab, pathname)));
  if (!section) return null;

  const items = section.tabs.map((tab) => {
    const text = notices.tabs[tab.id];
    return {
      href: tab.href,
      label: tab.label,
      alsoActiveOn: tab.activeOn,
      dot: !text ? undefined : tab.id === "intercambios" ? (
        <CountBadge count={notices.counts.intercambios} label={text} />
      ) : (
        <NoticeDot label={text} />
      ),
    };
  });

  return <SubNav items={items} label={`Secciones de ${section.label}`} parentHref={section.href} />;
}
