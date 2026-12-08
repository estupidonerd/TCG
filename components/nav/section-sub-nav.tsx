"use client";

import { usePathname } from "next/navigation";
import { usePackOpening } from "@/components/providers/pack-opening-provider";
import { SubNav, type SubNavItem } from "./sub-nav";

type Section = { label: string; items: SubNavItem[] };

// Secciones del menú principal que tienen subpestañas. El segundo renglón
// aparece SOLO en las rutas exactas de sus pestañas (las pantallas de lista):
// no en crear o editar un mazo ni en el detalle de una carta, que siguen a
// pantalla completa. Para sumar otra sección (por ejemplo Arcade), se agrega
// aquí con sus pestañas.
const SECTIONS: Section[] = [
  {
    label: "Secciones de tu colección",
    items: [
      { href: "/coleccion", label: "Colección" },
      { href: "/canjear", label: "Canjear" },
      { href: "/mazos", label: "Mazos" },
    ],
  },
];

export function SectionSubNav() {
  const pathname = usePathname();
  const { isOpeningPack } = usePackOpening();

  // Mientras se abre un sobre (en Canjear) el segundo renglón no se muestra.
  if (isOpeningPack) return null;

  const section = SECTIONS.find((s) => s.items.some((item) => item.href === pathname));
  if (!section) return null;

  return <SubNav items={section.items} label={section.label} />;
}
