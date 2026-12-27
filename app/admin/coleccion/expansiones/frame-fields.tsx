"use client";

import { useState, type ChangeEvent } from "react";
import { ColorField } from "@/components/admin/color-field";
import { FormField, fieldInputClass } from "@/components/admin/form-field";
import { CardArtOverlay } from "@/components/cards/card-art-overlay";
import { validHex, type FrameMode, type SetFrame } from "@/lib/cards/frame";
import type { CardSet, CardTemplate, Genre, Trait } from "@/lib/supabase/types";

// Con qué se dibuja la vista previa: la plantilla del juego y un género y un rasgo de ejemplo.
export type FramePreviewData = {
  template: CardTemplate | null;
  genre: Genre | null;
  trait: Trait | null;
};

const MODE_LABELS: Record<FrameMode, string> = {
  generic: "Marco genérico",
  color: "Color propio",
  own: "Marco propio",
  none: "Sin marco",
};

const MODE_HINTS: Record<FrameMode, string> = {
  generic: "El marco del juego. Si el género de la carta tiene un color de marco, se usa ese.",
  color: "El marco del juego, recoloreado con este color en todas las cartas de la expansión.",
  own: "Una imagen propia, tal cual, en todas las cartas de la expansión.",
  none: "Las cartas de la expansión no llevan marco.",
};

// Sección «Marco» del editor de expansiones. Los campos viajan en el FormData del form padre.
export function FrameFields({ initialSet, preview }: { initialSet?: CardSet; preview: FramePreviewData }) {
  const [mode, setMode] = useState<FrameMode>(initialSet?.frame_mode ?? "generic");
  const [color, setColor] = useState<string | null>(validHex(initialSet?.frame_color_hex));
  const [url, setUrl] = useState<string | null>(initialSet?.frame_url ?? null);
  const [customIcons, setCustomIcons] = useState(validHex(initialSet?.icon_color_hex) !== null);
  const [iconColor, setIconColor] = useState<string | null>(validHex(initialSet?.icon_color_hex));
  const [removed, setRemoved] = useState(false);
  // Remonta el input de archivo para vaciarlo al quitar la imagen.
  const [inputKey, setInputKey] = useState(0);

  const handleFile = (event: ChangeEvent<HTMLInputElement>) => {
    const file = event.target.files?.[0];
    if (!file) return;
    setUrl(URL.createObjectURL(file));
    setRemoved(false);
  };

  const handleRemove = () => {
    setUrl(null);
    setRemoved(true);
    setInputKey((key) => key + 1);
  };

  const cardSet: SetFrame = {
    frame_mode: mode,
    frame_color_hex: color,
    frame_url: url,
    icon_color_hex: customIcons ? iconColor : null,
  };

  return (
    <fieldset className="flex flex-col gap-3 rounded-lg border border-marca-noche/10 p-4">
      <legend className="px-1 text-sm font-bold uppercase tracking-wide text-marca-noche/70">Marco</legend>

      <FormField label="Tipo de marco" hint={MODE_HINTS[mode]}>
        <select
          name="frame_mode"
          value={mode}
          onChange={(event) => setMode(event.target.value as FrameMode)}
          className={fieldInputClass}
        >
          {(Object.keys(MODE_LABELS) as FrameMode[]).map((key) => (
            <option key={key} value={key}>
              {MODE_LABELS[key]}
            </option>
          ))}
        </select>
      </FormField>

      {mode === "color" && (
        <ColorField
          label="Color del marco"
          name="frame_color_hex"
          defaultValue={color}
          onChange={setColor}
        />
      )}

      {/* Oculto en vez de desmontado: así el archivo ya elegido no se pierde al cambiar de modo y volver. */}
      <div className={mode === "own" ? "flex flex-col gap-2" : "hidden"}>
        <label className="flex flex-col gap-1">
          <span className="text-sm font-semibold text-marca-noche">Imagen del marco</span>
          <input
            key={inputKey}
            type="file"
            name="frame_file"
            accept="image/png,image/webp"
            onChange={handleFile}
            className="text-sm text-marca-noche file:mr-2 file:rounded file:border-0 file:bg-marca-violeta file:px-3 file:py-1.5 file:text-sm file:font-semibold file:text-white"
          />
          <span className="text-xs text-marca-noche/60">
            PNG o WebP con transparencia, hasta 8 MB, en proporción de carta (63 x 88).
          </span>
        </label>
        {url && (
          <button
            type="button"
            onClick={handleRemove}
            className="self-start text-sm font-semibold text-marca-rojo hover:underline"
          >
            Quitar imagen
          </button>
        )}
      </div>
      {removed && <input type="hidden" name="frame_remove" value="on" />}

      {mode !== "generic" && (
        <div className="flex flex-col gap-3">
          <label className="flex flex-col gap-1">
            <span className="flex items-center gap-2 text-sm font-semibold text-marca-noche">
              <input
                type="checkbox"
                name="icon_color_custom"
                checked={customIcons}
                onChange={(event) => setCustomIcons(event.target.checked)}
                className="h-4 w-4 accent-marca-violeta"
              />
              Cambiar el color de los íconos
            </span>
            <span className="text-xs text-marca-noche/60">
              Íconos de género y de rasgo, Poder y Puntaje, solo en esta expansión. Sin marcar, usan el color del
              género de cada carta.
            </span>
          </label>
          {customIcons && (
            <ColorField label="Color de los íconos" name="icon_color_hex" defaultValue={iconColor} onChange={setIconColor} />
          )}
        </div>
      )}

      {mode === "own" && !url ? (
        <p className="text-xs text-marca-noche/60">Todavía no hay imagen: súbela para poder guardar.</p>
      ) : (
        <div className="flex flex-col items-center gap-1">
          <div className="relative aspect-[5/7] w-40 overflow-hidden rounded-md bg-marca-noche/40">
            <CardArtOverlay
              variant="coleccion"
              template={preview.template}
              cardSet={cardSet}
              name=""
              useCardNameAsDisplay
              power={5}
              score={7}
              genre={preview.genre}
              trait={preview.trait}
            />
          </div>
          <span className="text-[10px] text-marca-noche/50">
            Vista previa{preview.genre ? ` (con el género ${preview.genre.name})` : ""}
          </span>
        </div>
      )}
    </fieldset>
  );
}
