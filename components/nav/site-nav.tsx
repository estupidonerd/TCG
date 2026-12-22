"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { useUser } from "@/components/providers/user-provider";
import { useChallenges } from "@/components/providers/challenges-provider";
import { ARCADE_BASE } from "@/lib/challenges/routes";
import { hasAnyTab } from "@/lib/challenges/types";
import { RetosDot } from "@/components/challenges/daily/daily-dot";
import { TradeBadge } from "./trade-badge";
import { PacksDot } from "@/components/canjear/packs-dot";

// Duelos todavía es "próximamente": la página /duelos sigue existiendo, solo
// no aparece en el menú. Para volver a mostrarlo, cambia esto a true.
const SHOW_DUELS = false;

// El elemento de Arcade se suma abajo con el nombre que viene de la
// base (game_settings.challenges_tab_label), nunca escrito aquí, y solo si hay
// al menos una subpestaña activa.
//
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
  const challenges = useChallenges();

  // /admin tiene su propia nav (AdminNav) en flujo normal, arriba de todo
  // -- este nav flotante se superponía con ella. El panel de admin no
  // necesita el menú de navegación del jugador.
  if (loading || !user || pathname.startsWith("/admin")) return null;

  // Los retos van justo después de Colección.
  const links = [...LINKS];
  if (hasAnyTab(challenges)) links.splice(1, 0, { href: ARCADE_BASE, label: challenges.label });

  return (
    <nav className="flex flex-wrap gap-x-4 gap-y-1 text-sm font-semibold">
      {links.map((link) => {
        const active = isActive(link.href, pathname);
        return (
          <Link
            key={link.href}
            href={link.href}
            data-nav-href={link.href}
            className={`inline-flex items-center ${
              active
                ? "text-accent underline underline-offset-2"
                : "text-fg/70 hover:text-accent"
            }`}
          >
            {link.label}
            {link.href === "/coleccion" && <PacksDot />}
            {link.href === "/intercambios" && <TradeBadge />}
            {link.href === ARCADE_BASE && (challenges.enabled.daily || challenges.enabled.weekly || challenges.enabled.season) && (
              <RetosDot daily={challenges.enabled.daily} weekly={challenges.enabled.weekly} season={challenges.enabled.season} />
            )}
          </Link>
        );
      })}
    </nav>
  );
}
