"use client";

import { createContext, useContext, type ReactNode } from "react";
import { NO_CHALLENGES, type ChallengesConfig } from "@/lib/challenges/types";

const ChallengesContext = createContext<ChallengesConfig>(NO_CHALLENGES);

// El layout (servidor) lee el nombre del menú y las pestañas activas en cada
// render, así que un cambio del admin se ve en la siguiente navegación.
export function ChallengesProvider({ value, children }: { value: ChallengesConfig; children: ReactNode }) {
  return <ChallengesContext.Provider value={value}>{children}</ChallengesContext.Provider>;
}

export function useChallenges() {
  return useContext(ChallengesContext);
}
