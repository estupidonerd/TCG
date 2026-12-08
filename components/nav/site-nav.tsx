"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { useUser } from "@/components/providers/user-provider";
import { TradeBadge } from "./trade-badge";

// Duelos todavía es "próximamente": la página /duelos sigue existiendo, solo
// no aparece en el menú. Para volver a mostrarlo, cambia esto a true.
const SHOW_DUELS = false;

// Mazos y Canjear ya no están en el menú: son subpestañas de Colección en el
// segundo renglón (components/nav/section-sub-nav.tsx), con sus mismas rutas
// de siempre.
const LINKS = [
  { href: "/coleccion", label: "Colección" },
  ...(SHOW_DUELS ? [{ href: "/duelos", label: "Duelos" }] : []),
  { href: "/intercambios", label: "Intercambios" },
  { href: "/contactos", label: "Amigos" },
  { href: "/imprimir", label: "Imprimir" },
];

// "Colección" queda marcado en sus tres pestañas (/coleccion, /mazos,
// /canjear), en el detalle de carta (/coleccion/[slug]) y al crear o editar
// un mazo (/mazos/...).
const COLLECTION_SECTION = ["/coleccion", "/mazos", "/canjear"];

function isActive(href: string, pathname: string) {
  const prefixes = href === "/coleccion" ? COLLECTION_SECTION : [href];
  return prefixes.some((p) => pathname === p || pathname.startsWith(`${p}/`));
}

// Nav mínima para las rutas que requieren sesión. Sin esto no había forma
// de llegar a /canjear (y al resto) más que escribiendo la URL a mano.
export function SiteNav() {
  const { user, loading } = useUser();
  const pathname = usePathname();

  // /admin tiene su propia nav (AdminNav) en flujo normal, arriba de todo
  // -- este nav flotante se superponía con ella. El panel de admin no
  // necesita el menú de navegación del jugador.
  if (loading || !user || pathname.startsWith("/admin")) return null;

  return (
    <nav className="flex flex-wrap gap-x-4 gap-y-1 text-sm font-semibold">
      {LINKS.map((link) => {
        const active = isActive(link.href, pathname);
        return (
          <Link
            key={link.href}
            href={link.href}
            data-nav-href={link.href}
            className={`inline-flex items-center ${
              active
                ? "text-marca-violeta underline underline-offset-2"
                : "text-marca-noche/70 hover:text-marca-violeta"
            }`}
          >
            {link.label}
            {link.href === "/intercambios" && <TradeBadge />}
          </Link>
        );
      })}
    </nav>
  );
}
