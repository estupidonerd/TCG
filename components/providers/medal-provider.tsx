"use client";

import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { usePathname } from "next/navigation";
import { useUser } from "@/components/providers/user-provider";
import { usePackOpening } from "@/components/providers/pack-opening-provider";
import { createClient } from "@/lib/supabase/client";
import type { HeaderMedal, MedalStatus, UnseenMedal } from "@/lib/medals/types";

type MedalState = {
  // La medalla que muestra el chip del encabezado (la destacada o la última), o null si no tiene ninguna o la consulta falla.
  header: HeaderMedal | null;
  // Las medallas que todavía no se muestran con la animación (la más antigua primero).
  unseen: UnseenMedal[];
  // Vuelve a consultar (después de la animación o cuando se cambia la destacada).
  refresh: () => void;
  // Marca una medalla como vista (después de mostrarla) y refresca. Si la base no responde, la quita de la lista local
  // para que no se repita en esta sesión.
  markSeen: (medalId: string) => Promise<void>;
};

const MedalContext = createContext<MedalState>({
  header: null,
  unseen: [],
  refresh: () => {},
  markSeen: async () => {},
});

// Una sola consulta ligera, get_my_medal_status (la medalla del chip y las pendientes de mostrar). Se pide al montar, al
// volver a la pestaña, al cambiar de pantalla y cuando termina de abrirse un sobre (ahí pudo ganarse una medalla). No se
// pide en /admin ni en /baneado (el encabezado no se muestra). Si la consulta falla (por ejemplo, la migración todavía no
// está en ese proyecto), todo queda en blanco: el chip muestra el ícono genérico y nunca se ve roto.
export function MedalProvider({ children }: { children: ReactNode }) {
  const { user } = useUser();
  const userId = user?.id ?? null;
  const pathname = usePathname();
  const { isOpeningPack } = usePackOpening();
  const [status, setStatus] = useState<MedalStatus | null>(null);
  const [dismissed, setDismissed] = useState<string[]>([]);
  const requestId = useRef(0);
  const active = userId !== null && !pathname.startsWith("/admin") && pathname !== "/baneado";

  const load = useCallback(async () => {
    if (!userId) {
      setStatus(null);
      return;
    }
    const mine = ++requestId.current;
    try {
      const supabase = createClient();
      const { data, error } = await supabase.rpc("get_my_medal_status");
      if (mine !== requestId.current) return;
      setStatus(error ? null : (data as MedalStatus | null));
    } catch {
      if (mine === requestId.current) setStatus(null);
    }
  }, [userId]);

  // Al entrar se pide la revisión de las medallas de historial (la base la deja pasar como mucho cada 5 minutos). Si
  // otorgó algo, se vuelve a leer el estado. Si falla, no pasa nada.
  useEffect(() => {
    if (!userId || !active) return;
    void (async () => {
      try {
        const { data } = await createClient().rpc("evaluate_my_medals");
        if (typeof data === "number" && data > 0) void load();
      } catch {
        // Sin conexión o sin la migración: las medallas llegan en la siguiente visita.
      }
    })();
  }, [userId, active, load]);

  useEffect(() => {
    if (!active) return;
    void load();
    // También al cerrarse un sobre: isOpeningPack pasa a false y se vuelve a pedir.
  }, [active, load, pathname, isOpeningPack]);

  useEffect(() => {
    if (!active) return;
    const onVisible = () => {
      if (document.visibilityState === "visible") void load();
    };
    document.addEventListener("visibilitychange", onVisible);
    return () => document.removeEventListener("visibilitychange", onVisible);
  }, [active, load]);

  const markSeen = useCallback(
    async (medalId: string) => {
      setDismissed((prev) => (prev.includes(medalId) ? prev : [...prev, medalId]));
      try {
        const supabase = createClient();
        await supabase.rpc("mark_medal_seen", { p_medal_id: medalId });
      } catch {
        // Sin conexión: queda descartada en esta sesión y se vuelve a mostrar la próxima vez.
      }
      void load();
    },
    [load],
  );

  const value = useMemo<MedalState>(
    () => ({
      header: status?.header ?? null,
      unseen: (status?.unseen ?? []).filter((m) => !dismissed.includes(m.id)),
      refresh: () => void load(),
      markSeen,
    }),
    [status, dismissed, load, markSeen],
  );
  return <MedalContext.Provider value={value}>{children}</MedalContext.Provider>;
}

export function useMedals() {
  return useContext(MedalContext);
}
