"use client";

import Image from "next/image";
import type { CardTemplate, Genre, RedeemedCard, Trait } from "@/lib/supabase/types";
import { RARITY_LABELS } from "@/lib/supabase/types";
import { RARITY_BADGE_CLASS, RARITY_BORDER_CLASS } from "@/lib/supabase/rarity-colors";
import { CardArtOverlay } from "@/components/cards/card-art-overlay";
import { CardShield } from "@/components/cards/card-shield";
import type { SetFrame } from "@/lib/cards/frame";
import { CardFoil, getFoilKind } from "@/components/cards/card-foil";

// La carta de la semana, grande, como meta. Se ve con su arte (es la meta de todos, no un
// secreto) y con su foil si lo tiene.
export function WeeklyGoalCard({
  card,
  cardTemplate,
  cardSet,
  genre,
  trait,
}: {
  card: RedeemedCard;
  cardTemplate: CardTemplate | null;
  cardSet: SetFrame | null;
  genre: Genre | null;
  trait: Trait | null;
}) {
  const foilKind = getFoilKind(card);
  return (
    <div className="flex flex-col items-center gap-3">
      <div
        className={`card-relief relative isolate aspect-[5/7] w-full max-w-xs overflow-hidden rounded-2xl border-4 ${RARITY_BORDER_CLASS[card.rarity]}`}
      >
        {card.image_front_url ? (
          <>
            <Image
              src={card.image_front_url}
              alt={card.name}
              fill
              sizes="(max-width: 640px) 80vw, 320px"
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
            <CardFoil kind={foilKind} sweeping={false} onSweepEnd={() => {}} />
          </>
        ) : (
          <div className="flex h-full w-full items-center justify-center bg-gray-400">
            <span className="text-5xl text-white" aria-hidden="true">
              ?
            </span>
          </div>
        )}
      </div>
      <div className="flex flex-wrap items-center justify-center gap-2">
        <h3 className="text-xl">{card.name}</h3>
        <span
          className={`rounded-full px-3 py-1 text-xs font-bold uppercase tracking-wide ${RARITY_BADGE_CLASS[card.rarity]}`}
        >
          {RARITY_LABELS[card.rarity]}
        </span>
      </div>
    </div>
  );
}
