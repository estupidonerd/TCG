"use client";

import { useEffect, useState, useTransition, type FormEvent } from "react";
import { IconTileField } from "@/components/admin/icon-tile-field";
import { SubmitButton, ErrorMessage } from "@/components/admin/submit-button";
import { traitFields } from "@/lib/admin/catalog-fields";
import type { Trait } from "@/lib/supabase/types";
import { updateTraits } from "@/app/admin/sitio/ajustes/actions";

function TraitTile({ trait, onIcon }: { trait: Trait; onIcon: (id: string, url: string | null) => void }) {
  // Al llegar un ícono guardado nuevo, deja de valer el que se había elegido.
  useEffect(() => onIcon(trait.id, null), [trait.id, trait.icon_url, onIcon]);

  return (
    <div className="flex flex-col items-center gap-2 rounded-lg border border-marca-noche/10 p-3">
      <IconTileField
        key={trait.icon_url ?? "sin-icono"}
        name={traitFields(trait.id).icon}
        label={trait.name}
        initialUrl={trait.icon_url}
        size="lg"
        onChange={(url) => onIcon(trait.id, url)}
      />
      <span className="text-center text-xs font-bold uppercase tracking-wide text-marca-noche/70">{trait.name}</span>
    </div>
  );
}

export function TraitsForm({ traits, onIcon }: { traits: Trait[]; onIcon: (id: string, url: string | null) => void }) {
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
        await updateTraits(formData);
        setSuccess(true);
      } catch (err) {
        setError(err instanceof Error ? err.message : "Error inesperado.");
      }
    });
  };

  return (
    <form onSubmit={handleSubmit} className="flex flex-col gap-4">
      <p className="text-xs text-marca-noche/60">
        Toca el cuadrito para cambiar el ícono (PNG con transparencia recomendado). Se recolorea con el color del
        Género de cada carta; los Rasgos no tienen color propio.
      </p>

      <div className="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-5">
        {traits.map((trait) => (
          <TraitTile key={trait.id} trait={trait} onIcon={onIcon} />
        ))}
      </div>

      <div>
        <SubmitButton pending={pending}>Guardar</SubmitButton>
      </div>
      <ErrorMessage message={error} />
      {success && (
        <p className="rounded border border-marca-violeta/40 bg-marca-violeta/10 px-3 py-2 text-sm text-marca-violeta">
          Rasgos actualizados.
        </p>
      )}
    </form>
  );
}
