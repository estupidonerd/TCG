"use client";

import { useCallback, useEffect, useSyncExternalStore } from "react";
import { useUser } from "@/components/providers/user-provider";
import { getDailyRound } from "@/components/challenges/daily/daily-api";
import { DAILY_STATUS_EVENT } from "@/components/challenges/daily/daily-events";
import { countPendingReveals } from "@/components/challenges/weekly/weekly-api";
import { WEEKLY_STATUS_EVENT } from "@/components/challenges/weekly/weekly-events";
import { createPendingStore, isDailyPending, type PendingKind } from "@/lib/challenges/pending-store";
import { PACKS_STATUS_EVENT } from "@/components/canjear/packs-events";
import { createClient } from "@/lib/supabase/client";
import { hasReadyPack, type PackSchedule } from "@/lib/packs/auto";

const RECHECK_MS = 10 * 60 * 1000;
const SHARE_MS = 3000;

const store = createPendingStore();

// Los avisos de las pantallas se escuchan una sola vez, aunque en ese momento no haya ningún puntico a la vista.
if (typeof window !== "undefined") {
  const listen = (eventName: string, kind: PendingKind) =>
    window.addEventListener(eventName, (event) => {
      store.set(kind, Boolean((event as CustomEvent<{ pending: boolean }>).detail?.pending));
    });
  listen(DAILY_STATUS_EVENT, "daily");
  listen(WEEKLY_STATUS_EVENT, "weekly");
  listen(PACKS_STATUS_EVENT, "packs");
}

const checkDaily = async () => isDailyPending((await getDailyRound()).data?.status);
const checkWeekly = async () => (await countPendingReveals()) > 0;
// Esta consulta es además la que, al cargar la app, crea las programaciones que falten y suma los sobres vencidos.
const checkPacks = async () => {
  const { data, error } = await createClient().rpc("get_my_pack_schedules");
  if (error) throw new Error(error.message);
  return hasReadyPack(data as PackSchedule[] | null);
};

// Consulta al montar (si no hay un dato reciente), al volver a la pestaña y cada 10 minutos (por si cambia el día con
// la página abierta). El menú de Arcade y las subpestañas comparten el resultado.
function usePending(enabled: boolean, kind: PendingKind, check: () => Promise<boolean>): boolean {
  const { user } = useUser();
  const userId = user?.id ?? null;
  const subscribe = useCallback((listener: () => void) => store.subscribe(kind, listener), [kind]);
  const value = useSyncExternalStore(subscribe, () => store.get(kind), () => false);

  useEffect(() => {
    if (!enabled || !userId) return;
    const refresh = (maxAge: number) => void store.refresh(kind, userId, check, maxAge);
    refresh(RECHECK_MS);
    const onVisible = () => {
      if (document.visibilityState === "visible") refresh(SHARE_MS);
    };
    document.addEventListener("visibilitychange", onVisible);
    // Un segundo menos: así, con varios punticos a la vista, solo consulta el primero.
    const id = window.setInterval(() => refresh(RECHECK_MS - 1000), RECHECK_MS);
    return () => {
      document.removeEventListener("visibilitychange", onVisible);
      window.clearInterval(id);
    };
  }, [enabled, userId, kind, check]);

  return enabled && userId !== null && value;
}

export const useDailyPending = (enabled: boolean) => usePending(enabled, "daily", checkDaily);
export const useWeeklyPending = (enabled: boolean) => usePending(enabled, "weekly", checkWeekly);
export const usePacksPending = (enabled: boolean) => usePending(enabled, "packs", checkPacks);
