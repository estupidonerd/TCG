"use client";

import { useCallback, useState } from "react";
import { CoinAmount } from "@/components/coins/coin-amount";
import { CoinHistorySheet } from "@/components/coins/coin-history-sheet";
import { useWallet } from "@/components/providers/wallet-provider";

// Chip del encabezado con el saldo. Al tocarlo abre la hoja con el historial.
// Mientras no haya monedas (o la consulta no responda) muestra 0 con el ícono por
// defecto: nunca se ve roto ni vacío.
export function CoinChip() {
  const { balance, refresh } = useWallet();
  const [open, setOpen] = useState(false);
  const close = useCallback(() => setOpen(false), []);

  return (
    <>
      <button
        type="button"
        onClick={() => {
          refresh();
          setOpen(true);
        }}
        aria-haspopup="dialog"
        aria-label="Ver tu saldo y tus movimientos"
        className="relative after:absolute after:-inset-1.5 inline-flex h-9 min-w-[3.25rem] touch-manipulation items-center justify-center rounded-full border border-line-strong bg-surface px-3 text-sm font-bold text-fg transition-colors hover:border-accent hover:text-accent"
      >
        <CoinAmount amount={balance} />
      </button>
      {open && <CoinHistorySheet onClose={close} />}
    </>
  );
}
