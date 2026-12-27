"use client";

import { createContext, useContext, useMemo, type ReactNode } from "react";
import { usePathname } from "next/navigation";
import { useSeasonPending } from "@/components/challenges/seasons/use-season-pending";
import { useDailyPending, usePacksPending, useWeeklyPending } from "@/components/challenges/use-pending";
import { useChallenges } from "@/components/providers/challenges-provider";
import { useGiftStatus } from "@/components/providers/gift-status-provider";
import { NO_NOTICES, placeNotices, type NoticePlacement } from "@/lib/nav/notices";
import { buildSections, type NavSection } from "@/lib/nav/sections";
import { useTradeOffers } from "./use-trade-offers";

type Nav = { sections: NavSection[]; notices: NoticePlacement };

const NavContext = createContext<Nav>({ sections: [], notices: placeNotices(NO_NOTICES, []) });

// Las secciones del jugador y sus avisos, calculados UNA vez para la barra, el menú de celular, las subpestañas, las
// tarjetas del Home y el avatar. enabled es false cuando no se dibuja el menú (juego cerrado, páginas legales).
export function NavProvider({ enabled, children }: { enabled: boolean; children: ReactNode }) {
  const pathname = usePathname();
  const challenges = useChallenges();
  const sections = useMemo(() => buildSections(challenges), [challenges]);
  // /admin y /baneado no muestran nada del jugador: no se consulta nada.
  const active = enabled && !pathname.startsWith("/admin") && pathname !== "/baneado";
  const has = (id: string) => sections.some((s) => s.tabs.some((t) => t.id === id));

  const sobres = usePacksPending(active);
  const diario = useDailyPending(active && has("diario"));
  const semanal = useWeeklyPending(active && has("semanal"));
  const temporada = useSeasonPending(active && has("temporada"));
  const ofertas = useTradeOffers(active);
  const { pendingCount: regalos } = useGiftStatus();

  const value = useMemo<Nav>(
    () => ({
      sections,
      notices: placeNotices(
        { sobres, diario, semanal, temporada, ofertas, regalos: active ? regalos : 0 },
        sections,
      ),
    }),
    [sections, sobres, diario, semanal, temporada, ofertas, regalos, active],
  );
  return <NavContext.Provider value={value}>{children}</NavContext.Provider>;
}

export function useNav(): Nav {
  return useContext(NavContext);
}
