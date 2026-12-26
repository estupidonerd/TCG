"use client";

import { useEffect, useRef, useState } from "react";
import { motion } from "framer-motion";
import { RARITY_LABELS } from "@/lib/supabase/types";
import type { CardTemplate, Genre, RedeemedCard, Trait } from "@/lib/supabase/types";
import { RARITY_BORDER_CLASS, RARITY_HEX } from "@/lib/supabase/rarity-colors";
import { CardFoil, getFoilKind } from "@/components/cards/card-foil";
import { useEquippedCosmetics } from "@/components/cosmetics/equipped-provider";
import type { SetFrame } from "@/lib/cards/frame";
import { CardBackArt, CardFrontArt } from "./card-faces";
import { GLOW_RARITIES } from "./flip-card";

// Lo que tarda la carta de arriba en irse, y la pausa después de girar la primera para que un doble toque no se la lleve.
const LEAVE_MS = 300;
const FLIP_LOCK_MS = 350;
// Cuántos dorsos se asoman detrás, como mucho.
const MAX_EDGES = 2;

type Art = {
  cardTemplate: CardTemplate | null;
  cardSetFor: (cardId: string) => SetFrame | null;
  genresById: Map<string, Genre>;
  traitsById: Map<string, Trait>;
};

// Una carta con su arte completo: la de arriba, o la siguiente, que espera tapada (invisible, ya cargada) debajo.
// Solo se animan transform y opacity.
function PileCard({
  card,
  art,
  backUrl,
  top,
  faceUp,
  leaving,
  hidden,
  reducedMotion,
}: {
  card: RedeemedCard;
  art: Art;
  backUrl: string | null;
  top: boolean;
  faceUp: boolean;
  leaving: boolean;
  hidden: boolean;
  reducedMotion: boolean;
}) {
  const [glowDone, setGlowDone] = useState(false);
  const [sweeping, setSweeping] = useState(false);
  const showGlow = top && faceUp && !reducedMotion && !glowDone && GLOW_RARITIES.has(card.rarity);
  const triggerSweep = () => setSweeping((prev) => prev || top);

  return (
    <motion.div
      className="absolute inset-0"
      style={{ zIndex: top ? 2 : 1, perspective: 1000 }}
      initial={false}
      animate={leaving ? { y: -140, opacity: 0 } : { y: 0, opacity: hidden ? 0 : 1 }}
      transition={{ duration: top && !reducedMotion ? LEAVE_MS / 1000 : 0, ease: "easeIn" }}
      onMouseEnter={triggerSweep}
      onTouchStart={triggerSweep}
      aria-hidden={top ? undefined : true}
    >
      <motion.div
        className="absolute inset-0"
        style={{ transformStyle: "preserve-3d" }}
        initial={false}
        animate={{ rotateY: faceUp ? 180 : 0 }}
        transition={{ duration: reducedMotion ? 0 : 0.5 }}
      >
        <div className="card-relief absolute inset-0 overflow-hidden rounded-xl border-2 border-marca-claro [backface-visibility:hidden]">
          <CardBackArt url={backUrl} />
        </div>
        <div
          className={`card-relief absolute inset-0 isolate overflow-hidden rounded-xl border-2 bg-white [backface-visibility:hidden] ${RARITY_BORDER_CLASS[card.rarity]}`}
          style={{ transform: "rotateY(180deg)" }}
        >
          <CardFrontArt
            card={card}
            cardTemplate={art.cardTemplate}
            cardSet={art.cardSetFor(card.card_id)}
            genre={card.genre_id ? (art.genresById.get(card.genre_id) ?? null) : null}
            trait={card.trait_id ? (art.traitsById.get(card.trait_id) ?? null) : null}
          >
            {faceUp && <CardFoil kind={getFoilKind(card)} sweeping={sweeping} onSweepEnd={() => setSweeping(false)} />}
          </CardFrontArt>
        </div>
      </motion.div>

      {/* Brillo de rareza, una sola vez: cuando la carta queda arriba y de frente. */}
      {showGlow && (
        <motion.div
          aria-hidden="true"
          className="pointer-events-none absolute inset-0 rounded-xl"
          initial={{ opacity: 0, scale: 0.95 }}
          animate={{ opacity: [0, 0.9, 0], scale: [0.95, 1.05, 1] }}
          transition={{ duration: 0.8, ease: "easeOut" }}
          onAnimationComplete={() => setGlowDone(true)}
          style={{ boxShadow: `0 0 26px 8px ${RARITY_HEX[card.rarity]}` }}
        />
      )}
    </motion.div>
  );
}

// La pila de la apertura: la primera carta gira con un toque; cada toque siguiente la manda hacia arriba y deja ver la
// próxima, ya de frente. Un toque sobre la última termina (onDone). Con prefers-reduced-motion no hay dorso ni
// movimiento: cada toque cambia de carta.
export function CardPile({
  cards,
  cardBackUrl,
  reducedMotion,
  onDone,
  ...art
}: Art & {
  cards: RedeemedCard[];
  cardBackUrl: string | null;
  reducedMotion: boolean;
  onDone: () => void;
}) {
  // El dorso que eligió el jugador (Ajustes → Personalizar); sin uno, el oficial de siempre.
  const equipped = useEquippedCosmetics();
  const backUrl = equipped.backUrl ?? cardBackUrl;
  // Por posición y no por card_id: un sobre puede traer dos copias de la misma carta.
  const [current, setCurrent] = useState(0);
  const [flipped, setFlipped] = useState(false);
  const [leaving, setLeaving] = useState(false);
  const timer = useRef<ReturnType<typeof setTimeout>>(null);
  const lockedUntil = useRef(0);

  useEffect(() => () => void (timer.current && clearTimeout(timer.current)), []);

  const card = cards[current];
  const faceUp = current > 0 || flipped || reducedMotion;
  const last = current === cards.length - 1;
  const edges = Math.min(MAX_EDGES, cards.length - current - 1);

  const advance = () => {
    // El seguro va en un ref: dos toques pueden llegar antes de que React vuelva a dibujar.
    if (Date.now() < lockedUntil.current) return;
    if (!faceUp) {
      setFlipped(true);
      lockedUntil.current = Date.now() + FLIP_LOCK_MS;
      return;
    }
    if (last) return onDone();
    if (reducedMotion) return setCurrent(current + 1);
    lockedUntil.current = Date.now() + LEAVE_MS;
    setLeaving(true);
    // Con un temporizador y no con el fin de la animación: con la pestaña en segundo plano la animación no avisa.
    timer.current = setTimeout(() => {
      setCurrent((c) => c + 1);
      setLeaving(false);
    }, LEAVE_MS);
  };

  const label = !faceUp
    ? "Tocar para revelar la carta"
    : `${card.name}, ${RARITY_LABELS[card.rarity]}. ${last ? "Tocar para ver el resumen" : "Tocar para ver la siguiente"}`;

  return (
    <div className="flex w-full flex-col items-center gap-5">
      {cards.length > 1 && (
        <p className="text-xs font-bold uppercase tracking-widest text-marca-claro/60">
          Carta {current + 1} de {cards.length}
        </p>
      )}

      <button
        type="button"
        onClick={advance}
        aria-label={label}
        className="relative aspect-[5/7] w-56 touch-manipulation select-none rounded-xl focus-visible:outline-2 focus-visible:outline-offset-8 focus-visible:outline-highlight sm:w-64"
      >
        {/* Los que quedan: dorsos sencillos que se asoman. */}
        {Array.from({ length: edges }, (_, i) => edges - i).map((depth) => (
          <span
            key={depth}
            aria-hidden="true"
            className="card-relief absolute inset-0 block overflow-hidden rounded-xl border-2 border-marca-claro/70"
            style={{ transform: `translate(${depth * 8}px, ${depth * 8}px)`, zIndex: 0 }}
          >
            <CardBackArt url={backUrl} />
          </span>
        ))}
        {cards.slice(current, current + 2).map((item, offset) => (
          <PileCard
            key={current + offset}
            card={item}
            art={art}
            backUrl={backUrl}
            top={offset === 0}
            faceUp={offset === 0 ? faceUp : true}
            leaving={offset === 0 && leaving}
            hidden={offset === 1 && !leaving}
            reducedMotion={reducedMotion}
          />
        ))}
      </button>

      <p aria-live="polite" className="min-h-[1.5em] text-center text-sm font-medium text-marca-claro/80">
        {faceUp ? `${card.name} · ${RARITY_LABELS[card.rarity]}` : ""}
      </p>
    </div>
  );
}
