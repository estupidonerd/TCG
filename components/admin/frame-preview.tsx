import { CardFrameLayer } from "@/components/cards/card-art-overlay";
import type { CardFrame } from "@/lib/cards/frame";

// Miniatura de cómo queda un marco, sobre un fondo oscuro (el marco del juego es blanco).
export function FramePreview({ frame }: { frame: CardFrame }) {
  return (
    <div className="flex flex-col items-center gap-1">
      <div className="relative aspect-[5/7] w-24 overflow-hidden rounded-md bg-marca-noche/40">
        <CardFrameLayer frame={frame} />
        {frame.kind === "none" && (
          <span className="absolute inset-0 flex items-center justify-center text-[10px] text-white">Sin marco</span>
        )}
      </div>
      <span className="text-[10px] text-marca-noche/50">Vista previa</span>
    </div>
  );
}
