"use client";

import { usePathname } from "next/navigation";
import { useUser } from "@/components/providers/user-provider";
import { PATHS } from "@/lib/nav/routes";
import { SiteNav } from "./site-nav";
import { MobileMenu } from "./mobile-menu";
import { SectionSubNav } from "./section-sub-nav";
import { UserMenu } from "@/components/auth/user-menu";
import { CoinChip } from "@/components/coins/coin-chip";
import { MedalChip } from "@/components/medals/medal-chip";
import type { HomeIconImage } from "./home-icon";

// Saldo, medalla y avatar. En pantallas muy angostas (360 px) la separación baja a 6 px.
function Chips() {
  return (
    <div className="ml-auto flex shrink-0 items-center gap-1.5 sm:gap-2">
      <CoinChip />
      <MedalChip />
      <UserMenu />
    </div>
  );
}

const SAFE_AREA =
  "[padding-left:max(1rem,env(safe-area-inset-left))] [padding-right:max(1rem,env(safe-area-inset-right))]";

// El encabezado ocupa espacio real en el flujo del documento (sticky, no fixed): el resto de la página cae debajo sola.
export function SiteHeader({ homeIcon }: { homeIcon: HomeIconImage }) {
  const { user, loading } = useUser();
  const pathname = usePathname();

  // /admin tiene su propia nav (AdminNav). /baneado tampoco lo muestra: ahí solo está el botón de cerrar sesión.
  if (loading || !user || pathname.startsWith("/admin") || pathname === "/baneado") return null;

  // El Home no tiene menú (las tarjetas son la navegación): solo el saldo, la medalla y el avatar, sin barra de fondo.
  if (pathname === PATHS.home) {
    return (
      <header
        className={`relative z-40 flex py-2 print:hidden sm:px-6 [padding-top:max(0.5rem,env(safe-area-inset-top))] ${SAFE_AREA}`}
      >
        <Chips />
      </header>
    );
  }

  return (
    <header
      className={`sticky top-0 z-40 flex flex-col gap-3 md:gap-1.5 border-b border-fg/5 bg-page py-3 print:hidden sm:px-6 [padding-top:max(0.75rem,env(safe-area-inset-top))] ${SAFE_AREA}`}
    >
      <div className="flex items-center gap-3">
        <MobileMenu homeIcon={homeIcon} />
        <SiteNav homeIcon={homeIcon} />
        <Chips />
      </div>
      {/* Segundo renglón: las pestañas de la sección. */}
      <SectionSubNav />
    </header>
  );
}
