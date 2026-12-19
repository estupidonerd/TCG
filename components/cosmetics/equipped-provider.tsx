"use client";

import { createContext, useContext, useMemo, type ReactNode } from "react";
import { equippedFrom } from "@/lib/cosmetics/equipped";
import { NO_COSMETICS, type EquippedCosmetics, type MyCosmetics } from "@/lib/cosmetics/types";

const EquippedContext = createContext<EquippedCosmetics>(NO_COSMETICS);

// Lo que el jugador tiene equipado, para todas sus pantallas. Lo lee el layout raíz con get_my_cosmetics() (solo
// lo propio: usa auth.uid()) y se vuelve a leer con router.refresh() al guardar en Ajustes. Sin sesión, con los
// cosméticos apagados o si la consulta falla (por ejemplo, una migración que aún no está en ese proyecto), todo
// queda en Base: lo oficial de siempre.
export function EquippedCosmeticsProvider({ initial, children }: { initial: MyCosmetics | null; children: ReactNode }) {
  const value = useMemo(() => equippedFrom(initial), [initial]);
  return <EquippedContext.Provider value={value}>{children}</EquippedContext.Provider>;
}

export function useEquippedCosmetics(): EquippedCosmetics {
  return useContext(EquippedContext);
}
