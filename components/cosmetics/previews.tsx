import Image from "next/image";
import { CardArtOverlay } from "@/components/cards/card-art-overlay";
import { CardShield } from "@/components/cards/card-shield";
import { CoverLayer } from "@/components/cosmetics/cover-layer";
import { MAT } from "@/lib/cosmetics/standards";
import type { PreviewCard } from "@/lib/cosmetics/preview-card";
import { RARITY_BORDER_CLASS } from "@/lib/supabase/rarity-colors";

// Vistas previas de los cosméticos (las usan Ajustes del jugador y el admin).
//
//   tone="auto"    los tokens de color (lo que ve el jugador: sigue el modo claro u oscuro del sitio).
//   tone="claro"   el fondo claro de la marca, siempre (la vista previa del admin).
//   tone="oscuro"  el azul casi negro de la marca, siempre (la vista previa del admin en oscuro).
export type PreviewTone = "auto" | "claro" | "oscuro";

const STAGE: Record<PreviewTone, { base: string; veil: string }> = {
  auto: { base: "bg-page", veil: "bg-page/60" },
  claro: { base: "bg-marca-claro", veil: "bg-marca-claro/60" },
  oscuro: { base: "bg-marca-noche", veil: "bg-marca-noche/60" },
};

// Una carta REAL, dibujada con las mismas piezas que el detalle (imagen, escudo, capa de la carta con el marco oficial,
// y el borde de rareza), con el cover encima. Sin carta que mostrar, un rectángulo vacío con la forma de la carta.
export function CardPreview({ data, coverUrl }: { data: PreviewCard | null; coverUrl: string | null }) {
  if (!data) {
    return (
      <div className="card-relief relative flex aspect-[5/7] w-full items-center justify-center overflow-hidden rounded-2xl border-4 border-marca-noche/10 bg-marca-noche/5 p-3 text-center text-xs font-bold uppercase text-marca-noche/50">
        Todavía no hay una carta para mostrar
        <CoverLayer coverUrl={coverUrl} />
      </div>
    );
  }
  const { card, template } = data;
  return (
    <div
      className={`card-relief relative isolate aspect-[5/7] w-full overflow-hidden rounded-2xl border-4 ${RARITY_BORDER_CLASS[card.rarity]}`}
    >
      {card.image_front_url && (
        <Image
          src={card.image_front_url}
          alt={card.name}
          fill
          sizes="(max-width: 1024px) 60vw, 280px"
          className="card-no-save object-cover"
          draggable={false}
        />
      )}
      <CardShield />
      <CardArtOverlay
        variant="coleccion"
        template={template}
        cardSet={card.cardSet}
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
        genre={card.genre}
        trait={card.trait}
        chapterInfo={card.chapter_info}
        artist={card.artist}
        showCreditLine
      />
      <CoverLayer coverUrl={coverUrl} />
    </div>
  );
}

// El mat de fondo (con su velo) y, encima, la carta real con el cover. Sin mat se ve la carta sola sobre el fondo liso.
export function SkinPreview({
  card,
  coverUrl,
  matUrl,
  tone = "auto",
}: {
  card: PreviewCard | null;
  coverUrl: string | null;
  matUrl: string | null;
  tone?: PreviewTone;
}) {
  const stage = STAGE[tone];
  return (
    <div className={`relative overflow-hidden rounded-xl border border-line-strong ${stage.base}`}>
      {matUrl && (
        <>
          <div
            aria-hidden="true"
            className="absolute inset-0"
            style={{
              backgroundImage: `url(${JSON.stringify(matUrl)})`,
              backgroundSize: `${MAT.displaySize}px ${MAT.displaySize}px`,
              backgroundRepeat: "repeat",
            }}
          />
          <div aria-hidden="true" className={`absolute inset-0 ${stage.veil}`} />
        </>
      )}
      <div className="relative mx-auto w-full max-w-[280px] p-4">
        <CardPreview data={card} coverUrl={coverUrl} />
      </div>
    </div>
  );
}

// El dorso, a la proporción de la carta.
//
//   fill  llena la caja que lo contiene (por ejemplo, la caja de la vista previa fija del admin) en lugar de ser una
//         carta chica por sí misma.
export function BackPreview({ backUrl, fill = false }: { backUrl: string | null; fill?: boolean }) {
  if (fill) {
    return backUrl ? (
      // eslint-disable-next-line @next/next/no-img-element -- imagen del bucket cosmetics
      <img src={backUrl} alt="Dorso de la carta" className="h-full w-full object-cover" draggable={false} />
    ) : (
      <div className="flex h-full w-full items-center justify-center bg-marca-violeta text-3xl text-white" aria-label="Dorso oficial">
        ?
      </div>
    );
  }
  return (
    <div className="card-relief relative mx-auto aspect-[5/7] w-full max-w-[200px] overflow-hidden rounded-xl border-2 border-line-strong bg-marca-violeta">
      {backUrl ? (
        // eslint-disable-next-line @next/next/no-img-element -- imagen del bucket cosmetics
        <img src={backUrl} alt="Dorso de la carta" className="h-full w-full object-cover" draggable={false} />
      ) : (
        <div className="flex h-full w-full items-center justify-center text-3xl text-white" aria-label="Dorso oficial">
          ?
        </div>
      )}
    </div>
  );
}
