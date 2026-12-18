"use client";

import { useRef, useState, useTransition, type FormEvent } from "react";
import { CardPickerField, type PickableCard } from "@/components/admin/card-picker-field";
import { ImageUploadField } from "@/components/admin/image-upload-field";
import { SubmitButton, ErrorMessage } from "@/components/admin/submit-button";
import { CardArtOverlay } from "@/components/cards/card-art-overlay";
import { PreviewCardBox, StickyPreview } from "@/components/admin/sticky-preview";
import { COORD_MAX, COORD_MIN } from "@/lib/cards/template";
import type { CardTemplate, CardTemplateCenter } from "@/lib/supabase/types";
import { loadSampleCard, updateCardTemplate } from "./actions";
import type { TemplateSampleCard } from "@/lib/admin/sample-cards";

export type { TemplateSampleCard };

function SliderField({
  label,
  name,
  value,
  min,
  max,
  step,
  onChange,
}: {
  label: string;
  name: string;
  value: number;
  min: number;
  max: number;
  step: number;
  onChange: (value: number) => void;
}) {
  return (
    <label className="flex flex-col gap-1">
      <span className="flex items-center justify-between text-sm font-semibold text-marca-noche">
        {label}
        <span className="font-normal text-marca-noche/60">{value}</span>
      </span>
      <input
        type="range"
        name={name}
        min={min}
        max={max}
        step={step}
        value={value}
        onChange={(event) => onChange(Number(event.target.value))}
        className="w-full accent-marca-violeta"
      />
    </label>
  );
}

// Un valor con deslizador y cuadro numérico sincronizados. El valor exacto vive en el estado del
// formulario y viaja en un campo oculto (`name`): el deslizador no envía nada, porque un
// <input type="range"> redondea al paso (0,5) y movería el elemento al guardar. El cuadro numérico
// admite cualquier decimal. Mientras se escribe en él se muestra el texto tal cual (para poder
// teclear "-" o "83.") y al salir vuelve al valor, redondeado a 2 decimales solo para mostrarlo.
function CoordField({
  label,
  groupLabel,
  name,
  value,
  onChange,
}: {
  label: string;
  // Para el lector de pantalla: a qué elemento pertenece (Género, Rasgo...).
  groupLabel: string;
  name: string;
  value: number;
  onChange: (value: number) => void;
}) {
  const [typing, setTyping] = useState<string | null>(null);
  const fuera = value < COORD_MIN || value > COORD_MAX;
  const shown = typing ?? String(Math.round(value * 100) / 100);

  return (
    <div className="flex flex-col gap-1">
      <div className="flex items-center justify-between gap-2 text-sm font-semibold text-marca-noche">
        <span>{label}</span>
        <input
          type="number"
          inputMode="decimal"
          step="any"
          min={COORD_MIN}
          max={COORD_MAX}
          aria-label={`${groupLabel} ${label}, valor exacto`}
          value={shown}
          onFocus={() => setTyping(String(Math.round(value * 100) / 100))}
          onChange={(event) => {
            setTyping(event.target.value);
            const n = event.target.valueAsNumber;
            if (Number.isFinite(n)) onChange(n);
          }}
          onBlur={() => setTyping(null)}
          className="w-24 rounded border border-marca-noche/20 bg-white px-2 py-1 text-right text-sm font-normal text-marca-noche focus:border-marca-violeta focus:outline-none"
        />
      </div>
      <input type="hidden" name={name} value={value} />
      <input
        type="range"
        min={COORD_MIN}
        max={COORD_MAX}
        step={0.5}
        value={Math.max(COORD_MIN, Math.min(COORD_MAX, value))}
        onChange={(event) => onChange(Number(event.target.value))}
        aria-label={`${groupLabel} ${label}`}
        className="w-full accent-marca-violeta"
      />
      {fuera && (
        <span className="text-xs text-marca-rojo">
          Tiene que estar entre {COORD_MIN} y {COORD_MAX}.
        </span>
      )}
    </div>
  );
}

// Grupo repetido para los 4 elementos con posición propia (ícono de género, ícono de rasgo, Poder,
// Puntaje): el CENTRO del elemento, X e Y de -100 a 100. El tamaño se pasa por separado, no acá.
function CenterFields({
  label,
  namePrefix,
  value,
  onChange,
}: {
  label: string;
  namePrefix: string;
  value: CardTemplateCenter;
  onChange: (value: CardTemplateCenter) => void;
}) {
  return (
    <div className="flex flex-col gap-2">
      <span className="text-xs font-bold uppercase tracking-wide text-marca-noche/50">
        {label}
      </span>
      <div className="grid grid-cols-2 gap-3">
        <CoordField
          label="X"
          groupLabel={label}
          name={`${namePrefix}_x`}
          value={value.x}
          onChange={(v) => onChange({ ...value, x: v })}
        />
        <CoordField
          label="Y"
          groupLabel={label}
          name={`${namePrefix}_y`}
          value={value.y}
          onChange={(v) => onChange({ ...value, y: v })}
        />
      </div>
    </div>
  );
}

const CENTER_HELP =
  "Cada elemento se ubica por su centro. 0, 0 es el centro de la carta; X positivo va a la derecha e Y positivo hacia arriba. -100 y 100 son los bordes de la carta: con 100 se ve la mitad del elemento.";

export function CardTemplateForm({
  initialTemplate,
  initialFontUrl,
  initialSample,
  sampleOptions,
  loadSample = loadSampleCard,
}: {
  initialTemplate: CardTemplate;
  initialFontUrl: string | null;
  // La carta con la que arranca la vista previa, y todas las cartas con imagen para buscar otra por nombre.
  initialSample: TemplateSampleCard | null;
  sampleOptions: PickableCard[];
  // Solo se cambia para probar la pantalla sin sesión de admin.
  loadSample?: (id: string) => Promise<{ card: TemplateSampleCard } | { error: string }>;
}) {
  const [pending, startTransition] = useTransition();
  const [error, setError] = useState<string | null>(null);
  const [success, setSuccess] = useState(false);
  const [template, setTemplate] = useState<CardTemplate>(initialTemplate);
  const [marcoPreviewUrl, setMarcoPreviewUrl] = useState(initialTemplate.marco_url);
  const [fontFileName, setFontFileName] = useState<string | null>(null);
  // La carta de ejemplo se busca por nombre (la lista fija de antes solo traía unas pocas y no se actualizaba). Mientras
  // se busca otra o se carga, la vista previa sigue mostrando la actual.
  const [sample, setSample] = useState<TemplateSampleCard | null>(initialSample);
  const [searching, setSearching] = useState(false);
  const [loadingSample, setLoadingSample] = useState(false);
  const [sampleError, setSampleError] = useState<string | null>(null);
  const sampleRequest = useRef(0);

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

  const update = <K extends keyof CardTemplate>(key: K, value: CardTemplate[K]) =>
    setTemplate((prev) => ({ ...prev, [key]: value }));

  const updateZona = <K extends keyof CardTemplate["zona_nombre"]>(
    key: K,
    value: CardTemplate["zona_nombre"][K],
  ) => setTemplate((prev) => ({ ...prev, zona_nombre: { ...prev.zona_nombre, [key]: value } }));

  const updateCredito = <K extends keyof CardTemplate["credito"]>(
    key: K,
    value: CardTemplate["credito"][K],
  ) => setTemplate((prev) => ({ ...prev, credito: { ...prev.credito, [key]: value } }));

  const handleSubmit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setError(null);
    setSuccess(false);
    const formData = new FormData(event.currentTarget);

    startTransition(async () => {
      try {
        await updateCardTemplate(formData);
        setSuccess(true);
      } catch (err) {
        setError(err instanceof Error ? err.message : "Error inesperado.");
      }
    });
  };

  if (!sample) {
    return (
      <p className="text-sm text-marca-noche/60">
        Necesitas al menos una carta con imagen para poder ajustar la plantilla con vista
        previa en vivo.
      </p>
    );
  }

  return (
    <form onSubmit={handleSubmit} className="flex flex-col gap-4">
      <h2 className="text-xl">Plantilla de carta</h2>
      <ErrorMessage message={error} />
      {success && (
        <p className="rounded border border-marca-violeta/40 bg-marca-violeta/10 px-3 py-2 text-sm text-marca-violeta">
          Plantilla actualizada.
        </p>
      )}

      <div className="grid gap-6 lg:grid-cols-[minmax(0,1fr)_400px]">
        <div className="flex flex-col gap-5">
          <ImageUploadField
            label="Marco"
            name="marco"
            initialPreviewUrl={marcoPreviewUrl}
            hint="PNG con transparencia recomendado, cubre toda la carta."
            onFileChange={(file) => {
              if (file) setMarcoPreviewUrl(URL.createObjectURL(file));
            }}
          />

          <label className="flex flex-col gap-1">
            <span className="text-sm font-semibold text-marca-noche">Fuente del nombre</span>
            <input
              type="file"
              name="card_name_font"
              accept=".woff2,.woff,.ttf,.otf"
              onChange={(event) => setFontFileName(event.target.files?.[0]?.name ?? null)}
              className="text-sm text-marca-noche file:mr-2 file:rounded file:border-0 file:bg-marca-violeta file:px-3 file:py-1.5 file:text-sm file:font-semibold file:text-white"
            />
            <span className="text-xs text-marca-noche/60">
              {fontFileName
                ? `Nueva fuente: ${fontFileName}`
                : initialFontUrl
                  ? "Ya hay una fuente cargada. Subir otra la reemplaza."
                  : "Sin fuente propia todavía: se usa Titillium Web."}
            </span>
          </label>

          <fieldset className="flex flex-col gap-3 rounded-lg border border-marca-noche/10 p-4">
            <legend className="px-1 text-sm font-bold uppercase tracking-wide text-marca-noche/60">
              Zona del nombre
            </legend>
            <div className="grid grid-cols-2 gap-4">
              <SliderField label="X" name="zona_nombre_x" min={0} max={100} step={1} value={template.zona_nombre.x} onChange={(v) => updateZona("x", v)} />
              <SliderField label="Y" name="zona_nombre_y" min={0} max={100} step={1} value={template.zona_nombre.y} onChange={(v) => updateZona("y", v)} />
              <SliderField label="Ancho" name="zona_nombre_ancho" min={0} max={100} step={1} value={template.zona_nombre.ancho} onChange={(v) => updateZona("ancho", v)} />
              <SliderField label="Alto" name="zona_nombre_alto" min={0} max={100} step={1} value={template.zona_nombre.alto} onChange={(v) => updateZona("alto", v)} />
              <SliderField label="Ángulo" name="zona_nombre_angulo" min={-180} max={180} step={1} value={template.zona_nombre.angulo} onChange={(v) => updateZona("angulo", v)} />
            </div>
            <p className="text-xs text-marca-noche/60">
              El tamaño y el interlineado del nombre se ajustan por carta, en /admin/cards -- acá
              solo se define dónde va la zona y con qué rotación.
            </p>
          </fieldset>

          <fieldset className="flex flex-col gap-4 rounded-lg border border-marca-noche/10 p-4">
            <legend className="px-1 text-sm font-bold uppercase tracking-wide text-marca-noche/60">
              Íconos de Género y Rasgo
            </legend>
            <SliderField label="Tamaño (compartido)" name="tamano_iconos" min={1} max={40} step={0.5} value={template["tamaño_iconos"]} onChange={(v) => update("tamaño_iconos", v)} />
            <p className="text-xs text-marca-noche/60">{CENTER_HELP}</p>
            <div className="grid gap-4 sm:grid-cols-2">
              <CenterFields
                label="Género"
                namePrefix="icono_genero"
                value={template.icono_genero}
                onChange={(v) => update("icono_genero", v)}
              />
              <CenterFields
                label="Rasgo"
                namePrefix="icono_rasgo"
                value={template.icono_rasgo}
                onChange={(v) => update("icono_rasgo", v)}
              />
            </div>
          </fieldset>

          <fieldset className="flex flex-col gap-4 rounded-lg border border-marca-noche/10 p-4">
            <legend className="px-1 text-sm font-bold uppercase tracking-wide text-marca-noche/60">
              Poder y Puntaje
            </legend>
            <div className="grid grid-cols-2 gap-4">
              <SliderField label="Tamaño Poder" name="tamano_poder" min={1} max={30} step={0.5} value={template["tamaño_poder"]} onChange={(v) => update("tamaño_poder", v)} />
              <SliderField label="Tamaño Puntaje" name="tamano_score" min={1} max={30} step={0.5} value={template["tamaño_score"]} onChange={(v) => update("tamaño_score", v)} />
            </div>
            <SliderField label="Altura (compartida)" name="altura_poder_score" min={50} max={200} step={5} value={template["altura_poder_score"]} onChange={(v) => update("altura_poder_score", v)} />
            <p className="text-xs text-marca-noche/60">
              Altura estira o achica solo lo alto de los números (100 = normal), sin cambiar su
              ancho, desde su centro: cambiar la altura no mueve el número. No aplica al nombre.
            </p>
            <p className="text-xs text-marca-noche/60">{CENTER_HELP}</p>
            <div className="grid gap-4 sm:grid-cols-2">
              <CenterFields
                label="Poder"
                namePrefix="poder"
                value={template.poder}
                onChange={(v) => update("poder", v)}
              />
              <CenterFields
                label="Puntaje"
                namePrefix="score"
                value={template.score}
                onChange={(v) => update("score", v)}
              />
            </div>
          </fieldset>

          <fieldset className="flex flex-col gap-3 rounded-lg border border-marca-noche/10 p-4">
            <legend className="px-1 text-sm font-bold uppercase tracking-wide text-marca-noche/60">
              Línea de crédito (impresión y postal)
            </legend>
            <p className="text-xs text-marca-noche/60">Siempre queda centrada horizontalmente.</p>
            <div className="grid grid-cols-2 gap-4">
              <SliderField label="Tamaño" name="credito_tamano" min={1} max={12} step={0.2} value={template.credito["tamaño"]} onChange={(v) => updateCredito("tamaño", v)} />
              <SliderField label="Offset Y" name="credito_offset_y" min={0} max={20} step={0.5} value={template.credito.offset_y} onChange={(v) => updateCredito("offset_y", v)} />
            </div>
            <p className="text-xs text-marca-noche/60">
              ≈ {(template.credito["tamaño"] * 1.786).toFixed(1)}pt en la carta impresa (63mm de
              ancho). Se calculó 7-8pt como legible; por debajo de 5pt cuesta leerlo incluso
              impreso.
            </p>
          </fieldset>

          <SubmitButton pending={pending}>Guardar plantilla</SubmitButton>
        </div>

        <StickyPreview>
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
              <img
                src={sample.image_front_url}
                alt={sample.name}
                className="absolute inset-0 h-full w-full object-cover"
              />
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
              genre={sample.genre}
              trait={sample.trait}
            />
          </PreviewCardBox>
        </StickyPreview>
      </div>
    </form>
  );
}
