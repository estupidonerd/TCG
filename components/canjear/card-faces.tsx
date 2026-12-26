"use client";

import type { ReactNode } from "react";
import type { CardTemplate, Genre, RedeemedCard, Trait } from "@/lib/supabase/types";
import { CardArtOverlay } from "@/components/cards/card-art-overlay";
import { CardShield } from "@/components/cards/card-shield";
import type { SetFrame } from "@/lib/cards/frame";

// Las dos caras de una carta revelada, para la carta que gira, la pila de la apertura y las miniaturas del resumen.
// Van dentro de una caja con `relative`/`absolute` y esquinas recortadas que pone quien las usa.

// El dorso: la imagen que corresponda o, sin ninguna, el violeta de la marca.
export function CardBackArt({ url }: { url: string | null }) {
  return url ? (
    // eslint-disable-next-line @next/next/no-img-element -- imagen remota, sin necesidad de next/image
    <img src={url} alt="" className="h-full w-full object-cover" />
  ) : (
    <div className="flex h-full w-full items-center justify-center bg-marca-violeta text-3xl text-white">?</div>
  );
}

// El frente: el arte con su plantilla. `children` es lo que va encima (el brillo).
export function CardFrontArt({
  card,
  cardTemplate,
  cardSet,
  genre,
  trait,
  children,
}: {
  card: RedeemedCard;
  cardTemplate: CardTemplate | null;
  cardSet: SetFrame | null;
  genre: Genre | null;
  trait: Trait | null;
  children?: ReactNode;
}) {
  if (!card.image_front_url) {
    return (
      <div className="flex h-full flex-col items-center justify-center gap-1 p-2 text-center">
        <span className="text-sm font-semibold text-marca-noche">{card.name}</span>
      </div>
    );
  }
  return (
    <>
      {/* eslint-disable-next-line @next/next/no-img-element -- imagen remota, sin necesidad de next/image */}
      <img
        src={card.image_front_url}
        alt={card.name}
        className="card-no-save h-full w-full object-cover"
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
      />
      {children}
    </>
  );
}
