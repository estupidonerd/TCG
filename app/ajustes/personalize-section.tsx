"use client";

import { useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { BackPreview, SkinPreview } from "@/components/cosmetics/previews";
import { createClient } from "@/lib/supabase/client";
import type { PreviewCard } from "@/lib/cosmetics/preview-card";
import { equipErrorText, isDirty, previewOf, selectionFrom, thumbOf, type Selection } from "@/lib/cosmetics/personalize";
import type { MyCosmetics, PlayerCosmetic } from "@/lib/cosmetics/types";

// Un selector: «Base» (lo oficial) y lo que tiene el jugador, con su imagen chica. Es un grupo de opciones
// (radio): una sola elegida.
function Picker({
  label,
  hint,
  items,
  value,
  onChange,
  baseThumb,
}: {
  label: string;
  hint: string;
  items: PlayerCosmetic[];
  value: string | null;
  onChange: (id: string | null) => void;
  baseThumb: string;
}) {
  const tile = (selected: boolean) =>
    `flex min-h-11 touch-manipulation flex-col items-center gap-1.5 rounded-xl border-2 bg-surface p-2 text-center transition-colors ${
      selected ? "border-accent" : "border-line hover:border-line-strong"
    }`;
  return (
    <fieldset className="flex flex-col gap-2">
      <legend className="text-sm font-bold text-fg">{label}</legend>
      <p className="text-xs text-muted">{hint}</p>
      <div role="radiogroup" aria-label={label} className="grid grid-cols-3 gap-2 sm:grid-cols-4">
        <button type="button" role="radio" aria-checked={value === null} onClick={() => onChange(null)} className={tile(value === null)}>
          <span className="flex aspect-square w-full items-center justify-center rounded-lg bg-page text-xs font-bold uppercase text-muted">
            {baseThumb}
          </span>
          <span className="text-xs font-semibold text-fg">Base</span>
        </button>
        {items.map((item) => {
          const thumb = thumbOf(item);
          return (
            <button
              key={item.id}
              type="button"
              role="radio"
              aria-checked={value === item.id}
              onClick={() => onChange(item.id)}
              className={tile(value === item.id)}
            >
              <span className="flex aspect-square w-full items-center justify-center overflow-hidden rounded-lg bg-page">
                {thumb ? (
                  // eslint-disable-next-line @next/next/no-img-element -- imagen chica del bucket cosmetics
                  <img src={thumb} alt="" className="h-full w-full object-contain" draggable={false} />
                ) : (
                  <span className="text-xs text-muted">Sin imagen</span>
                )}
              </span>
              <span className="line-clamp-2 text-xs font-semibold text-fg">{item.name}</span>
            </button>
          );
        })}
      </div>
    </fieldset>
  );
}

// «Personalizar»: la skin (cover y mat) y el dorso de las cartas. Solo sale con algo que elegir. Guardar llama a
// equip_cosmetics, que fija las dos ranuras de una vez; lo equipado se usa solo en las pantallas del propio jugador
// (nunca en intercambios, otros jugadores ni impresión).
export function PersonalizeSection({ initial, previewCard }: { initial: MyCosmetics; previewCard: PreviewCard | null }) {
  const router = useRouter();
  const [saved, setSaved] = useState<Selection>(() => selectionFrom(initial));
  const [selection, setSelection] = useState<Selection>(saved);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();

  const skins = initial.owned.filter((c) => c.kind === "skin");
  const backs = initial.owned.filter((c) => c.kind === "back");
  const preview = previewOf(selection, initial.owned);
  const dirty = isDirty(selection, saved);

  function pick(next: Selection) {
    setSelection(next);
    setNotice(null);
    setError(null);
  }

  function onSave() {
    setError(null);
    setNotice(null);
    startTransition(async () => {
      const { error: rpcError } = await createClient().rpc("equip_cosmetics", {
        p_skin_id: selection.skinId,
        p_back_id: selection.backId,
      });
      if (rpcError) {
        setError(equipErrorText(rpcError.message));
        return;
      }
      setSaved(selection);
      setNotice("Guardado.");
      // El layout vuelve a leer lo equipado: el mat, el dorso y el cover se aplican en las demás pantallas.
      router.refresh();
    });
  }

  return (
    <section aria-labelledby="personalizar" className="flex flex-col gap-4 rounded-xl border border-line bg-surface p-4">
      <div className="flex flex-col gap-1">
        <h2 id="personalizar" className="text-lg font-bold text-fg">
          Personalizar
        </h2>
        <p className="text-sm text-muted">
          Elige cómo ves tus cartas. Solo lo ves tú: en los intercambios, para los demás jugadores y al imprimir, las cartas
          siguen con su dorso y su marco oficiales.
        </p>
      </div>

      <div className="grid gap-5 md:grid-cols-[minmax(0,1fr)_minmax(0,16rem)]">
        <div className="flex flex-col gap-5">
          {initial.has_skin && (
            <Picker
              label="Skin"
              hint="El marco alrededor de la carta en su detalle y el fondo de tus pantallas."
              items={skins}
              value={selection.skinId}
              onChange={(id) => pick({ ...selection, skinId: id })}
              baseThumb="Sin skin"
            />
          )}
          {initial.has_back && (
            <Picker
              label="Dorso"
              hint="El dorso de tus cartas al abrir un sobre y al darles la vuelta."
              items={backs}
              value={selection.backId}
              onChange={(id) => pick({ ...selection, backId: id })}
              baseThumb="Oficial"
            />
          )}
        </div>

        <div className="flex flex-col gap-3" aria-label="Vista previa">
          <p className="text-xs font-bold uppercase tracking-wide text-muted">Así se verá</p>
          {initial.has_skin && <SkinPreview card={previewCard} coverUrl={preview.coverUrl} matUrl={preview.matUrl} />}
          {initial.has_back && <BackPreview backUrl={preview.backUrl} />}
        </div>
      </div>

      <div className="flex flex-col items-start gap-2">
        <button
          type="button"
          onClick={onSave}
          disabled={!dirty || pending}
          className="min-h-11 touch-manipulation rounded-xl bg-primary px-5 text-sm font-bold text-on-primary-soft transition-opacity hover:opacity-90 disabled:cursor-not-allowed disabled:opacity-50"
        >
          {pending ? "Guardando…" : "Guardar"}
        </button>
        {notice && (
          <p role="status" className="text-sm font-semibold text-fg">
            {notice}
          </p>
        )}
        {error && (
          <p role="alert" className="rounded-lg border border-danger/40 bg-danger/10 px-3 py-2 text-sm font-semibold text-danger">
            {error}
          </p>
        )}
      </div>
    </section>
  );
}
