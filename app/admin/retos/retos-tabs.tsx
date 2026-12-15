"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";

// Para agregar una pestaña: suma una entrada aquí y crea su carpeta dentro de
// app/admin/retos/ con su page.tsx.
const TABS = [
  { href: "/admin/retos/banners", label: "Banners" },
  { href: "/admin/retos/pestanas", label: "Pestañas activas" },
  { href: "/admin/retos/diario", label: "Diario" },
  { href: "/admin/retos/semana", label: "Semana" },
  { href: "/admin/retos/forja", label: "Forja" },
  { href: "/admin/retos/tienda", label: "Tienda" },
  { href: "/admin/retos/legendaria", label: "Ciclo" },
  { href: "/admin/retos/temporada", label: "Temporada" },
];

export function RetosTabs() {
  const pathname = usePathname();

  return (
    <nav aria-label="Secciones de los retos" className="flex flex-wrap gap-x-2 border-b border-line">
      {TABS.map((tab) => {
        const active = pathname === tab.href || pathname.startsWith(`${tab.href}/`);
        return (
          <Link
            key={tab.href}
            href={tab.href}
            aria-current={active ? "page" : undefined}
            className={`-mb-px flex min-h-11 touch-manipulation items-center border-b-2 px-3 text-sm font-semibold transition-colors motion-reduce:transition-none ${
              active ? "border-accent text-accent" : "border-transparent text-fg/70 hover:text-fg"
            }`}
          >
            {tab.label}
          </Link>
        );
      })}
    </nav>
  );
}
