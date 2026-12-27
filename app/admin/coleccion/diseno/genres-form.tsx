"use client";

import { useEffect, useState, useTransition, type FormEvent } from "react";
import { ColorField } from "@/components/admin/color-field";
import { FramePreview } from "@/components/admin/frame-preview";
import { IconTileField } from "@/components/admin/icon-tile-field";
import { SubmitButton, ErrorMessage } from "@/components/admin/submit-button";
import { genreFields } from "@/lib/admin/catalog-fields";
import { resolveCardFrame, validHex } from "@/lib/cards/frame";
import type { Genre } from "@/lib/supabase/types";
import { updateGenres } from "@/app/admin/sitio/ajustes/actions";

// Lo que la fila tiene puesto ahora, guardado o no: lo usa la vista previa.
export type GenreDraft = {
  color_hex: string | null;
  frame_recolor: boolean;
  frame_color_hex: string | null;
  icon_url?: string;
};

// Una fila por género. El campo del color del ícono (color_<id>) siempre está montado: updateGenres lee el de todos los
// géneros y, si falta, lo guarda como vacío. El del marco (frame_color_<id>) solo existe con la casilla marcada.
function GenreRow({
  genre,
  marcoUrl,
  onDraft,
}: {
  genre: Genre;
  marcoUrl: string | null;
  onDraft: (id: string, draft: GenreDraft) => void;
}) {
  const names = genreFields(genre.id);
  const [color, setColor] = useState<string | null>(validHex(genre.color_hex));
  const [recolor, setRecolor] = useState(genre.frame_recolor === true);
  const [frameColor, setFrameColor] = useState<string | null>(validHex(genre.frame_color_hex));
  const [iconUrl, setIconUrl] = useState<string | null>(null);

  // Al llegar un ícono guardado nuevo, deja de valer el que se había elegido.
  useEffect(() => setIconUrl(null), [genre.icon_url]);
  useEffect(() => {
    onDraft(genre.id, {
      color_hex: color,
      frame_recolor: recolor,
      frame_color_hex: frameColor,
      ...(iconUrl ? { icon_url: iconUrl } : {}),
    });
  }, [genre.id, color, recolor, frameColor, iconUrl, onDraft]);

  return (
    <div className="flex flex-col gap-2 rounded-lg border border-marca-noche/10 p-3">
      <div className="flex flex-wrap items-center gap-x-5 gap-y-3">
        <div className="flex min-w-0 items-center gap-3 sm:w-52">
          {/* El tile se vuelve a montar cuando llega un ícono guardado nuevo, así «Nuevo» se apaga al guardar. */}
          <IconTileField
            key={genre.icon_url ?? "sin-icono"}
            name={names.icon}
            label={genre.name}
            initialUrl={genre.icon_url}
            color={color}
            onChange={setIconUrl}
          />
          <span className="min-w-0 truncate text-sm font-bold uppercase tracking-wide text-marca-noche/70">
            {genre.name}
          </span>
        </div>

        <ColorField
          label="Color del ícono"
          name={names.color}
          defaultValue={genre.color_hex}
          onTextChange={(text) => setColor(validHex(text.trim()))}
          compact
        />

        <label className="flex items-center gap-2 text-sm font-semibold text-marca-noche">
          <input
            type="checkbox"
            name={names.frameRecolor}
            checked={recolor}
            onChange={(event) => setRecolor(event.target.checked)}
            className="h-4 w-4 accent-marca-violeta"
          />
          Recolorear el marco
        </label>

        {recolor && (
          <div className="flex items-end gap-3">
            <ColorField
              label="Color del marco"
              name={names.frameColor}
              defaultValue={frameColor}
              onChange={setFrameColor}
              compact
            />
            {marcoUrl && (
              <FramePreview
                small
                frame={resolveCardFrame({ marco_url: marcoUrl }, { frame_recolor: true, frame_color_hex: frameColor }, null)}
              />
            )}
          </div>
        )}
      </div>

      {recolor && !marcoUrl && (
        <p className="text-xs text-marca-noche/60">
          Sube primero el marco en la plantilla de carta para ver la vista previa.
        </p>
      )}
    </div>
  );
}

export function GenresForm({
  genres,
  marcoUrl,
  onDraft,
}: {
  genres: Genre[];
  marcoUrl: string | null;
  onDraft: (id: string, draft: GenreDraft) => void;
}) {
  const [pending, startTransition] = useTransition();
  const [error, setError] = useState<string | null>(null);
  const [success, setSuccess] = useState(false);

  const handleSubmit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setError(null);
    setSuccess(false);
    const formData = new FormData(event.currentTarget);

    startTransition(async () => {
      try {
        await updateGenres(formData);
        setSuccess(true);
      } catch (err) {
        setError(err instanceof Error ? err.message : "Error inesperado.");
      }
    });
  };

  return (
    <form onSubmit={handleSubmit} className="flex flex-col gap-4">
      <p className="text-xs text-marca-noche/60">
        Toca el cuadrito para cambiar el ícono (PNG con transparencia recomendado). Se ve del color del género, como
        lo ve el jugador.
      </p>

      <div className="flex flex-col gap-2">
        {genres.map((genre) => (
          <GenreRow key={genre.id} genre={genre} marcoUrl={marcoUrl} onDraft={onDraft} />
        ))}
      </div>

      <div>
        <SubmitButton pending={pending}>Guardar</SubmitButton>
      </div>
      <ErrorMessage message={error} />
      {success && (
        <p className="rounded border border-marca-violeta/40 bg-marca-violeta/10 px-3 py-2 text-sm text-marca-violeta">
          Géneros actualizados.
        </p>
      )}
    </form>
  );
}
