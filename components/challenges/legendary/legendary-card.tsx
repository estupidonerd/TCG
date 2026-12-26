"use client";

import Image from "next/image";
import { CardArtOverlay } from "@/components/cards/card-art-overlay";
import { CardShield } from "@/components/cards/card-shield";
import type { SetFrame } from "@/lib/cards/frame";
import type { CardTemplate, Genre, RedeemedCard, Trait } from "@/lib/supabase/types";

// La carta del ciclo, grande y quieta: el arte con su marco y textos (la misma plantilla de la
// colección). Se ve aunque el jugador todavía no la tenga.
export function LegendaryCard({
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
  return (
    <div className="card-relief relative isolate mx-auto aspect-[5/7] w-full max-w-[16rem] overflow-hidden rounded-xl border-4 border-highlight bg-placeholder sm:max-w-[18rem]">
      {card.image_front_url ? (
        <>
          <Image
            src={card.image_front_url}
            alt={card.name}
            fill
            sizes="(max-width: 640px) 70vw, 288px"
            className="card-no-save object-cover"
            draggable={false}
            onContextMenu={(event) => event.preventDefault()}
            priority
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
        <span className="flex h-full w-full items-center justify-center bg-gray-400 text-4xl text-white" aria-hidden="true">
          ?
        </span>
      )}
    </div>
  );
}
