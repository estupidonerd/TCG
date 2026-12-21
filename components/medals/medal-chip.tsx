"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { useMedals } from "@/components/providers/medal-provider";
import { MedalIconOrGeneric } from "./medal-icon";

// El botón de las medallas en el encabezado, entre el saldo y el avatar: un enlace a /medallas (sin hoja ni ventana) del
// mismo alto y estilo que el chip de monedas. Muestra la medalla destacada o, si no eligió, la última que consiguió. Si
// todavía no tiene ninguna (o la consulta falla) muestra el ícono genérico en gris: nunca nombra ni cuenta las que no ganó.
export function MedalChip() {
  const { header } = useMedals();
  const pathname = usePathname();
  const onPage = pathname === "/medallas";

  return (
    <Link
      href="/medallas"
      aria-label="Ver tus medallas"
      aria-current={onPage ? "page" : undefined}
      className={`inline-flex h-9 min-w-9 touch-manipulation items-center justify-center rounded-full border bg-surface px-2 text-sm text-fg transition-colors hover:border-accent hover:text-accent ${
        onPage ? "border-accent" : "border-line-strong"
      }`}
    >
      {/* Mismo tamaño que el ícono de la moneda del saldo (1,1 em). La imagen va sin recorte ni bordes: solo la píldora es redonda. */}
      <MedalIconOrGeneric src={header?.icon_url} className="h-[1.1em] w-[1.1em]" />
    </Link>
  );
}
