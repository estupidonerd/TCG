"use client";

import { usePathname } from "next/navigation";
import { usePackOpening } from "@/components/providers/pack-opening-provider";

// El pie del sitio, fuera del admin y de la impresión. Son enlaces normales (carga completa) a propósito: el diseño raíz
// decide al cargar si dibuja el menú del juego, y para las páginas legales puede que no.
// blocked: la pantalla de aviso de Cerrado (oscura). closed: el juego está en modo Cerrado.
// En /login los enlaces ya van en la frase de debajo de los botones: el pie sale solo con el juego cerrado, cuando no
// hay botones ni frase (y la pantalla es oscura).
export function SiteFooter({ blocked = false, closed = false }: { blocked?: boolean; closed?: boolean }) {
  const pathname = usePathname();
  const { isOpeningPack } = usePackOpening();
  if (isOpeningPack || pathname.startsWith("/admin") || pathname.startsWith("/imprimir")) return null;
  if (pathname === "/login" && !closed) return null;
  const dark = blocked || pathname === "/login";

  const link = "underline underline-offset-2";
  return (
    <footer
      className={`flex flex-wrap items-center justify-center gap-x-2 gap-y-1 px-4 py-4 text-sm print:hidden ${
        dark ? "border-t border-[var(--dialog-line)] bg-marca-noche text-white/70" : "text-muted"
      }`}
    >
      <a href="/terminos" className={link}>
        Términos
      </a>
      <span aria-hidden="true">·</span>
      <a href="/privacidad" className={link}>
        Privacidad
      </a>
    </footer>
  );
}
