"use client";

import { usePathname } from "next/navigation";
import { usePackOpening } from "@/components/providers/pack-opening-provider";
import { useChallenges } from "@/components/providers/challenges-provider";
import { SeasonDot } from "@/components/challenges/seasons/season-dot";
import { DailyTabDot, WeeklyTabDot } from "@/components/challenges/tab-dots";
import { PacksDot } from "@/components/canjear/packs-dot";
import { ARCADE_BASE, arcadePath } from "@/lib/challenges/routes";
import { enabledTabs, hasAnyTab } from "@/lib/challenges/types";
import { SubNav, isSubNavItemActive, type SubNavItem } from "./sub-nav";

// parentHref: el enlace del menú principal del que cuelga el submenú (de ahí
// baja el conector).
type Section = { label: string; parentHref: string; items: SubNavItem[] };

// Secciones del menú principal que tienen subpestañas. El segundo renglón
// aparece en las rutas de sus pestañas y en las que cada pestaña declare con
// alsoActiveOn (crear y editar un mazo cuentan como «Mazos»); no en el detalle
// de una carta. Para sumar otra sección fija, se agrega aquí con sus pestañas.
// La de los retos no está aquí porque su nombre y sus pestañas activas vienen de
// la base: se arma abajo, dentro del componente.
// Las subpestañas de Arcade que avisan con un puntico cuando tienen algo pendiente.
const ARCADE_DOTS = { daily: <DailyTabDot />, weekly: <WeeklyTabDot />, season: <SeasonDot /> } as const;

const SECTIONS: Section[] = [
  {
    label: "Secciones de tu colección",
    parentHref: "/coleccion",
    items: [
      { href: "/coleccion", label: "Mis cartas" },
      { href: "/canjear", label: "Canjear", dot: <PacksDot small /> },
      { href: "/mazos", label: "Mazos", alsoActiveOn: ["/mazos/"] },
    ],
  },
];

export function SectionSubNav() {
  const pathname = usePathname();
  const { isOpeningPack } = usePackOpening();
  const challenges = useChallenges();

  // Mientras se abre un sobre (en Canjear) el segundo renglón no se muestra.
  if (isOpeningPack) return null;

  const sections: Section[] = hasAnyTab(challenges)
    ? [
        ...SECTIONS,
        {
          label: `Secciones de ${challenges.label}`,
          parentHref: ARCADE_BASE,
          items: enabledTabs(challenges.enabled).map((t) => ({
            href: arcadePath(t.path),
            label: t.label,
            // Diario, Semanal y Temporada llevan su propio puntico cuando hay algo pendiente.
            dot: t.slot === "daily" || t.slot === "weekly" || t.slot === "season" ? ARCADE_DOTS[t.slot] : undefined,
          })),
        },
      ]
    : SECTIONS;

  const section = sections.find((s) => s.items.some((item) => isSubNavItemActive(item, pathname)));
  if (!section) return null;

  return <SubNav items={section.items} label={section.label} parentHref={section.parentHref} />;
}
