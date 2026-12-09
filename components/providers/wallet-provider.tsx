"use client";

import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useMemo,
  useState,
  type ReactNode,
} from "react";
import { useUser } from "@/components/providers/user-provider";
import { createClient } from "@/lib/supabase/client";
import type { MyWallet, WalletItem } from "@/lib/supabase/types";

export const DEFAULT_CURRENCY_ICON = "/currency-default.svg";

type WalletState = {
  // Saldo del jugador. 0 si no hay sesión, si todavía carga o si la consulta falla.
  balance: number;
  // Ícono de la moneda: el que subió el admin o el de por defecto.
  iconUrl: string;
  items: WalletItem[];
  // Vuelve a consultar (por ejemplo, después de ganar o gastar).
  refresh: () => void;
};

const WalletContext = createContext<WalletState>({
  balance: 0,
  iconUrl: DEFAULT_CURRENCY_ICON,
  items: [],
  refresh: () => {},
});

// Consulta get_my_wallet() una vez al montar y cada vez que la pestaña vuelve a
// estar visible (mismo patrón que GiftStatusProvider). Solo devuelve lo del
// propio jugador (usa auth.uid()). Si la migración todavía no está en ese
// proyecto, o la consulta falla, queda en 0 con el ícono por defecto: el chip
// nunca se ve roto.
export function WalletProvider({ children }: { children: ReactNode }) {
  const { user } = useUser();
  const userId = user?.id ?? null;
  const [wallet, setWallet] = useState<MyWallet | null>(null);

  const load = useCallback(async () => {
    if (!userId) {
      setWallet(null);
      return;
    }
    const supabase = createClient();
    const { data, error } = await supabase.rpc("get_my_wallet");
    setWallet(error ? null : (data as MyWallet | null));
  }, [userId]);

  useEffect(() => {
    void load();
    const onVisible = () => {
      if (document.visibilityState === "visible") void load();
    };
    document.addEventListener("visibilitychange", onVisible);
    return () => document.removeEventListener("visibilitychange", onVisible);
  }, [load]);

  const value = useMemo<WalletState>(
    () => ({
      balance: wallet?.balance ?? 0,
      iconUrl: wallet?.icon_url || DEFAULT_CURRENCY_ICON,
      items: wallet?.items ?? [],
      refresh: () => void load(),
    }),
    [wallet, load],
  );
  return <WalletContext.Provider value={value}>{children}</WalletContext.Provider>;
}

export function useWallet() {
  return useContext(WalletContext);
}
