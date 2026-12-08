"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { usePackOpening } from "@/components/providers/pack-opening-provider";

const TABS = [
  { href: "/coleccion", label: "Colección" },
  { href: "/mazos", label: "Mazos" },
  { href: "/canjear", label: "Canjear" },
];

// Pestañas de la sección Colección. Solo van en las tres pantallas de lista
// (/coleccion, /mazos, /canjear); el detalle de carta y la creación o edición
// de un mazo siguen a pantalla completa, sin pestañas. Mientras se abre un
// sobre en Canjear no se muestran: ese momento es a pantalla completa (por
// eso el margen va dentro de este componente y desaparece con él).
export function CollectionTabs({ className = "" }: { className?: string }) {
  const pathname = usePathname();
  const { isOpeningPack } = usePackOpening();
  if (isOpeningPack) return null;

  return (
    <nav aria-label="Secciones de tu colección" className={`mx-auto w-full max-w-3xl ${className}`}>
      <div className="flex gap-1 rounded-xl border border-marca-noche/10 bg-white p-1">
        {TABS.map((tab) => {
          const active = pathname === tab.href;
          return (
            <Link
              key={tab.href}
              href={tab.href}
              aria-current={active ? "page" : undefined}
              className={`flex-1 touch-manipulation rounded-lg px-3 py-2 text-center text-sm font-semibold transition-colors ${
                active
                  ? "bg-marca-violeta text-marca-claro"
                  : "text-marca-noche/70 hover:text-marca-violeta"
              }`}
            >
              {tab.label}
            </Link>
          );
        })}
      </div>
    </nav>
  );
}
