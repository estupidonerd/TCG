"use client";

import Image from "next/image";
import type { CardTemplate, Genre, Trait } from "@/lib/supabase/types";
import { RARITY_LABELS } from "@/lib/supabase/types";
import { RARITY_BORDER_CLASS } from "@/lib/supabase/rarity-colors";
import type { ForgeCard } from "@/lib/forge/types";
import { CardArtOverlay } from "@/components/cards/card-art-overlay";
import { CardShield } from "@/components/cards/card-shield";
import type { SetFrame } from "@/lib/cards/frame";
import { VariantMark } from "@/components/cards/variant-mark";

// Una carta de la forja: se toca para poner una copia. Las marcas (copias libres y ❖ de las
// variantes) van fuera del marco, como en la colección.
export function ForgeCardTile({
  card,
  free,
  placed,
  full,
  cardTemplate,
  cardSet,
  genre,
  trait,
  onAdd,
}: {
  card: ForgeCard;
  // Copias que todavía se pueden poner y cuántas ya están puestas.
  free: number;
  placed: number;
  // El máximo de cartas ya se alcanzó.
  full: boolean;
  cardTemplate: CardTemplate | null;
  cardSet: SetFrame | null;
  genre: Genre | null;
  trait: Trait | null;
  onAdd: () => void;
}) {
  const disabled = free <= 0 || full;
  return (
    <div className="relative">
      <button
        type="button"
        onClick={onAdd}
        disabled={disabled}
        aria-label={`${card.name}, ${RARITY_LABELS[card.rarity]}${card.variant_of ? ", variante" : ""}. ${free} ${
          free === 1 ? "copia libre" : "copias libres"
        }${placed > 0 ? `, ${placed} puestas` : ""}. Toca para poner una.`}
        className={`card-relief relative isolate block aspect-[5/7] w-full touch-manipulation overflow-hidden rounded-lg border-2 transition-opacity ${
          placed > 0 ? "border-accent" : RARITY_BORDER_CLASS[card.rarity]
        } ${disabled ? "opacity-50" : "hover:opacity-90"}`}
      >
        {card.image_front_url ? (
          <>
            <Image
              src={card.image_front_url}
              alt=""
              fill
              sizes="(max-width: 640px) 30vw, 140px"
              className="card-no-save object-cover"
              draggable={false}
              onContextMenu={(event) => event.preventDefault()}
            />
            <CardShield />
            <CardArtOverlay
              variant="coleccion"
              template={cardTemplate}
              cardSet={cardSet}
              applyArtTemplate={card.apply_art_template}
              name={card.name}
              useCardNameAsDisplay={card.use_card_name_as_display}
              displayLine1={card.display_line_1}
              displayLine2={card.display_line_2}
              displayLine3={card.display_line_3}
              nameShadowIntensity={card.name_shadow_intensity}
              nameFontSize={card.name_font_size}
              nameLineHeight={card.name_line_height}
              power={card.power}
              score={card.score}
              genre={genre}
              trait={trait}
              chapterInfo={null}
              artist={null}
              showCreditLine={false}
            />
          </>
        ) : (
          <span className="flex h-full w-full items-center justify-center bg-gray-400 text-2xl text-white" aria-hidden="true">
            ?
          </span>
        )}
      </button>
      {free > 0 && (
        <span className="pointer-events-none absolute -right-1.5 -top-2.5 z-10 rounded-full bg-marca-rojo px-2 py-0.5 text-xs font-bold text-white shadow">
          x{free}
        </span>
      )}
      {card.variant_of && (
        <VariantMark
          size="sm"
          className="pointer-events-none absolute left-1/2 top-px z-10 -translate-x-1/2 -translate-y-1/2"
        />
      )}
      {placed > 0 && (
        <span className="pointer-events-none absolute inset-x-0 bottom-1 z-10 mx-auto w-fit rounded-full bg-accent-solid px-2 py-0.5 text-xs font-bold text-on-primary shadow">
          {placed} {placed === 1 ? "puesta" : "puestas"}
        </span>
      )}
    </div>
  );
}
