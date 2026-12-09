"use client";

import { useWallet } from "@/components/providers/wallet-provider";

// Cifra con separador de miles (es-CO: 1.234), sin signo.
export function formatCoins(amount: number): string {
  return new Intl.NumberFormat("es-CO").format(Math.abs(Math.trunc(amount)));
}

// EL componente de moneda: la cifra con separador de miles seguida del ícono, sin
// ningún nombre. Se usa en TODAS partes donde aparezca una cifra de la moneda (el
// chip del encabezado, el historial, el panel del admin y lo que venga: tienda,
// premios...). Nada más escribe estas cifras a mano.
//
// - showSign: antepone + o − (para movimientos del historial). El signo va como
//   texto y se lee en voz alta: «más 50» / «menos 70».
// - iconUrl: para mostrar la moneda de otro contexto (la vista previa del admin);
//   por defecto usa el ícono del juego (el que subió el admin o el de por defecto).
export function CoinAmount({
  amount,
  showSign = false,
  iconUrl,
  className = "",
}: {
  amount: number;
  showSign?: boolean;
  iconUrl?: string;
  className?: string;
}) {
  const wallet = useWallet();
  const icon = iconUrl ?? wallet.iconUrl;
  const sign = showSign ? (amount > 0 ? "+" : amount < 0 ? "−" : "") : "";
  const spoken = showSign ? (amount > 0 ? "más " : amount < 0 ? "menos " : "") : "";

  return (
    <span className={`inline-flex items-center gap-1 tabular-nums ${className}`}>
      <span aria-hidden="true">
        {sign}
        {formatCoins(amount)}
      </span>
      <span className="sr-only">
        {spoken}
        {formatCoins(amount)}
      </span>
      {/* eslint-disable-next-line @next/next/no-img-element -- ícono pequeño que puede ser SVG subido por el admin */}
      <img src={icon} alt="" aria-hidden="true" className="h-[1.1em] w-[1.1em] shrink-0 object-contain" />
    </span>
  );
}
