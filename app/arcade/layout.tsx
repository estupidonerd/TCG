import type { ReactNode } from "react";
import { WeeklyRevealGate } from "@/components/challenges/weekly/weekly-reveal-gate";

// Lo que comparten todas las pestañas de Arcade: la animación de revelar la carta de la
// semana, que aparece en cualquiera de ellas cuando hay una entrega sin ver.
export default function ArcadeLayout({ children }: { children: ReactNode }) {
  return (
    <>
      {children}
      <WeeklyRevealGate />
    </>
  );
}
