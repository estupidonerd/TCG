"use client";

import { useRef, useState, useTransition, type FormEvent } from "react";
import { CollapsibleSection } from "@/components/admin/collapsible-section";
import { FieldGroup, FieldGroups } from "@/components/admin/field-group";
import { FormField, fieldInputClass } from "@/components/admin/form-field";
import { ImageUploadField } from "@/components/admin/image-upload-field";
import { SavedNote, useSavedNote } from "@/components/admin/saved-note";
import { ErrorMessage, SecondaryButton, SubmitButton } from "@/components/admin/submit-button";
import {
  BANNER_TEXT_MAX,
  BRAND_MAX_BYTES,
  DEFAULT_BANNER_COLOR,
  DEFAULT_BANNER_TEXT,
  isHexColor,
  PAINT_FLAG_OF,
  type BrandImageSlot,
  type HomeBrand,
  type PaintFlag,
} from "@/lib/home/brand";
import { removeBrandImage, setPaintDark, updateBanner, uploadBrandImage } from "./home-brand-actions";

const IMAGES: { slot: BrandImageSlot; label: string; hint: string }[] = [
  { slot: "brand_logo_horizontal_url", label: "Logo horizontal (escritorio)", hint: "1200 × 300, fondo transparente. Sin logo sale el texto." },
  { slot: "brand_logo_vertical_url", label: "Logo vertical (celular)", hint: "800 × 800, fondo transparente. Sin logo sale el texto." },
  { slot: "home_icon_url", label: "Ícono de Home (barra)", hint: "128 × 128, fondo transparente. Sin ícono sale el rayo." },
  { slot: "home_card_collection_url", label: "Tarjeta Colección", hint: "1200 × 1600, con lo importante al centro." },
  { slot: "home_card_arcade_url", label: "Tarjeta Arcade", hint: "1200 × 1600, con lo importante al centro." },
  { slot: "home_card_market_url", label: "Tarjeta Mercado", hint: "1200 × 1600, con lo importante al centro." },
  { slot: "home_card_workshop_url", label: "Tarjeta Taller", hint: "1200 × 1600, con lo importante al centro." },
];

const PAINT_HELP = {
  brand_logo_horizontal_url: "Para pintar en oscuro, el logo debe tener fondo transparente.",
  brand_logo_vertical_url: "Para pintar en oscuro, el logo debe tener fondo transparente.",
  home_icon_url: "Para pintar en oscuro, el ícono debe tener fondo transparente.",
} as const;

// «Pintar en oscuro»: se guarda al tocarlo.
function PaintToggle({ flag, initial, help }: { flag: PaintFlag; initial: boolean; help: string }) {
  const [on, setOn] = useState(initial);
  const [pending, start] = useTransition();
  const [error, setError] = useState<string | null>(null);
  const { saved, flash, clear } = useSavedNote();

  const change = (value: boolean) => {
    setOn(value);
    setError(null);
    clear();
    start(async () => {
      try {
        const result = await setPaintDark(flag, value);
        if ("error" in result) {
          setOn(!value);
          setError(result.error);
        } else flash();
      } catch {
        setOn(!value);
        setError("No se pudo guardar. Intenta de nuevo.");
      }
    });
  };

  return (
    <div className="flex flex-col gap-1">
      <label className="flex min-h-11 items-center gap-2 text-sm font-semibold text-marca-noche">
        <input type="checkbox" checked={on} disabled={pending} onChange={(e) => change(e.target.checked)} className="h-5 w-5 accent-marca-violeta" />
        Pintar en oscuro
        <SavedNote show={saved} />
      </label>
      <p className="text-xs text-marca-noche/60">{help}</p>
      <ErrorMessage message={error} />
    </div>
  );
}

// Un color: el selector del navegador y su código. Vacío = el que dice `emptyLabel`.
function ColorField({
  label,
  value,
  fallback,
  emptyLabel,
  onChange,
}: {
  label: string;
  value: string;
  // Lo que muestra el selector cuando no se ha elegido color.
  fallback: string;
  emptyLabel: string;
  onChange: (value: string) => void;
}) {
  const shown = (isHexColor(value) ? value : isHexColor(fallback) ? fallback : DEFAULT_BANNER_COLOR).toLowerCase();
  return (
    <div className="flex flex-col gap-1">
      <span className="text-sm font-semibold text-marca-noche">{label}</span>
      <div className="flex flex-wrap items-center gap-2">
        <input type="color" value={shown} onChange={(e) => onChange(e.target.value.toUpperCase())} aria-label={label} className="h-11 w-14 cursor-pointer" />
        <span className="flex w-32">
          <input
            type="text"
            value={value}
            onChange={(e) => onChange(e.target.value)}
            aria-label={`${label}, código`}
            placeholder="#RRGGBB"
            maxLength={7}
            className={`${fieldInputClass} min-w-0 font-mono`}
          />
        </span>
        {value !== "" && (
          <button type="button" onClick={() => onChange("")} className="min-h-11 text-sm font-semibold text-marca-violeta underline underline-offset-4">
            {emptyLabel}
          </button>
        )}
      </div>
    </div>
  );
}

type Action = () => Promise<{ ok: true; url?: string | null } | { error: string }>;

function ImageSlot({ slot, label, hint, initial }: { slot: BrandImageSlot; label: string; hint: string; initial: HomeBrand }) {
  const initialUrl = initial[slot];
  const flag = PAINT_FLAG_OF[slot];
  const [url, setUrl] = useState(initialUrl);
  const [pending, start] = useTransition();
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  // Cambia al subir o quitar, para vaciar el campo del archivo.
  const [fileKey, setFileKey] = useState(0);
  const file = useRef<File | null>(null);

  const run = (action: Action, done: string) => {
    setError(null);
    setNotice(null);
    start(async () => {
      try {
        const result = await action();
        if ("error" in result) setError(result.error);
        else {
          setUrl(result.url ?? null);
          setNotice(done);
          file.current = null;
          setFileKey((k) => k + 1);
        }
      } catch {
        setError("No se pudo guardar. Intenta de nuevo.");
      }
    });
  };

  const save = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    const chosen = file.current;
    if (!chosen) return setError("Elige una imagen.");
    // Se revisa aquí también: un envío de más de 4,5 MB lo corta el servidor sin explicar nada.
    if (chosen.size > BRAND_MAX_BYTES) return setError("La imagen supera los 4 MB.");
    const formData = new FormData();
    formData.set("slot", slot);
    formData.set("image", chosen);
    run(() => uploadBrandImage(formData), "Imagen guardada.");
  };

  return (
    <form onSubmit={save} className="flex flex-col gap-2 rounded border border-marca-noche/10 p-3">
      <ImageUploadField
        key={`${fileKey}-${url ?? ""}`}
        label={label}
        name="image"
        accept="image/webp,image/png,image/jpeg"
        initialPreviewUrl={url}
        onFileChange={(chosen) => {
          file.current = chosen;
          setError(null);
        }}
        hint={hint}
      />
      <ErrorMessage message={error} />
      {notice && (
        <p role="status" className="text-sm font-semibold text-marca-violeta">
          {notice}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <SubmitButton pending={pending}>Guardar</SubmitButton>
        {url && (
          <SecondaryButton disabled={pending} onClick={() => run(() => removeBrandImage(slot), "Imagen quitada.")}>
            Quitar
          </SecondaryButton>
        )}
      </div>
      {/* Solo con imagen: el interruptor nace encendido. */}
      {url && flag && <PaintToggle flag={flag} initial={initial[flag]} help={PAINT_HELP[slot as keyof typeof PAINT_HELP]} />}
    </form>
  );
}

// Lo que se ve en el Home del jugador y en el ícono de la barra.
export function HomeBrandForm({ initial }: { initial: HomeBrand }) {
  const [text, setText] = useState(initial.home_banner_text ?? "");
  const [color, setColor] = useState(initial.home_banner_color ?? "");
  const [darkDistinct, setDarkDistinct] = useState(initial.home_banner_dark_distinct);
  const [darkColor, setDarkColor] = useState(initial.home_banner_color_dark ?? "");
  const [pending, start] = useTransition();
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const saveText = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setError(null);
    setNotice(null);
    start(async () => {
      try {
        const result = await updateBanner({ text, color, darkDistinct, darkColor });
        if ("error" in result) setError(result.error);
        else setNotice("Banner guardado.");
      } catch {
        setError("No se pudo guardar. Intenta de nuevo.");
      }
    });
  };

  const slot = (image: (typeof IMAGES)[number]) => <ImageSlot key={image.slot} {...image} initial={initial} />;

  return (
    <>
      <CollapsibleSection
        id="home-banner"
        title="Texto del banner"
        note="El fondo del Home es la portada activa (más abajo, en Portadas), la misma del login."
        defaultOpen
      >
        <form onSubmit={saveText} className="flex max-w-lg flex-col gap-3">
          <FormField label="Texto del banner" hint={`Se ve cuando no hay logo. Vacío: «${DEFAULT_BANNER_TEXT}».`}>
            <input
              type="text"
              value={text}
              onChange={(e) => setText(e.target.value)}
              maxLength={BANNER_TEXT_MAX}
              placeholder={DEFAULT_BANNER_TEXT}
              className={fieldInputClass}
            />
          </FormField>
          <ColorField label="Color del texto" value={color} fallback={DEFAULT_BANNER_COLOR} emptyLabel="Usar el rojo de la marca" onChange={setColor} />
          <label className="flex min-h-11 items-center gap-2 text-sm font-semibold text-marca-noche">
            <input type="checkbox" checked={darkDistinct} onChange={(e) => setDarkDistinct(e.target.checked)} className="h-5 w-5 accent-marca-violeta" />
            Color distinto en oscuro
          </label>
          {darkDistinct && (
            <ColorField label="Color en oscuro" value={darkColor} fallback={color} emptyLabel="Usar el mismo de claro" onChange={setDarkColor} />
          )}
          <ErrorMessage message={error} />
          {notice && (
            <p role="status" className="text-sm font-semibold text-marca-violeta">
              {notice}
            </p>
          )}
          <div>
            <SubmitButton pending={pending}>Guardar</SubmitButton>
          </div>
        </form>
      </CollapsibleSection>

      <CollapsibleSection id="home-logos" title="Logos e ícono" note="Las imágenes se muestran en WebP (máximo 4 MB al subir).">
        <FieldGroups>
          <FieldGroup title="Logos">{IMAGES.filter((i) => i.slot.startsWith("brand_logo")).map((i) => <div key={i.slot} className="min-w-0 sm:col-span-2">{slot(i)}</div>)}</FieldGroup>
          <FieldGroup title="Ícono de Home">{IMAGES.filter((i) => i.slot === "home_icon_url").map((i) => <div key={i.slot} className="min-w-0 sm:col-span-2">{slot(i)}</div>)}</FieldGroup>
        </FieldGroups>
      </CollapsibleSection>

      <CollapsibleSection id="home-tarjetas" title="Tarjetas" note="1200 × 1600, con lo importante al centro.">
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">{IMAGES.filter((i) => i.slot.startsWith("home_card")).map(slot)}</div>
      </CollapsibleSection>
    </>
  );
}
