"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";

const TABS = [
  { href: "/admin/sobres-automaticos/reglas", label: "Reglas" },
  { href: "/admin/sobres-automaticos/jugadores", label: "Jugadores" },
  // Los Patreons se manejan en su propia pantalla (grupo Comunidad).
  { href: "/admin/patreon", label: "Patreons ↗" },
  { href: "/admin/sobres-automaticos/masivo", label: "Masivo por correos" },
];

export function SobresTabs() {
  const pathname = usePathname();

  return (
    <nav aria-label="Secciones de sobres automáticos" className="flex flex-wrap gap-2 border-b border-marca-noche/10">
      {TABS.map((tab) => {
        const active = pathname === tab.href;
        return (
          <Link
            key={tab.href}
            href={tab.href}
            aria-current={active ? "page" : undefined}
            className={`-mb-px touch-manipulation border-b-2 px-3 py-2 text-sm font-semibold transition-colors ${
              active ? "border-marca-violeta text-marca-violeta" : "border-transparent text-marca-noche/70 hover:text-marca-noche"
            }`}
          >
            {tab.label}
          </Link>
        );
      })}
    </nav>
  );
}
