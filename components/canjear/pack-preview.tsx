"use client";

import { PackSkinLayer } from "./pack-skin";
import { usePackImage } from "./use-pack-image";
import type { PackSkin } from "@/lib/supabase/types";

// Vista previa pequeña del sobre CERRADO de /canjear y de la compra de la legendaria: la misma cara que dibuja
// `PackOpening` (imagen o degradado con emoji, la piel encima y «Toca para abrir»), a menor tamaño y sin movimiento.
// `imageUrl` ya viene resuelto (propia, base de los ajustes o nula = degradado).
export function PackPreview({ imageUrl: resolved, skin }: { imageUrl: string | null; skin: PackSkin }) {
  // Solo para cuando la imagen no carga. Si llega nula, se respeta (la pantalla ya decidió que es el degradado).
  const face = usePackImage(resolved);
  const imageUrl = resolved ? face.url : null;
  return (
    <div
      className={`relative flex h-32 w-24 shrink-0 flex-col items-center justify-center gap-1 overflow-hidden rounded-xl text-white shadow-md ${
        imageUrl ? "" : "bg-gradient-to-br from-marca-violeta to-marca-rojo"
      }`}
    >
      {imageUrl && (
        // eslint-disable-next-line @next/next/no-img-element -- imagen remota o archivo recién elegido, sin necesidad de next/image
        <img key={imageUrl} {...face.imgProps} alt="" className="absolute inset-0 h-full w-full object-cover" draggable={false} />
      )}
      <PackSkinLayer skin={skin} hasImage={Boolean(imageUrl)} />
      <div className={`relative flex flex-col items-center gap-1 ${imageUrl ? "mt-auto w-full bg-marca-noche/60 px-2 py-1" : ""}`}>
        {!imageUrl && (
          <span className="text-2xl" aria-hidden="true">
            📦
          </span>
        )}
        <span
          className={`text-[9px] font-bold uppercase tracking-wide ${
            !imageUrl && skin !== "normal" ? "rounded bg-marca-noche/60 px-2 py-0.5" : ""
          }`}
        >
          Toca para abrir
        </span>
      </div>
    </div>
  );
}
