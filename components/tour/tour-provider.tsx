"use client";

import { createContext, useContext, useEffect, useState, type ReactNode } from "react";
import { usePathname, useRouter } from "next/navigation";
import { usePackOpening } from "@/components/providers/pack-opening-provider";
import { createClient } from "@/lib/supabase/client";
import { TOUR_KEY } from "@/lib/tour/texts";
import { TourModal } from "./tour-modal";

type Tour = {
  // Está abierto o a punto de abrirse: los demás avisos emergentes esperan.
  busy: boolean;
  // Para «Ver el recorrido» en Ayuda (y para el popup del premio de 2.15).
  openTour: () => void;
};

const TourContext = createContext<Tour>({ busy: false, openTour: () => {} });

export function useTour() {
  return useContext(TourContext);
}

// Pantallas donde no sale solo.
const EXCLUDED_PREFIXES = ["/admin", "/login", "/auth", "/baneado", "/privacidad", "/terminos"];

// auto: el servidor decidió que esta cuenta debe verlo (ver lib/tour/rules.ts). Sale en la primera pantalla a la que
// entre, cuando no haya otra ventana abierta ni un sobre abriéndose.
export function TourProvider({ auto, children }: { auto: boolean; children: ReactNode }) {
  const [open, setOpen] = useState(false);
  const [finished, setFinished] = useState(false);
  const pathname = usePathname();
  const router = useRouter();
  const { isOpeningPack } = usePackOpening();

  const excluded = EXCLUDED_PREFIXES.some((p) => pathname === p || pathname.startsWith(`${p}/`));
  const waiting = auto && !finished && !open && !excluded;

  useEffect(() => {
    if (!waiting || isOpeningPack) return;
    // Nunca encima de otra ventana: espera a que se cierre.
    const anotherOpen = () => document.querySelector('[role="dialog"]:not([data-tour]), [role="alertdialog"]') !== null;
    if (!anotherOpen()) {
      setOpen(true);
      return;
    }
    const interval = window.setInterval(() => {
      if (anotherOpen()) return;
      window.clearInterval(interval);
      setOpen(true);
    }, 500);
    return () => window.clearInterval(interval);
  }, [waiting, isOpeningPack]);

  const close = () => {
    setOpen(false);
    setFinished(true);
    // Si ya la tenía, la base no cambia nada. El then es necesario: supabase-js no envía hasta que se espera.
    void createClient()
      .rpc("mark_notice_seen", { p_key: TOUR_KEY })
      .then(() => {
        if (auto) router.refresh();
      });
  };

  return (
    <TourContext.Provider value={{ busy: open || waiting, openTour: () => setOpen(true) }}>
      {children}
      {open && <TourModal onClose={close} />}
    </TourContext.Provider>
  );
}
