"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { useMedals } from "@/components/providers/medal-provider";
import { MedalIconOrGeneric } from "./medal-icon";
import { isSilhouette, titleFrame } from "@/lib/medals/tint";

// El botón de las medallas en el encabezado, entre el saldo y el avatar: un enlace a /medallas (sin hoja ni ventana) del
// mismo alto y estilo que el chip de monedas. Muestra la medalla destacada o, si no eligió, la última que consiguió. Si
// todavía no tiene ninguna (o la consulta falla) muestra el ícono genérico en gris: nunca nombra ni cuenta las que no ganó.
export function MedalChip() {
  const { header } = useMedals();
  const pathname = usePathname();
  const onPage = pathname === "/medallas";
  // Con título, el círculo lleva su fondo y un borde de 2 px; estar en /medallas se marca entonces con un anillo.
  const frame = titleFrame(header);
  const silhouette = Boolean(header?.icon_url) && isSilhouette(header);

  return (
    <Link
      href="/medallas"
      aria-label={header ? `Ver tus medallas (${header.name})` : "Ver tus medallas"}
      aria-current={onPage ? "page" : undefined}
      className={`relative after:absolute after:-inset-1.5 inline-flex h-9 min-w-9 touch-manipulation items-center justify-center rounded-full px-2 text-sm text-fg transition-colors hover:text-accent ${
        frame
          ? `border-2 ${onPage ? "ring-2 ring-accent ring-offset-2 ring-offset-page" : ""}`
          : `border hover:border-accent ${header?.icon_url && !silhouette ? "bg-medal-tile" : "bg-surface"} ${onPage ? "border-accent" : "border-line-strong"}`
      }`}
      style={frame ?? undefined}
    >
      {/* Mismo tamaño que el ícono de la moneda del saldo (1,1 em). La imagen va sin recorte ni bordes: solo la píldora es redonda. */}
      <MedalIconOrGeneric src={header?.icon_url} silhouette={silhouette} className="h-[1.1em] w-[1.1em]" />
    </Link>
  );
}
