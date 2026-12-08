"use client";

import { usePathname } from "next/navigation";
import { usePackOpening } from "@/components/providers/pack-opening-provider";
import { SubNav, isSubNavItemActive, type SubNavItem } from "./sub-nav";

// parentHref: el enlace del menú principal del que cuelga el submenú (de ahí
// baja el conector).
type Section = { label: string; parentHref: string; items: SubNavItem[] };

// Secciones del menú principal que tienen subpestañas. El segundo renglón
// aparece en las rutas de sus pestañas y en las que cada pestaña declare con
// alsoActiveOn (crear y editar un mazo cuentan como «Mazos»); no en el detalle
// de una carta. Para sumar otra sección (por ejemplo Arcade), se agrega aquí
// con sus pestañas.
const SECTIONS: Section[] = [
  {
    label: "Secciones de tu colección",
    parentHref: "/coleccion",
    items: [
      { href: "/coleccion", label: "Mis cartas" },
      { href: "/canjear", label: "Canjear" },
      { href: "/mazos", label: "Mazos", alsoActiveOn: ["/mazos/"] },
    ],
  },
];

export function SectionSubNav() {
  const pathname = usePathname();
  const { isOpeningPack } = usePackOpening();

  // Mientras se abre un sobre (en Canjear) el segundo renglón no se muestra.
  if (isOpeningPack) return null;

  const section = SECTIONS.find((s) => s.items.some((item) => isSubNavItemActive(item, pathname)));
  if (!section) return null;

  return <SubNav items={section.items} label={section.label} parentHref={section.parentHref} />;
}
