"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";

export type SubNavItem = { href: string; label: string };

// Menú de segundo renglón: va justo debajo del menú principal, con su mismo
// estilo (enlaces de texto, el activo en violeta y subrayado) pero más
// compacto. Reutilizable para cualquier sección con subpestañas; cada
// subpestaña es una URL propia y queda marcada solo en esa ruta exacta.
export function SubNav({ items, label }: { items: SubNavItem[]; label: string }) {
  const pathname = usePathname();

  return (
    <nav aria-label={label} className="flex flex-wrap gap-x-4 gap-y-1 text-xs font-semibold sm:text-sm">
      {items.map((item) => {
        const active = pathname === item.href;
        return (
          <Link
            key={item.href}
            href={item.href}
            aria-current={active ? "page" : undefined}
            className={`inline-flex min-h-6 items-center touch-manipulation ${
              active
                ? "text-marca-violeta underline underline-offset-2"
                : "text-marca-noche/60 hover:text-marca-violeta"
            }`}
          >
            {item.label}
          </Link>
        );
      })}
    </nav>
  );
}
