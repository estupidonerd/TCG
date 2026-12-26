"use client";

import { Fragment, useEffect, useRef, useState } from "react";
import { RARITY_LABELS } from "@/lib/supabase/types";
import type { CardTemplate, Genre, RedeemedCard, Trait, TradeDefault } from "@/lib/supabase/types";
import { RARITY_BADGE_CLASS, RARITY_BORDER_CLASS } from "@/lib/supabase/rarity-colors";
import { CardFoil, getFoilKind } from "@/components/cards/card-foil";
import { copiesOwned, summaryLine, summaryTitle } from "@/lib/canjear/summary";
import type { SetFrame } from "@/lib/cards/frame";
import { CardFrontArt } from "./card-faces";
import { TradeAvailabilityToggle } from "./trade-availability-toggle";

type Art = {
  cardTemplate: CardTemplate | null;
  cardSetFor: (cardId: string) => SetFrame | null;
  genresById: Map<string, Genre>;
  traitsById: Map<string, Trait>;
};

function Thumbnail({
  card,
  art,
  tag,
  onOpen,
}: {
  card: RedeemedCard;
  art: Art;
  tag: string;
  onOpen: () => void;
}) {
  const [sweeping, setSweeping] = useState(false);
  const triggerSweep = () => setSweeping((prev) => prev || true);

  return (
    <li className="flex flex-col items-center gap-1.5">
      <button
        type="button"
        onClick={onOpen}
        onMouseEnter={triggerSweep}
        onTouchStart={triggerSweep}
        aria-label={`${card.name}, ${RARITY_LABELS[card.rarity]}, ${tag}${card.is_bonus ? ", carta extra" : ""}`}
        className="relative aspect-[5/7] w-full touch-manipulation select-none rounded-lg focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-highlight"
      >
        <span
          className={`card-relief absolute inset-0 isolate block overflow-hidden rounded-lg border-2 bg-white ${RARITY_BORDER_CLASS[card.rarity]}`}
        >
          <CardFrontArt
            card={card}
            cardTemplate={art.cardTemplate}
            cardSet={art.cardSetFor(card.card_id)}
            genre={card.genre_id ? (art.genresById.get(card.genre_id) ?? null) : null}
            trait={card.trait_id ? (art.traitsById.get(card.trait_id) ?? null) : null}
          >
            <CardFoil kind={getFoilKind(card)} sweeping={sweeping} onSweepEnd={() => setSweeping(false)} />
          </CardFrontArt>
        </span>
      </button>
      <span aria-hidden="true" className="flex items-center gap-1 text-xs font-bold">
        <span
          className={`rounded-full px-2 py-0.5 ${card.is_new ? "bg-marca-amarillo text-marca-noche" : "bg-marca-claro/15 text-marca-claro"}`}
        >
          {tag}
        </span>
        {card.is_bonus && <span className="text-base leading-none">✨</span>}
      </span>
    </li>
  );
}

// El panel de una miniatura: nombre, rareza y, si es repetida, el interruptor de intercambio.
function CardPanel({
  card,
  copies,
  available,
  onAvailableChange,
  onClose,
}: {
  card: RedeemedCard;
  copies: number;
  available: boolean;
  onAvailableChange: (available: boolean) => void;
  onClose: () => void;
}) {
  const closeButton = useRef<HTMLButtonElement>(null);

  useEffect(() => {
    const previous = document.activeElement as HTMLElement | null;
    closeButton.current?.focus();
    return () => previous?.focus();
  }, []);

  return (
    <div
      className="fixed inset-0 z-50 flex items-end justify-center bg-marca-noche/60 sm:items-center sm:p-4"
      onClick={onClose}
      onKeyDown={(event) => event.key === "Escape" && onClose()}
    >
      <div
        role="dialog"
        aria-modal="true"
        aria-label={card.name}
        onClick={(event) => event.stopPropagation()}
        className="flex w-full max-w-sm flex-col gap-3 rounded-t-2xl border border-[var(--dialog-line)] bg-surface-raised p-5 text-fg shadow-xl sm:rounded-2xl"
      >
        <p className="text-lg font-black uppercase leading-tight">{card.name}</p>
        <p>
          <span className={`rounded-full px-2.5 py-0.5 text-xs font-bold ${RARITY_BADGE_CLASS[card.rarity]}`}>
            {RARITY_LABELS[card.rarity]}
          </span>
        </p>
        {!card.is_new && (
          <div className="flex items-center justify-between gap-3 text-sm">
            <span>Disponible para intercambio</span>
            <TradeAvailabilityToggle
              cardId={card.card_id}
              quantity={copies}
              initialAvailable={available}
              onChange={onAvailableChange}
            />
          </div>
        )}
        <button
          ref={closeButton}
          type="button"
          onClick={onClose}
          className="touch-manipulation rounded-xl border border-line-strong px-4 py-2.5 text-sm font-semibold"
        >
          Cerrar
        </button>
      </div>
    </div>
  );
}

// El resumen: cuántas salieron y las cartas en miniatura. Tocar una abre su panel.
export function OpeningSummary({
  cards,
  tradeDefault,
  ...art
}: Art & { cards: RedeemedCard[]; tradeDefault: TradeDefault }) {
  const [selected, setSelected] = useState<number | null>(null);
  // Lo que el jugador haya cambiado en cada carta: el panel se desmonta al cerrar y no debe volver al valor inicial.
  const [trade, setTrade] = useState<Record<string, boolean>>({});
  const open = selected === null ? null : cards[selected];

  return (
    <div className="flex w-full flex-col items-center gap-4">
      <div className="flex flex-col items-center gap-1 text-center">
        <h2 className="text-2xl">{summaryTitle(cards.length)}</h2>
        {/* Cada dato entero: la línea solo parte entre uno y otro. */}
        <p className="text-sm font-light text-marca-claro/80">
          {summaryLine(cards)
            .split(" · ")
            .map((part, i) => (
              <Fragment key={part}>
                {i > 0 && " · "}
                <span className="whitespace-nowrap">{part}</span>
              </Fragment>
            ))}
        </p>
      </div>

      <ul className={cards.length === 1 ? "grid w-full max-w-[10rem] grid-cols-1" : "grid w-full max-w-md grid-cols-3 gap-3 sm:grid-cols-4"}>
        {cards.map((card, index) => (
          <Thumbnail
            key={`${card.card_id}-${index}`}
            card={card}
            art={art}
            tag={card.is_new ? "Nueva" : `x${copiesOwned(cards, card.card_id)}`}
            onOpen={() => setSelected(index)}
          />
        ))}
      </ul>

      {open && (
        <CardPanel
          key={selected}
          card={open}
          copies={copiesOwned(cards, open.card_id)}
          available={trade[open.card_id] ?? tradeDefault === "publicas"}
          onAvailableChange={(value) => setTrade((prev) => ({ ...prev, [open.card_id]: value }))}
          onClose={() => setSelected(null)}
        />
      )}
    </div>
  );
}
