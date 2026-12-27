"use client";

import { useEffect, useState } from "react";
import { createClient } from "@/lib/supabase/client";
import { useUser } from "@/components/providers/user-provider";

const POLL_MS = 30000;

// Cuántas ofertas de intercambio pendientes tiene el jugador. Sin Realtime habilitado en el proyecto, se resuelve con
// una consulta al montar y cada 30 s.
export function useTradeOffers(enabled: boolean): number {
  const { user } = useUser();
  const userId = user?.id ?? null;
  const [count, setCount] = useState(0);

  useEffect(() => {
    if (!enabled || !userId) {
      setCount(0);
      return;
    }

    let cancelled = false;
    const supabase = createClient();

    async function loadCount() {
      const { count: pendingCount } = await supabase
        .from("trades")
        .select("id", { count: "exact", head: true })
        .eq("receiver_id", userId!)
        .eq("status", "pendiente")
        .or(`expires_at.is.null,expires_at.gt.${new Date().toISOString()}`);

      if (!cancelled) setCount(pendingCount ?? 0);
    }

    loadCount();
    const interval = setInterval(loadCount, POLL_MS);
    return () => {
      cancelled = true;
      clearInterval(interval);
    };
  }, [enabled, userId]);

  return count;
}
