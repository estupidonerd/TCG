"use client";

import { useEffect, useState } from "react";
import { useUser } from "@/components/providers/user-provider";
import { seasonPending } from "@/lib/seasons/format";
import { getSeasonProgress } from "./season-api";
import { SEASON_STATUS_EVENT } from "./season-events";

const RECHECK_MS = 10 * 60 * 1000;
const SHARE_MS = 3000;

// Una sola consulta compartida: el punto del menú y el de la subpestaña la piden casi a la vez.
let lastStart = 0;
let lastCheck: Promise<boolean> | null = null;

function checkSeasonPending(): Promise<boolean> {
  const now = Date.now();
  if (lastCheck && now - lastStart < SHARE_MS) return lastCheck;
  lastStart = now;
  lastCheck = getSeasonProgress().then((res) => (res.error === null ? seasonPending(res.data) : false));
  return lastCheck;
}

// ¿Hay algo nuevo de la temporada para este jugador? (el premio sin ver en su versión actual o la ventana de fin
// de temporada). Consulta al montar, al volver a la pestaña y cada 10 minutos; las pantallas le avisan en vivo.
export function useSeasonPending(enabled: boolean): boolean {
  const { user } = useUser();
  const userId = user?.id ?? null;
  const [pending, setPending] = useState(false);

  useEffect(() => {
    if (!enabled || !userId) {
      setPending(false);
      return;
    }
    let cancelled = false;
    async function check() {
      const value = await checkSeasonPending();
      if (!cancelled) setPending(value);
    }
    void check();
    const onVisible = () => {
      if (document.visibilityState === "visible") void check();
    };
    const onStatus = (event: Event) => setPending(Boolean((event as CustomEvent<{ pending: boolean }>).detail?.pending));
    document.addEventListener("visibilitychange", onVisible);
    window.addEventListener(SEASON_STATUS_EVENT, onStatus);
    const id = window.setInterval(check, RECHECK_MS);
    return () => {
      cancelled = true;
      document.removeEventListener("visibilitychange", onVisible);
      window.removeEventListener(SEASON_STATUS_EVENT, onStatus);
      window.clearInterval(id);
    };
  }, [enabled, userId]);

  return pending;
}
