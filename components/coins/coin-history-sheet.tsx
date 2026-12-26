"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { CoinAmount } from "@/components/coins/coin-amount";
import { useWallet } from "@/components/providers/wallet-provider";
import { createClient } from "@/lib/supabase/client";
import type { CoinHistoryPage, CoinMovement } from "@/lib/supabase/types";

const PAGE_SIZE = 30;

// Fecha y hora del movimiento, en hora de Colombia (la del juego).
const dateFormat = new Intl.DateTimeFormat("es-CO", {
  timeZone: "America/Bogota",
  day: "numeric",
  month: "short",
  hour: "numeric",
  minute: "2-digit",
});

// Hoja con el historial de movimientos del jugador (get_my_coin_history). En
// celular sube desde abajo y ocupa casi todo el ancho; en pantallas grandes es
// una ventana centrada. Mobile-first.
export function CoinHistorySheet({ onClose }: { onClose: () => void }) {
  const { balance, items: objects } = useWallet();
  const [movements, setMovements] = useState<CoinMovement[]>([]);
  const [nextBefore, setNextBefore] = useState<number | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(false);
  const closeRef = useRef<HTMLButtonElement>(null);

  const load = useCallback(async (before: number | null) => {
    setLoading(true);
    setError(false);
    const supabase = createClient();
    const { data, error: rpcError } = await supabase.rpc("get_my_coin_history", {
      p_limit: PAGE_SIZE,
      p_before: before,
    });
    setLoading(false);
    if (rpcError || !data) {
      setError(true);
      return;
    }
    const page = data as CoinHistoryPage;
    setMovements((prev) => (before === null ? page.items : [...prev, ...page.items]));
    setNextBefore(page.next_before);
  }, []);

  useEffect(() => {
    void load(null);
  }, [load]);

  // Escape cierra, el fondo no se desplaza mientras está abierta y el foco
  // empieza en «Cerrar».
  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      if (event.key === "Escape") onClose();
    };
    document.addEventListener("keydown", onKey);
    const previousOverflow = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    closeRef.current?.focus();
    return () => {
      document.removeEventListener("keydown", onKey);
      document.body.style.overflow = previousOverflow;
    };
  }, [onClose]);

  const owned = objects.filter((item) => item.quantity > 0);

  return createPortal(
    <div className="fixed inset-0 z-[60] flex items-end justify-center bg-marca-noche/60 sm:items-center sm:p-4" onClick={onClose}>
      <div
        role="dialog"
        aria-modal="true"
        aria-labelledby="historial-saldo-titulo"
        onClick={(event) => event.stopPropagation()}
        className="flex max-h-[85svh] w-full flex-col overflow-hidden rounded-t-2xl bg-surface-raised text-fg shadow-xl sm:max-w-md sm:rounded-2xl"
      >
        <div className="flex items-start justify-between gap-3 border-b border-line px-5 pb-3 pt-4">
          <div className="flex flex-col gap-1">
            <h2 id="historial-saldo-titulo" className="text-lg">
              Tus movimientos
            </h2>
            <p className="flex items-center gap-2 text-sm text-muted">
              Tu saldo
              <CoinAmount amount={balance} className="text-base font-bold text-fg" />
            </p>
          </div>
          <button
            ref={closeRef}
            type="button"
            onClick={onClose}
            className="touch-manipulation rounded-full border border-line-strong px-3 py-1.5 text-sm font-semibold text-fg hover:border-accent hover:text-accent"
          >
            Cerrar
          </button>
        </div>

        <div className="flex flex-col gap-4 overflow-y-auto px-5 py-4 [padding-bottom:max(1rem,env(safe-area-inset-bottom))]">
          {owned.length > 0 && (
            <div className="flex flex-col gap-2">
              <p id="historial-objetos" className="text-sm font-semibold text-fg">
                Objetos
              </p>
              <ul className="flex flex-wrap gap-2" aria-labelledby="historial-objetos">
                {owned.map((item) => (
                  <li
                    key={item.item_key}
                    className="rounded-full border border-line bg-surface px-3 py-1 text-xs text-fg"
                  >
                    {item.label}: {item.quantity}
                    {item.max_quantity !== null && ` de ${item.max_quantity}`}
                  </li>
                ))}
              </ul>
            </div>
          )}

          {error && (
            <p role="alert" className="rounded border border-danger/40 bg-danger/10 px-3 py-2 text-sm text-danger">
              No se pudo cargar tu historial. Intenta de nuevo.
            </p>
          )}

          {movements.length === 0 && !loading && !error && (
            <p className="py-6 text-center text-sm text-muted">Todavía no tienes movimientos.</p>
          )}

          {movements.length > 0 && (
            <ul className="flex flex-col divide-y divide-line">
              {movements.map((movement) => (
                <li key={movement.id} className="flex items-center justify-between gap-3 py-2.5">
                  <div className="min-w-0">
                    <p className="truncate text-sm font-semibold text-fg">{movement.label}</p>
                    <p className="text-xs text-muted">{dateFormat.format(new Date(movement.created_at))}</p>
                  </div>
                  <CoinAmount
                    amount={movement.amount}
                    showSign
                    className={`shrink-0 text-sm font-bold ${movement.amount < 0 ? "text-danger" : "text-fg"}`}
                  />
                </li>
              ))}
            </ul>
          )}

          {loading && <p className="py-2 text-center text-sm text-muted">Cargando…</p>}

          {nextBefore !== null && !loading && (
            <button
              type="button"
              onClick={() => void load(nextBefore)}
              className="touch-manipulation self-center rounded-full border border-line-strong px-4 py-2 text-sm font-semibold text-fg hover:border-accent hover:text-accent"
            >
              Ver más
            </button>
          )}
        </div>
      </div>
    </div>,
    document.body,
  );
}
