"use client";

import { usePathname } from "next/navigation";
import { useUser } from "@/components/providers/user-provider";
import { SiteNav } from "./site-nav";
import { SectionSubNav } from "./section-sub-nav";
import { UserMenu } from "@/components/auth/user-menu";
import { CoinChip } from "@/components/coins/coin-chip";
import { MedalChip } from "@/components/medals/medal-chip";

// Antes SiteNav y UserMenu eran dos <div> "fixed" flotando sobre el
// contenido, y cada página tenía que adivinar cuánto padding-top necesitaba
// para no quedar tapada -- ese número variaba según cuánto ocupaba el nav
// (que además renderiza distinto entre navegadores), y en Safari terminaba
// solapado. Este header ocupa espacio real en el flujo del documento
// (position: sticky, no fixed), así que el resto de la página cae debajo
// sola, sin adivinar nada ni depender del navegador.
export function SiteHeader() {
  const { user, loading } = useUser();
  const pathname = usePathname();

  // /admin tiene su propia nav (AdminNav) -- este header es solo para las
  // rutas de jugador. /baneado tampoco lo muestra: un jugador baneado no
  // tiene que ver links a ninguna otra parte de la app, solo el botón de
  // cerrar sesión que ya tiene esa pantalla.
  if (loading || !user || pathname.startsWith("/admin") || pathname === "/baneado") return null;

  return (
    <header className="sticky top-0 z-40 flex flex-col gap-1.5 border-b border-fg/5 bg-page px-4 py-3 [padding-left:max(1rem,env(safe-area-inset-left))] [padding-right:max(1rem,env(safe-area-inset-right))] [padding-top:max(0.75rem,env(safe-area-inset-top))] print:hidden sm:px-6">
      <div className="flex items-center justify-between gap-3">
        <SiteNav />
        {/* Saldo, medalla y avatar. En pantallas muy angostas (360 px) la separación baja a 6 px para que el nav conserve su
            espacio; nada se quita. */}
        <div className="flex shrink-0 items-center gap-1.5 sm:gap-2">
          <CoinChip />
          <MedalChip />
          <UserMenu />
        </div>
      </div>
      {/* Segundo renglón: subpestañas de la sección (solo en sus listas). */}
      <SectionSubNav />
    </header>
  );
}
