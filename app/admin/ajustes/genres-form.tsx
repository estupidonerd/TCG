"use client";

import { useState, useTransition, type FormEvent } from "react";
import { ImageUploadField } from "@/components/admin/image-upload-field";
import { ColorField } from "@/components/admin/color-field";
import { FramePreview } from "@/components/admin/frame-preview";
import { SubmitButton, ErrorMessage } from "@/components/admin/submit-button";
import { resolveCardFrame, validHex } from "@/lib/cards/frame";
import type { Genre } from "@/lib/supabase/types";
import { updateGenres } from "./actions";

function GenreFrameFields({ genre, marcoUrl }: { genre: Genre; marcoUrl: string | null }) {
  const [recolor, setRecolor] = useState(genre.frame_recolor === true);
  const [color, setColor] = useState<string | null>(validHex(genre.frame_color_hex));

  return (
    <div className="flex flex-col gap-3 border-t border-marca-noche/10 pt-3">
      <label className="flex items-center gap-2 text-sm font-semibold text-marca-noche">
        <input
          type="checkbox"
          name={`frame_recolor_${genre.id}`}
          checked={recolor}
          onChange={(event) => setRecolor(event.target.checked)}
          className="h-4 w-4 accent-marca-violeta"
        />
        Recolorear el marco
      </label>
      {recolor && (
        <div className="flex flex-wrap items-end justify-between gap-3">
          <ColorField label="Color del marco" name={`frame_color_${genre.id}`} defaultValue={color} onChange={setColor} />
          {marcoUrl ? (
            <FramePreview frame={resolveCardFrame({ marco_url: marcoUrl }, { frame_recolor: true, frame_color_hex: color }, null)} />
          ) : (
            <p className="text-xs text-marca-noche/60">Sube primero el marco en la plantilla de carta para ver la vista previa.</p>
          )}
        </div>
      )}
    </div>
  );
}

export function GenresForm({ genres, marcoUrl }: { genres: Genre[]; marcoUrl: string | null }) {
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
      <h2 className="text-xl">Géneros</h2>
      <ErrorMessage message={error} />
      {success && (
        <p className="rounded border border-marca-violeta/40 bg-marca-violeta/10 px-3 py-2 text-sm text-marca-violeta">
          Géneros actualizados.
        </p>
      )}

      <div className="grid gap-4 sm:grid-cols-2">
        {genres.map((genre) => (
          <div
            key={genre.id}
            className="flex flex-col gap-3 rounded-lg border border-marca-noche/10 p-4"
          >
            <span className="text-sm font-bold uppercase tracking-wide text-marca-noche/70">
              {genre.name}
            </span>
            <ImageUploadField
              label="Ícono"
              name={`icon_${genre.id}`}
              initialPreviewUrl={genre.icon_url}
              hint="PNG con transparencia recomendado."
            />
            <ColorField label="Color" name={`color_${genre.id}`} defaultValue={genre.color_hex} />
            <GenreFrameFields genre={genre} marcoUrl={marcoUrl} />
          </div>
        ))}
      </div>

      <SubmitButton pending={pending}>Guardar géneros</SubmitButton>
    </form>
  );
}
