import type { ReactNode } from "react";
import { WeeklyRevealGate } from "@/components/challenges/weekly/weekly-reveal-gate";

// La Tienda vivía en Arcade: conserva la animación de revelar la carta de la semana cuando hay una entrega sin ver.
export default function MercadoLayout({ children }: { children: ReactNode }) {
  return (
    <>
      {children}
      <WeeklyRevealGate />
    </>
  );
}
