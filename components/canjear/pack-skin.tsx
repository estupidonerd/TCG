"use client";

import { useCallback, useState } from "react";
import { CardFoil } from "@/components/cards/card-foil";
import { usePrefersReducedMotion } from "@/lib/hooks/use-prefers-reduced-motion";
import type { PackSkin } from "@/lib/supabase/types";

// Piel cosmética del sobre CERRADO (pack_types.skin). Solo colores de la marca:
// dorado sobre #F2D80A; tornasolado, un degradado suave con violeta, rojo,
// amarillo y blanco azulado. "normal" no dibuja nada.
const SKIN_BACKGROUND: Record<Exclude<PackSkin, "normal">, string> = {
  dorado:
    "linear-gradient(135deg, #F2D80A 0%, #EAEFF4 26%, #F2D80A 48%, #F2D80A 70%, rgba(0, 0, 33, 0.35) 100%)",
  tornasolado:
    "linear-gradient(135deg, rgba(129, 0, 204, 0.75) 0%, rgba(255, 51, 51, 0.6) 25%, rgba(242, 216, 10, 0.6) 50%, rgba(234, 239, 244, 0.8) 75%, rgba(129, 0, 204, 0.75) 100%)",
};

// Brillo de la piel: un solo barrido cuando el jugador pasa el mouse o toca el
// sobre, nunca solo ni en bucle. Con prefers-reduced-motion no se dispara (y el
// CSS de .animate-foil-sweep-once también lo apaga).
export function usePackShine(skin: PackSkin) {
  const reducedMotion = usePrefersReducedMotion();
  const [sweeping, setSweeping] = useState(false);
  const trigger = useCallback(() => {
    if (skin !== "normal" && !reducedMotion) setSweeping(true);
  }, [skin, reducedMotion]);
  const end = useCallback(() => setSweeping(false), []);
  return { sweeping, trigger, end };
}

// Capa de la piel, para poner DENTRO del sobre (que debe ser `relative` y
// recortar con overflow-hidden). Si el sobre tiene imagen propia, la piel va
// encima como un velo que deja ver la imagen; si no, la cubre por completo.
// Siempre estática: el único movimiento es el barrido de `sweeping`.
export function PackSkinLayer({
  skin,
  hasImage,
  sweeping = false,
  onSweepEnd,
}: {
  skin: PackSkin | null | undefined;
  hasImage: boolean;
  sweeping?: boolean;
  onSweepEnd?: () => void;
}) {
  if (!skin || skin === "normal") return null;

  return (
    <>
      {/* Velo de color: sin imagen cubre todo el sobre; con imagen la tiñe en
          modo "screen" (se nota también sobre imágenes oscuras) sin taparla. */}
      <div
        aria-hidden
        className="pointer-events-none absolute inset-0"
        style={{
          backgroundImage: SKIN_BACKGROUND[skin],
          opacity: hasImage ? 0.4 : 1,
          mixBlendMode: hasImage ? "screen" : "normal",
        }}
      />
      {/* Marco con el mismo degradado: es lo que identifica la piel sobre
          cualquier imagen. La máscara deja ver solo el borde (6 px). */}
      <div
        aria-hidden
        className="pointer-events-none absolute inset-0 rounded-[inherit] p-1.5"
        style={{
          backgroundImage: SKIN_BACKGROUND[skin],
          WebkitMask: "linear-gradient(#000 0 0) content-box, linear-gradient(#000 0 0)",
          WebkitMaskComposite: "xor",
          mask: "linear-gradient(#000 0 0) content-box exclude, linear-gradient(#000 0 0)",
        }}
      />
      <CardFoil kind={skin} sweeping={sweeping} onSweepEnd={onSweepEnd} />
    </>
  );
}
