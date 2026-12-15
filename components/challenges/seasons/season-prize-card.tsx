"use client";

import Image from "next/image";
import { useEffect, useState } from "react";
import { AnimatePresence, motion } from "framer-motion";
import { usePrefersReducedMotion } from "@/lib/hooks/use-prefers-reduced-motion";
import { NO_PRIZE_TEXT, prizeWinnersText } from "@/lib/seasons/format";
import type { SeasonPrize } from "@/lib/seasons/types";

// El cofre (la imagen del ajuste, o un emoji si no hay) cuando el premio todavía no está definido.
function Chest({ url }: { url: string | null }) {
  return url ? (
    <div className="relative h-32 w-32">
      <Image src={url} alt="" fill sizes="128px" className="object-contain" draggable={false} />
    </div>
  ) : (
    <span aria-hidden="true" className="text-7xl leading-none">
      🎁
    </span>
  );
}

// La tarjeta del premio. Sin premio: el cofre y «Temporada en curso. El premio llega pronto.». Con premio: la imagen
// y el texto salen en negro hasta que el jugador toca; entonces se revelan con una animación y se avisa a la base
// (mark_season_prize_seen). Si el premio cambia (texto o imagen), vuelve a salir en negro. Respeta prefers-reduced-motion.
export function SeasonPrizeCard({
  prize,
  onSeen,
}: {
  prize: SeasonPrize;
  onSeen: () => Promise<void> | void;
}) {
  const reduced = usePrefersReducedMotion();
  const seenFromBase = prize.configured ? prize.seen : false;
  const [revealed, setRevealed] = useState(seenFromBase);
  const [busy, setBusy] = useState(false);

  // Si la base dice que no lo ha visto (premio nuevo o con cambios), vuelve a ocultarse.
  useEffect(() => {
    setRevealed(seenFromBase);
  }, [seenFromBase]);

  if (!prize.configured) {
    return (
      <section aria-label="Premio" className="flex flex-col items-center gap-3 text-center">
        <Chest url={prize.chest_image_url} />
        <p className="text-sm font-semibold text-fg">{NO_PRIZE_TEXT}</p>
      </section>
    );
  }

  async function reveal() {
    if (busy || revealed) return;
    setBusy(true);
    setRevealed(true);
    await onSeen();
    setBusy(false);
  }

  return (
    <section aria-label="Premio" className="flex flex-col items-center gap-3 text-center">
      <AnimatePresence mode="wait" initial={false}>
        {revealed ? (
          <motion.div
            key={`premio-${prize.text}-${prize.image_url ?? ""}`}
            initial={reduced ? false : { opacity: 0, scale: 0.85, rotateY: 90 }}
            animate={{ opacity: 1, scale: 1, rotateY: 0 }}
            transition={reduced ? { duration: 0 } : { duration: 0.6, ease: "easeOut" }}
            className="flex w-full flex-col items-center gap-3"
          >
            {prize.image_url && (
              <div className="relative h-44 w-full max-w-xs">
                <Image src={prize.image_url} alt="" fill sizes="320px" className="object-contain" draggable={false} />
              </div>
            )}
            <p className="whitespace-pre-line text-base font-bold text-fg">{prize.text}</p>
            <p className="text-sm text-muted">{prizeWinnersText(prize.winners_count)}</p>
          </motion.div>
        ) : (
          <motion.button
            key="oculto"
            type="button"
            onClick={() => void reveal()}
            disabled={busy}
            aria-label="Toca para revelar el premio"
            exit={reduced ? undefined : { opacity: 0, scale: 0.9 }}
            className="flex w-full max-w-xs touch-manipulation flex-col items-center gap-3 rounded-2xl bg-marca-noche px-4 py-8 text-marca-claro"
          >
            {/* El premio en negro: ni la imagen ni el texto se ven todavía. */}
            <span aria-hidden="true" className="flex h-24 w-24 items-center justify-center rounded-xl border border-marca-claro/30 text-5xl font-black">
              ?
            </span>
            <span aria-hidden="true" className="h-3 w-40 rounded bg-marca-claro/20" />
            <span aria-hidden="true" className="h-3 w-28 rounded bg-marca-claro/20" />
            <span className="mt-1 text-sm font-bold uppercase tracking-wide">Toca para revelar tu premio</span>
          </motion.button>
        )}
      </AnimatePresence>
    </section>
  );
}
