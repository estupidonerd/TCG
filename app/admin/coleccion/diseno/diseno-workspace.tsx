"use client";

import { useCallback, useRef, useState } from "react";
import { CardPickerField, type PickableCard } from "@/components/admin/card-picker-field";
import { CollapsibleSection } from "@/components/admin/collapsible-section";
import { PreviewCardBox, StickyPreview } from "@/components/admin/sticky-preview";
import { CardArtOverlay } from "@/components/cards/card-art-overlay";
import { loadSampleCard } from "@/app/admin/sitio/ajustes/actions";
import type { TemplateSampleCard } from "@/lib/admin/sample-cards";
import type { CardTemplate, Genre, Trait } from "@/lib/supabase/types";
import { CardTemplateForm } from "./card-template-form";
import { GenresForm, type GenreDraft } from "./genres-form";
import { TraitsForm } from "./traits-form";

// Géneros, Rasgos y Plantilla (tres formularios aparte, cada uno con su botón) junto a una sola vista previa, que
// muestra lo que se está editando en los tres aunque no se haya guardado.
export function DisenoWorkspace({
  genres,
  traits,
  initialTemplate,
  initialFontUrl,
  initialSample,
  sampleOptions,
  loadSample = loadSampleCard,
}: {
  genres: Genre[];
  traits: Trait[];
  initialTemplate: CardTemplate;
  initialFontUrl: string | null;
  // La carta con la que arranca la vista previa, y todas las cartas con imagen para buscar otra por nombre.
  initialSample: TemplateSampleCard | null;
  sampleOptions: PickableCard[];
  // Solo se cambia para probar la pantalla sin sesión de admin.
  loadSample?: (id: string) => Promise<{ card: TemplateSampleCard } | { error: string }>;
}) {
  const [template, setTemplate] = useState<CardTemplate>(initialTemplate);
  const [marcoPreviewUrl, setMarcoPreviewUrl] = useState(initialTemplate.marco_url);
  const [genreDrafts, setGenreDrafts] = useState<Record<string, GenreDraft>>({});
  const [traitIcons, setTraitIcons] = useState<Record<string, string | null>>({});
  // La carta de ejemplo se busca por nombre. Mientras se busca otra o se carga, sigue la actual.
  const [sample, setSample] = useState<TemplateSampleCard | null>(initialSample);
  const [searching, setSearching] = useState(false);
  const [loadingSample, setLoadingSample] = useState(false);
  const [sampleError, setSampleError] = useState<string | null>(null);
  const sampleRequest = useRef(0);

  const onGenreDraft = useCallback((id: string, draft: GenreDraft) => setGenreDrafts((prev) => ({ ...prev, [id]: draft })), []);
  const onTraitIcon = useCallback((id: string, url: string | null) => setTraitIcons((prev) => ({ ...prev, [id]: url })), []);

  const pickSample = (id: string) => {
    if (!id) {
      setSearching(true);
      return;
    }
    setSearching(false);
    setSampleError(null);
    setLoadingSample(true);
    const request = ++sampleRequest.current;
    void loadSample(id)
      .then((result) => {
        if (request !== sampleRequest.current) return;
        if ("card" in result) setSample(result.card);
        else setSampleError(result.error);
      })
      .catch(() => {
        if (request === sampleRequest.current) setSampleError("No se pudo cargar la carta. Intenta de nuevo.");
      })
      .finally(() => {
        if (request === sampleRequest.current) setLoadingSample(false);
      });
  };

  // El Género y el Rasgo de la carta de ejemplo, tal como están guardados AHORA (llegan frescos tras guardar), con lo
  // que se esté cambiando encima.
  const savedGenre = genres.find((g) => g.id === sample?.genreId);
  const genre = savedGenre ? { ...savedGenre, ...genreDrafts[savedGenre.id] } : (sample?.genre ?? null);
  const savedTrait = traits.find((t) => t.id === sample?.traitId);
  const trait = savedTrait
    ? { ...savedTrait, icon_url: traitIcons[savedTrait.id] ?? savedTrait.icon_url }
    : (sample?.trait ?? null);

  return (
    <div className="flex flex-col gap-6 lg:grid lg:grid-cols-[minmax(0,1fr)_400px] lg:items-start">
      {/* Primera en la página: en pantalla angosta queda arriba. En ancha va a la derecha, fija al bajar. */}
      <StickyPreview className="lg:order-last">
        {sample ? (
          <>
            <div role="group" aria-labelledby="carta-ejemplo" className="flex flex-col gap-1">
              <span id="carta-ejemplo" className="text-sm font-semibold text-marca-noche">
                Carta de ejemplo
              </span>
              <CardPickerField
                cards={sampleOptions}
                value={searching ? "" : sample.id}
                onChange={pickSample}
                placeholder="Buscar una carta por nombre…"
              />
              {loadingSample && (
                <span role="status" className="text-xs text-marca-noche/60">
                  Cargando la carta…
                </span>
              )}
              {sampleError && (
                <span role="alert" className="text-xs text-marca-rojo">
                  {sampleError}
                </span>
              )}
            </div>

            <PreviewCardBox>
              {sample.image_front_url ? (
                // eslint-disable-next-line @next/next/no-img-element -- preview en vivo, no necesita optimización de next/image
                <img src={sample.image_front_url} alt={sample.name} className="absolute inset-0 h-full w-full object-cover" />
              ) : null}
              <CardArtOverlay
                variant="impresion"
                template={{ ...template, marco_url: marcoPreviewUrl }}
                cardSet={sample.cardSet}
                applyArtTemplate={sample.apply_art_template}
                name={sample.name}
                useCardNameAsDisplay={sample.use_card_name_as_display}
                displayLine1={sample.display_line_1}
                displayLine2={sample.display_line_2}
                displayLine3={sample.display_line_3}
                chapterInfo={sample.chapter_info}
                artist={sample.artist}
                nameShadowIntensity={sample.name_shadow_intensity}
                nameFontSize={sample.name_font_size}
                nameLineHeight={sample.name_line_height}
                power={sample.power}
                score={sample.score}
                genre={genre}
                trait={trait}
              />
            </PreviewCardBox>
          </>
        ) : (
          <p className="text-sm text-marca-noche/60">Necesitas al menos una carta con imagen para ver la vista previa.</p>
        )}
      </StickyPreview>

      <div className="flex min-w-0 flex-col gap-4">
        <CollapsibleSection id="diseno-generos" title="Géneros">
          <GenresForm genres={genres} marcoUrl={initialTemplate.marco_url} onDraft={onGenreDraft} />
        </CollapsibleSection>
        <CollapsibleSection id="diseno-rasgos" title="Rasgos">
          <TraitsForm traits={traits} onIcon={onTraitIcon} />
        </CollapsibleSection>
        <CollapsibleSection id="diseno-plantilla" title="Plantilla de carta" defaultOpen>
          <CardTemplateForm
            template={template}
            onChange={setTemplate}
            marcoPreviewUrl={marcoPreviewUrl}
            onMarco={setMarcoPreviewUrl}
            initialFontUrl={initialFontUrl}
          />
        </CollapsibleSection>
      </div>
    </div>
  );
}
