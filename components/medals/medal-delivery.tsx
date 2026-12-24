"use client";

import { useEffect, useRef, useState } from "react";
import { usePathname } from "next/navigation";
import { motion } from "framer-motion";
import { useUser } from "@/components/providers/user-provider";
import { useMedals } from "@/components/providers/medal-provider";
import { usePackOpening } from "@/components/providers/pack-opening-provider";
import { useTour } from "@/components/tour/tour-provider";
import { FlipCard } from "@/components/canjear/flip-card";
import { MedalBadge, MedalTile } from "./medal-icon";
import { medalNameText } from "@/lib/medals/tint";
import { createClient } from "@/lib/supabase/client";
import { indexSetFrames, type SetFrames } from "@/lib/cards/frame";
import { useCardSetFrames } from "@/lib/hooks/use-card-set-frames";
import { usePrefersReducedMotion } from "@/lib/hooks/use-prefers-reduced-motion";
import type { UnseenMedal } from "@/lib/medals/types";
import type { CardTemplate, Genre, Trait } from "@/lib/supabase/types";

// Cuánto se ve la medalla a pantalla completa antes de girar a la carta o desvanecerse.
const MEDAL_MS = 4000;
const FADE_MS = 450;
const FLIP_DELAY_MS = 700;
// Los toques de este primer instante se ignoran: un toque que venía de antes no debe saltar la medalla sin verla.
const TAP_GUARD_MS = 500;

// La animación de entrega de una medalla, en cualquier pantalla de la app. Si hay varias pendientes (seen_at vacío), se
// muestran de a una, nunca todas juntas: al terminar una, se marca como vista y entra la siguiente. No interrumpe la
// apertura de un sobre ni sale en /admin ni en /baneado.
export function MedalDelivery() {
  const { user } = useUser();
  const { unseen, markSeen } = useMedals();
  const { isOpeningPack } = usePackOpening();
  const { busy: tourBusy } = useTour();
  const pathname = usePathname();
  const current = unseen[0] ?? null;

  // Espera al recorrido de bienvenida.
  if (!user || !current || isOpeningPack || tourBusy || pathname.startsWith("/admin") || pathname === "/baneado") return null;
  return <MedalScene key={current.id} medal={current} onDone={() => void markSeen(current.id)} />;
}

type CardArt = {
  cardBackUrl: string | null;
  cardTemplate: CardTemplate | null;
  setFrames: SetFrames;
  genresById: Map<string, Genre>;
  traitsById: Map<string, Trait>;
};

// Lo que hace falta para dibujar la carta de recompensa (dorso, plantilla, marcos, género y rasgo): se pide solo si la
// medalla trae carta. "error" si no se pudo: entonces la medalla se muestra sin carta.
function useCardArt(enabled: boolean): CardArt | "error" | null {
  const [art, setArt] = useState<CardArt | "error" | null>(null);
  useEffect(() => {
    if (!enabled) return;
    let cancelled = false;
    void (async () => {
      try {
        const supabase = createClient();
        const [{ data: settings }, { data: genres }, { data: traits }, { data: sets }] = await Promise.all([
          supabase.from("game_settings").select("card_back_screen_url, card_template").eq("id", true).single(),
          supabase.from("genres").select("*").order("sort_order"),
          supabase
            .from("traits")
            .select("id, slug, name, sort_order, ability_name, ability_text, color_hex, icon_url")
            .order("sort_order"),
          supabase.from("card_sets").select("*"),
        ]);
        if (cancelled) return;
        setArt({
          cardBackUrl: (settings?.card_back_screen_url as string | null) ?? null,
          cardTemplate: (settings?.card_template as CardTemplate | null) ?? null,
          setFrames: indexSetFrames(sets),
          genresById: new Map(((genres ?? []) as Genre[]).map((g) => [g.id, g])),
          traitsById: new Map(((traits ?? []) as Trait[]).map((t) => [t.id, t])),
        });
      } catch {
        if (!cancelled) setArt("error");
      }
    })();
    return () => {
      cancelled = true;
    };
  }, [enabled]);
  return art;
}

function MedalScene({ medal, onDone }: { medal: UnseenMedal; onDone: () => void }) {
  const reducedMotion = usePrefersReducedMotion();
  const hasCard = medal.reward_card !== null;
  const art = useCardArt(hasCard);
  const cardReady = hasCard && art !== null && art !== "error";
  const showCard = hasCard && art !== "error";
  const [phase, setPhase] = useState<"medal" | "card">("medal");
  const [leaving, setLeaving] = useState(false);
  const [flipped, setFlipped] = useState(false);
  const doneRef = useRef(false);
  const finish = () => {
    if (doneRef.current) return;
    doneRef.current = true;
    onDone();
  };

  // Con movimiento: 4 segundos con la medalla (eran 3; Juan pidió más tiempo, probó 6 y 5 y fijó 4); después gira a la carta (si tiene) o se desvanece (si no).
  useEffect(() => {
    if (reducedMotion) return;
    const timer = window.setTimeout(() => {
      if (showCard) setPhase("card");
      else setLeaving(true);
    }, MEDAL_MS);
    return () => window.clearTimeout(timer);
  }, [reducedMotion, showCard]);

  useEffect(() => {
    if (!leaving) return;
    const timer = window.setTimeout(finish, FADE_MS);
    return () => window.clearTimeout(timer);
    // finish solo marca doneRef: no hace falta como dependencia.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [leaving]);

  // En la fase de la carta, se voltea sola un instante después de aparecer (cuando ya cargó todo lo que necesita).
  useEffect(() => {
    if (reducedMotion || phase !== "card" || !cardReady) return;
    const timer = window.setTimeout(() => setFlipped(true), FLIP_DELAY_MS);
    return () => window.clearTimeout(timer);
  }, [reducedMotion, phase, cardReady]);

  // Mientras está la animación no se desplaza la pantalla de atrás. El foco pasa al diálogo (para Esc y Enter) y empieza
  // a contar la guarda de los toques.
  const dialogRef = useRef<HTMLDivElement>(null);
  const tapsFromRef = useRef(Number.POSITIVE_INFINITY);
  useEffect(() => {
    tapsFromRef.current = performance.now() + TAP_GUARD_MS;
    dialogRef.current?.focus({ preventScroll: true });
    const previous = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    return () => {
      document.body.style.overflow = previous;
    };
  }, []);

  // Tocar en cualquier parte (o Esc, o Enter): sin carta, cierra esta medalla y entra la siguiente; con carta, el primer
  // toque salta a la carta, que se cierra con «Continuar».
  const skippable = reducedMotion ? !hasCard : !leaving && (!showCard || phase === "medal");
  const skip = () => {
    if (!skippable || performance.now() < tapsFromRef.current) return;
    if (showCard) setPhase("card");
    else if (reducedMotion) finish();
    else setLeaving(true);
  };

  const showMedalBlock = reducedMotion || phase === "medal";
  const showCardBlock = showCard && (reducedMotion || phase === "card");
  const continueVisible = reducedMotion ? (!hasCard || cardReady || art === "error") : phase === "card" && flipped;

  return (
    <div
      ref={dialogRef}
      role="dialog"
      aria-modal="true"
      aria-label={`Nueva medalla: ${medal.name}`}
      tabIndex={-1}
      onClick={skip}
      onKeyDown={(e) => {
        // En un botón (Continuar, la carta) Enter ya hace lo suyo.
        if (e.key !== "Escape" && (e.key !== "Enter" || (e.target as HTMLElement).closest("button, [role=button]"))) return;
        e.preventDefault();
        skip();
      }}
      className={`fixed inset-0 z-[70] flex touch-manipulation flex-col items-center justify-center gap-6 overflow-y-auto bg-marca-noche px-6 py-10 text-marca-claro outline-none ${
        skippable ? "cursor-pointer" : ""
      }`}
    >
      <motion.div
        className="flex w-full max-w-sm flex-col items-center gap-6"
        initial={reducedMotion ? false : { opacity: 0 }}
        animate={{ opacity: leaving ? 0 : 1 }}
        transition={{ duration: reducedMotion ? 0 : leaving ? FADE_MS / 1000 : 0.4 }}
      >
        <p className="text-xs font-bold uppercase tracking-widest text-marca-claro/60">¡Nueva medalla!</p>

        {showMedalBlock && (
          <div className="flex flex-col items-center gap-4 text-center">
            <MedalTile
              src={medal.icon_url}
              tint={medal}
              label={medal.name}
              className="h-[min(13rem,38svh,75vw)] w-[min(13rem,38svh,75vw)]"
            />
            <MedalBadge markUrl={medal.mark_url} group={medal.group_number} tint={medal} large />
            <h2 className="text-3xl font-black uppercase leading-tight">{medalNameText(medal.name)}</h2>
            {medal.description && <p className="text-base font-light text-marca-claro/80">{medal.description}</p>}
          </div>
        )}

        {showCardBlock && (
          <div className="flex w-full flex-col items-center gap-3">
            {!showMedalBlock && <h2 className="text-center text-xl font-black uppercase">{medalNameText(medal.name)}</h2>}
            <p className="text-sm font-light text-marca-claro/80">Esta carta viene con tu medalla</p>
            <div className="w-48">
              {cardReady && medal.reward_card ? (
                <CardReveal
                  card={medal.reward_card}
                  art={art}
                  flipped={reducedMotion || flipped}
                  reducedMotion={reducedMotion}
                  onFlip={() => setFlipped(true)}
                />
              ) : (
                <div className="aspect-[5/7] w-full rounded-xl border-2 border-marca-claro/20" aria-hidden="true" />
              )}
            </div>
          </div>
        )}

        {continueVisible && (
          <button
            type="button"
            autoFocus
            onClick={finish}
            className="touch-manipulation rounded-full bg-primary px-6 py-3 text-sm font-bold text-on-primary transition-opacity hover:opacity-90"
          >
            Continuar
          </button>
        )}
      </motion.div>
    </div>
  );
}

function CardReveal({
  card,
  art,
  flipped,
  reducedMotion,
  onFlip,
}: {
  card: NonNullable<UnseenMedal["reward_card"]>;
  art: CardArt;
  flipped: boolean;
  reducedMotion: boolean;
  onFlip: () => void;
}) {
  const cardSetFor = useCardSetFrames(art.setFrames, [card.card_id]);
  return (
    <FlipCard
      card={card}
      cardBackUrl={art.cardBackUrl}
      cardTemplate={art.cardTemplate}
      cardSet={cardSetFor(card.card_id)}
      genre={card.genre_id ? (art.genresById.get(card.genre_id) ?? null) : null}
      trait={card.trait_id ? (art.traitsById.get(card.trait_id) ?? null) : null}
      flipped={flipped}
      index={0}
      reducedMotion={reducedMotion}
      onFlip={onFlip}
    />
  );
}
