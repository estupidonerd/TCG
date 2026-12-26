"use client";

import { useEffect, useRef, useState } from "react";
import { motion } from "framer-motion";
import { createClient } from "@/lib/supabase/client";
import { usePrefersReducedMotion } from "@/lib/hooks/use-prefers-reduced-motion";
import type { PackOffer } from "@/lib/packs/auto";
import type { ClaimedPack } from "./my-packs";
import { PackPreview } from "./pack-preview";
import { usePackImage } from "./use-pack-image";

// Cuánto se ve el brillo antes de pasar a la apertura.
const SPARKLE_MS = 1100;
const POSITIONS = [1, 2, 3] as const;

// El brillo del sobre bueno, en la esquina. El destello aparece de golpe y se va; con prefers-reduced-motion solo queda
// el ✨, quieto.
function Sparkle({ flash }: { flash: boolean }) {
  return (
    <span aria-hidden="true" className="pointer-events-none absolute -right-3 -top-3 flex h-9 w-9 items-center justify-center">
      {flash && (
        <motion.span
          className="absolute inset-0 rounded-full bg-highlight"
          initial={{ scale: 0.6, opacity: 1 }}
          animate={{ scale: 2.6, opacity: 0 }}
          transition={{ duration: 0.8, ease: "easeOut" }}
        />
      )}
      <span className="relative text-3xl leading-none drop-shadow">✨</span>
    </span>
  );
}

// «Elegir 1 de 3»: tres sobres iguales a pantalla completa. Aquí no se sabe cuál es el bueno: lo dice la base al
// elegir. onClose vuelve a «Tus sobres», con un aviso si la elección se canceló.
export function PickPack({
  offer,
  onChosen,
  onClose,
}: {
  offer: PackOffer;
  onChosen: (pack: ClaimedPack) => void;
  onClose: (message?: string) => void;
}) {
  const reducedMotion = usePrefersReducedMotion();
  // La misma cara que en «Tus sobres»: la propia del tipo de sobre o, si no tiene, la del juego. Igual en los tres.
  const face = usePackImage(offer.pack_image_url);
  const [chosen, setChosen] = useState<number | null>(null);
  const [won, setWon] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const timer = useRef<ReturnType<typeof setTimeout>>(null);

  useEffect(() => () => void (timer.current && clearTimeout(timer.current)), []);

  const choose = async (position: number) => {
    if (chosen !== null) return;
    setChosen(position);
    setError(null);
    const { data, error: rpcError } = await createClient().rpc("choose_pack_offer", { p_offer_id: offer.id, p_position: position });
    if (rpcError) {
      // La base no entregó nada: se muestra el motivo y se puede volver a «Tus sobres».
      setError(rpcError.message);
      return;
    }
    const result = data as ClaimedPack & { cancelled?: boolean; message?: string };
    if (result.cancelled) return onClose(result.message);
    if (!result.won_star) return onChosen(result);
    setWon(true);
    timer.current = setTimeout(() => onChosen(result), SPARKLE_MS);
  };

  const opening = chosen !== null && !won && !error;

  return (
    <div data-no-mat className="flex min-h-svh w-full flex-col items-center justify-center gap-8 bg-marca-noche px-2 py-12 text-marca-claro">
      <div className="flex flex-col items-center gap-2 px-4 text-center">
        <h1 className="text-3xl sm:text-4xl">Elige un sobre</h1>
        <p className="text-base font-light text-marca-claro/80">Uno de los tres trae una carta más.</p>
      </div>

      <ul className="flex justify-center gap-2 sm:gap-12 sm:py-6">
        {POSITIONS.map((position) => (
          <li key={position} className="sm:scale-125">
            <button
              type="button"
              onClick={() => void choose(position)}
              disabled={chosen !== null}
              aria-label={`Sobre ${position}`}
              className={`relative touch-manipulation rounded-xl p-1 transition-transform focus-visible:outline-2 focus-visible:outline-highlight enabled:hover:-translate-y-1 enabled:active:scale-95 ${
                chosen !== null && chosen !== position ? "opacity-40" : ""
              }`}
            >
              <PackPreview imageUrl={face.url} skin={offer.skin} />
              {won && chosen === position && <Sparkle flash={!reducedMotion} />}
            </button>
          </li>
        ))}
      </ul>

      <div className="flex min-h-24 flex-col items-center gap-3 px-4 text-center">
        <p role="status" className="text-base font-bold">
          {opening ? "Abriendo…" : ""}
          {won && <span className="sr-only">Sacaste el sobre con una carta más.</span>}
        </p>
        {error && (
          <p role="alert" className="rounded border border-danger/60 bg-danger/20 px-3 py-2 text-sm">
            {error}
          </p>
        )}
        {(chosen === null || error) && (
          <button
            type="button"
            onClick={() => onClose()}
            className="touch-manipulation px-3 py-2 text-sm font-medium text-marca-claro/70 hover:text-marca-claro"
          >
            Volver a tus sobres
          </button>
        )}
      </div>
    </div>
  );
}
