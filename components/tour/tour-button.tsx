"use client";

import { TOUR_BUTTONS } from "@/lib/tour/texts";
import { useTour } from "./tour-provider";

// «Ver el recorrido», en Ayuda.
export function TourButton() {
  const { openTour } = useTour();
  return (
    <button
      type="button"
      onClick={openTour}
      className="min-h-11 touch-manipulation self-start rounded-full border-2 border-accent px-5 py-2 text-sm font-bold text-accent transition-colors hover:border-primary hover:text-primary"
    >
      {TOUR_BUTTONS.again}
    </button>
  );
}
