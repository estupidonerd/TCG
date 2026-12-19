"use client";

import { usePathname } from "next/navigation";
import { useEquippedCosmetics } from "@/components/cosmetics/equipped-provider";
import { isMatExcluded } from "@/lib/cosmetics/equipped";
import { MAT, MAT_VEIL_CLASS } from "@/lib/cosmetics/standards";

// El mat de la skin equipada como fondo de las pantallas del jugador. Siempre en la capa más baja (-z-10: queda
// debajo de todo el contenido) y sin tapar nada (pointer-events-none). Un velo con el token `page` lo suaviza para
// que el texto se lea, y por ser un token sigue el modo oscuro. No sale en /admin ni en /imprimir; las pantallas
// inmersivas oscuras (apertura de sobre, detalle de rarezas oscuras) pintan su propio fondo encima. Es estático:
// no tiene animaciones que apagar con prefers-reduced-motion.
export function PlayerMat() {
  const { matUrl } = useEquippedCosmetics();
  const pathname = usePathname();
  if (!matUrl || isMatExcluded(pathname)) return null;
  return (
    <div
      aria-hidden="true"
      data-player-mat=""
      className="pointer-events-none fixed inset-0 -z-10"
      style={{
        backgroundImage: `url(${JSON.stringify(matUrl)})`,
        backgroundSize: `${MAT.displaySize}px ${MAT.displaySize}px`,
        backgroundRepeat: "repeat",
      }}
    >
      <div className={`absolute inset-0 ${MAT_VEIL_CLASS}`} />
    </div>
  );
}
