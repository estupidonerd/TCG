"use client";

import { useCallback, useState } from "react";
import { usePackBaseImage } from "@/components/providers/pack-base-image-provider";
import { nextPackImage } from "@/lib/packs/image-rules";

// La imagen de la cara de un sobre cerrado, en un solo lugar para todas las pantallas: la propia, si no la base de
// /admin/sitio/ajustes, si no nula (quien la usa dibuja el degradado con el emoji). Si una no carga, pasa a la siguiente.
// `imgProps` va en el <img>, con key={url} para que cada intento sea un elemento nuevo.
export function usePackImage(own: string | null | undefined) {
  const base = usePackBaseImage();
  const [failed, setFailed] = useState<ReadonlySet<string>>(new Set());
  const { url } = nextPackImage(own, base, failed);

  const markFailed = useCallback((src: string) => {
    setFailed((current) => (current.has(src) ? current : new Set(current).add(src)));
  }, []);

  // Si el fallo ocurrió antes de que React escuchara (página dibujada en el servidor), onError no llega: se revisa al
  // montar. decode() confirma que de verdad está rota.
  const ref = useCallback(
    (img: HTMLImageElement | null) => {
      const src = img?.getAttribute("src");
      if (img && src && img.complete && img.naturalWidth === 0) img.decode().catch(() => markFailed(src));
    },
    [markFailed],
  );

  return {
    url,
    imgProps: { ref, src: url ?? undefined, onError: url ? () => markFailed(url) : undefined },
  };
}
