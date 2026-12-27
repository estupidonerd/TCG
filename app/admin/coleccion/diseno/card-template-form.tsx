"use client";

import { useState, useTransition, type FormEvent } from "react";
import { FieldGroup } from "@/components/admin/field-group";
import { ImageUploadField } from "@/components/admin/image-upload-field";
import { SubmitButton, ErrorMessage } from "@/components/admin/submit-button";
import { COORD_MAX, COORD_MIN } from "@/lib/cards/template";
import type { CardTemplate, CardTemplateCenter } from "@/lib/supabase/types";
import { updateCardTemplate } from "@/app/admin/sitio/ajustes/actions";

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
      <span className="text-xs font-bold uppercase tracking-wide text-marca-noche/50">{label}</span>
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

// El formulario de la plantilla. Carga la plantilla entera y la envía entera: todos sus campos siguen en la página
// aunque la sección esté plegada. La plantilla en edición vive fuera, para que la vista previa la vea.
export function CardTemplateForm({
  template,
  onChange,
  marcoPreviewUrl,
  onMarco,
  initialFontUrl,
}: {
  template: CardTemplate;
  onChange: (update: (previous: CardTemplate) => CardTemplate) => void;
  marcoPreviewUrl: string | null;
  onMarco: (url: string) => void;
  initialFontUrl: string | null;
}) {
  const [pending, startTransition] = useTransition();
  const [error, setError] = useState<string | null>(null);
  const [success, setSuccess] = useState(false);
  const [fontFileName, setFontFileName] = useState<string | null>(null);

  const update = <K extends keyof CardTemplate>(key: K, value: CardTemplate[K]) =>
    onChange((prev) => ({ ...prev, [key]: value }));

  const updateZona = <K extends keyof CardTemplate["zona_nombre"]>(
    key: K,
    value: CardTemplate["zona_nombre"][K],
  ) => onChange((prev) => ({ ...prev, zona_nombre: { ...prev.zona_nombre, [key]: value } }));

  const updateCredito = <K extends keyof CardTemplate["credito"]>(
    key: K,
    value: CardTemplate["credito"][K],
  ) => onChange((prev) => ({ ...prev, credito: { ...prev.credito, [key]: value } }));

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

  return (
    <form onSubmit={handleSubmit} className="flex flex-col gap-4">
      <FieldGroup title="Archivos">
        <div className="min-w-0 sm:col-span-2">
          <ImageUploadField
            label="Marco"
            name="marco"
            initialPreviewUrl={marcoPreviewUrl}
            hint="PNG con transparencia recomendado, cubre toda la carta."
            onFileChange={(file) => {
              if (file) onMarco(URL.createObjectURL(file));
            }}
          />
        </div>

        <label className="flex min-w-0 flex-col gap-1 sm:col-span-2">
          <span className="text-sm font-semibold text-marca-noche">Fuente del nombre</span>
          <input
            type="file"
            name="card_name_font"
            accept=".woff2,.woff,.ttf,.otf"
            onChange={(event) => setFontFileName(event.target.files?.[0]?.name ?? null)}
            className="w-full min-w-0 text-sm text-marca-noche file:mr-2 file:rounded file:border-0 file:bg-marca-violeta file:px-3 file:py-1.5 file:text-sm file:font-semibold file:text-white"
          />
          <span className="text-xs text-marca-noche/60">
            {fontFileName
              ? `Nueva fuente: ${fontFileName}`
              : initialFontUrl
                ? "Ya hay una fuente cargada. Subir otra la reemplaza."
                : "Sin fuente propia todavía: se usa Titillium Web."}
          </span>
        </label>
      </FieldGroup>

      <FieldGroup
        title="Zona del nombre"
        note="Dónde cae el nombre y con qué rotación. Su tamaño e interlineado se ajustan en cada carta, en Colección > Cartas."
      >
        <SliderField label="X" name="zona_nombre_x" min={0} max={100} step={1} value={template.zona_nombre.x} onChange={(v) => updateZona("x", v)} />
        <SliderField label="Y" name="zona_nombre_y" min={0} max={100} step={1} value={template.zona_nombre.y} onChange={(v) => updateZona("y", v)} />
        <SliderField label="Ancho" name="zona_nombre_ancho" min={0} max={100} step={1} value={template.zona_nombre.ancho} onChange={(v) => updateZona("ancho", v)} />
        <SliderField label="Alto" name="zona_nombre_alto" min={0} max={100} step={1} value={template.zona_nombre.alto} onChange={(v) => updateZona("alto", v)} />
        <SliderField label="Ángulo" name="zona_nombre_angulo" min={-180} max={180} step={1} value={template.zona_nombre.angulo} onChange={(v) => updateZona("angulo", v)} />
      </FieldGroup>

      <FieldGroup title="Íconos de Género y Rasgo" note={CENTER_HELP}>
        <div className="sm:col-span-2">
          <SliderField label="Tamaño (compartido)" name="tamano_iconos" min={1} max={40} step={0.5} value={template["tamaño_iconos"]} onChange={(v) => update("tamaño_iconos", v)} />
        </div>
        <CenterFields label="Género" namePrefix="icono_genero" value={template.icono_genero} onChange={(v) => update("icono_genero", v)} />
        <CenterFields label="Rasgo" namePrefix="icono_rasgo" value={template.icono_rasgo} onChange={(v) => update("icono_rasgo", v)} />
      </FieldGroup>

      <FieldGroup
        title="Poder y Puntaje"
        note="Se ubican por su centro, como los íconos. La altura estira o achica solo lo alto de los números (100 = normal), sin moverlos ni tocar el nombre."
      >
        <SliderField label="Tamaño Poder" name="tamano_poder" min={1} max={30} step={0.5} value={template["tamaño_poder"]} onChange={(v) => update("tamaño_poder", v)} />
        <SliderField label="Tamaño Puntaje" name="tamano_score" min={1} max={30} step={0.5} value={template["tamaño_score"]} onChange={(v) => update("tamaño_score", v)} />
        <div className="sm:col-span-2">
          <SliderField label="Altura (compartida)" name="altura_poder_score" min={50} max={200} step={5} value={template["altura_poder_score"]} onChange={(v) => update("altura_poder_score", v)} />
        </div>
        <CenterFields label="Poder" namePrefix="poder" value={template.poder} onChange={(v) => update("poder", v)} />
        <CenterFields label="Puntaje" namePrefix="score" value={template.score} onChange={(v) => update("score", v)} />
      </FieldGroup>

      <FieldGroup title="Línea de crédito" note="Sale en impresión y postal, siempre centrada de lado a lado.">
        <SliderField label="Tamaño" name="credito_tamano" min={1} max={12} step={0.2} value={template.credito["tamaño"]} onChange={(v) => updateCredito("tamaño", v)} />
        <SliderField label="Offset Y" name="credito_offset_y" min={0} max={20} step={0.5} value={template.credito.offset_y} onChange={(v) => updateCredito("offset_y", v)} />
        <p className="text-xs text-marca-noche/60 sm:col-span-2">
          ≈ {(template.credito["tamaño"] * 1.786).toFixed(1)}pt en la carta impresa (63mm de ancho). Se calculó 7-8pt como
          legible; por debajo de 5pt cuesta leerlo incluso impreso.
        </p>
      </FieldGroup>

      <ErrorMessage message={error} />
      {success && (
        <p role="status" className="rounded border border-marca-violeta/40 bg-marca-violeta/10 px-3 py-2 text-sm text-marca-violeta">
          Plantilla actualizada.
        </p>
      )}
      <div>
        <SubmitButton pending={pending}>Guardar</SubmitButton>
      </div>
    </form>
  );
}
