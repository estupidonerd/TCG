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
import type { MyGifts } from "@/lib/supabase/types";

type GiftStatus = {
  // Regalos sin abrir del jugador. 0 si no hay sesión o la consulta falla.
  pendingCount: number;
  // Vuelve a consultar (por ejemplo, después de abrir uno).
  refresh: () => void;
};

const GiftStatusContext = createContext<GiftStatus>({ pendingCount: 0, refresh: () => {} });

// Consulta get_my_gifts() una vez al montar y cada vez que la pestaña vuelve
// a estar visible: así el contador del menú se entera de un regalo nuevo sin
// necesidad de recargar y sin sondeos constantes. La función solo devuelve
// los regalos del propio jugador (usa auth.uid()).
export function GiftStatusProvider({ children }: { children: ReactNode }) {
  const { user } = useUser();
  const userId = user?.id ?? null;
  const [pendingCount, setPendingCount] = useState(0);

  const load = useCallback(async () => {
    if (!userId) {
      setPendingCount(0);
      return;
    }
    const supabase = createClient();
    const { data, error } = await supabase.rpc("get_my_gifts");
    // Si la migración todavía no está en ese proyecto, queda apagado.
    setPendingCount(error ? 0 : ((data as MyGifts | null)?.pending_count ?? 0));
  }, [userId]);

  useEffect(() => {
    void load();
    const onVisible = () => {
      if (document.visibilityState === "visible") void load();
    };
    document.addEventListener("visibilitychange", onVisible);
    return () => document.removeEventListener("visibilitychange", onVisible);
  }, [load]);

  const value = useMemo(() => ({ pendingCount, refresh: () => void load() }), [pendingCount, load]);
  return <GiftStatusContext.Provider value={value}>{children}</GiftStatusContext.Provider>;
}

export function useGiftStatus() {
  return useContext(GiftStatusContext);
}
