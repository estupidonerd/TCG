"use client";

import { useEffect, useState, useTransition, type FormEvent } from "react";
import { CheckboxField, FormField, fieldInputClass } from "@/components/admin/form-field";
import { ErrorMessage, SubmitButton } from "@/components/admin/submit-button";
import { TitleLook } from "@/components/admin/medal-preview";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { MARK_MAX_BYTES, MARK_MAX_HEIGHT, MARK_MAX_WIDTH } from "@/lib/medals/mark-rules";
import type { AdminTitle } from "@/lib/medals/types";
import { deleteTitle, saveTitle } from "./actions";

const COLORS = [
  { value: "auto", label: "Automático (solo la marca)" },
  { value: "noche", label: "Noche" },
  { value: "violeta", label: "Violeta" },
  { value: "rojo", label: "Rojo" },
  { value: "amarillo", label: "Amarillo" },
  { value: "acierto", label: "Verde de acierto" },
  { value: "custom", label: "Personalizado" },
];

export function TitlesAdmin({ titles, icons }: { titles: AdminTitle[]; icons: { name: string; icon_url: string }[] }) {
  const [icon, setIcon] = useState(icons[0]?.icon_url ?? "");
  const [adding, setAdding] = useState(false);
  const nextOrder = titles.reduce((max, t) => Math.max(max, t.sort_order), 0) + 10;

  return (
    <div className="flex max-w-3xl flex-col gap-4">
      {icons.length > 0 ? (
        <FormField label="Probar con el ícono de">
          <select value={icon} onChange={(e) => setIcon(e.target.value)} className={fieldInputClass}>
            {icons.map((i) => (
              <option key={`${i.name}-${i.icon_url}`} value={i.icon_url}>
                {i.name}
              </option>
            ))}
          </select>
        </FormField>
      ) : (
        <p className="text-sm text-marca-noche/60">Ninguna familia tiene ícono todavía: la vista previa usa el genérico.</p>
      )}

      {titles.map((title) => (
        <TitleForm key={title.id} title={title} icon={icon || null} />
      ))}

      {adding ? (
        <TitleForm title={null} icon={icon || null} nextOrder={nextOrder} onClose={() => setAdding(false)} />
      ) : (
        <button type="button" onClick={() => setAdding(true)} className="self-start rounded bg-marca-rojo px-4 py-2 text-sm font-semibold text-marca-claro hover:opacity-90">
          Nuevo título
        </button>
      )}
    </div>
  );
}

function TitleForm({ title, icon, nextOrder = 0, onClose }: { title: AdminTitle | null; icon: string | null; nextOrder?: number; onClose?: () => void }) {
  const [pending, startTransition] = useTransition();
  const [error, setError] = useState<string | null>(null);
  const [saved, setSaved] = useState(false);
  const [confirming, setConfirming] = useState(false);
  const [color, setColor] = useState(title?.color_token ?? "rojo");
  const [hex, setHex] = useState(title?.color_hex ?? "#8100cc");
  const [intensity, setIntensity] = useState(String(title?.intensity ?? 100));
  const [markPreview, setMarkPreview] = useState<string | null>(title?.mark_url ?? null);
  const [removeMark, setRemoveMark] = useState(false);
  const base = title?.is_base ?? false;
  const colors = base ? [{ value: "sin_tinte", label: "Sin tinte" }, ...COLORS] : COLORS;

  // Después de guardar, la marca mostrada es la que quedó en la base.
  useEffect(() => {
    setMarkPreview(title?.mark_url ?? null);
    setRemoveMark(false);
  }, [title?.mark_url]);

  const submit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setError(null);
    setSaved(false);
    const formData = new FormData(event.currentTarget);
    const file = event.currentTarget.elements.namedItem("mark") as HTMLInputElement | null;
    if (title) formData.set("id", title.id);
    startTransition(async () => {
      const result = await saveTitle(formData);
      if (result.ok) {
        setSaved(true);
        // Ya se subió: guardar otra vez no vuelve a subirla.
        if (file) file.value = "";
        onClose?.();
      } else {
        setError(result.error);
      }
    });
  };

  const remove = () => {
    setConfirming(false);
    setError(null);
    if (!title) return;
    startTransition(async () => {
      const result = await deleteTitle(title.id);
      if (!result.ok) setError(result.error);
    });
  };

  return (
    <form onSubmit={submit} className="flex flex-col gap-3 rounded border border-marca-noche/20 bg-white p-4">
      <h2 className="text-lg">{title ? title.name : "Nuevo título"}</h2>
      <TitleLook
        icon={icon}
        title={{
          color_token: color,
          color_hex: color === "custom" ? hex : null,
          intensity: Number(intensity),
          mark_url: removeMark ? null : markPreview,
        }}
      />

      <div className="grid gap-3 sm:grid-cols-2">
        {base ? (
          <p className="text-sm text-marca-noche/70">Es el de los primeros niveles: no suma nombre ni marca.</p>
        ) : (
          <FormField label="Nombre">
            <input name="name" type="text" required maxLength={30} defaultValue={title?.name ?? ""} className={fieldInputClass} />
          </FormField>
        )}
        <FormField label="Color">
          <select name="color_token" value={color} onChange={(e) => setColor(e.target.value)} className={fieldInputClass}>
            {colors.map((c) => (
              <option key={c.value} value={c.value}>
                {c.label}
              </option>
            ))}
          </select>
        </FormField>
        {color === "custom" && (
          <FormField label="Color personalizado">
            <span className="flex items-center gap-2">
              <input type="color" value={/^#[0-9a-f]{6}$/i.test(hex) ? hex : "#8100cc"} onChange={(e) => setHex(e.target.value)} aria-label="Elegir color" className="h-9 w-12" />
              <input name="color_hex" type="text" maxLength={7} value={hex} onChange={(e) => setHex(e.target.value)} className={fieldInputClass} />
            </span>
          </FormField>
        )}
        <FormField label="Intensidad (0 a 100)" hint="100 es un fondo con 30 % del color.">
          <input name="intensity" type="number" min={0} max={100} step={1} required value={intensity} onChange={(e) => setIntensity(e.target.value)} className={`${fieldInputClass} max-w-32`} />
        </FormField>
        <FormField label="Orden" hint="Solo ordena esta lista y el selector.">
          <input name="sort_order" type="number" min={0} max={10000} step={1} defaultValue={title?.sort_order ?? nextOrder} className={`${fieldInputClass} max-w-32`} />
        </FormField>
      </div>

      {!base && (
        <div className="flex flex-col gap-1">
          <span className="text-sm font-semibold text-marca-noche">Marca</span>
          <input
            type="file"
            name="mark"
            aria-label="Archivo de la marca"
            accept="image/png,image/webp"
            onChange={(e) => {
              const file = e.target.files?.[0];
              if (file) {
                setMarkPreview(URL.createObjectURL(file));
                setRemoveMark(false);
              }
            }}
            className="text-sm text-marca-noche file:mr-2 file:rounded file:border-0 file:bg-marca-violeta file:px-3 file:py-1.5 file:text-sm file:font-semibold file:text-white"
          />
          <span className="text-xs text-marca-noche/60">
            PNG o WebP con fondo transparente y una sola tinta, hasta {MARK_MAX_BYTES / 1024} KB y {MARK_MAX_WIDTH} x {MARK_MAX_HEIGHT} px.
          </span>
          {title?.mark_url && <CheckboxField label="Quitar la marca" name="remove_mark" checked={removeMark} onChange={setRemoveMark} />}
        </div>
      )}

      <ErrorMessage message={error} />
      {saved && <p className="rounded border border-marca-violeta/40 bg-marca-violeta/10 px-3 py-2 text-sm text-marca-violeta">Título guardado.</p>}
      <div className="flex flex-wrap items-center gap-2">
        <SubmitButton pending={pending}>{title ? "Guardar título" : "Crear título"}</SubmitButton>
        {!title && (
          <button type="button" onClick={onClose} className="rounded border border-marca-noche/30 px-4 py-2 text-sm font-semibold text-marca-noche hover:bg-marca-noche/5">
            Cancelar
          </button>
        )}
        {title && !base && (
          <button type="button" onClick={() => setConfirming(true)} disabled={pending} className="ml-auto text-sm font-semibold text-marca-rojo underline underline-offset-4">
            Borrar título
          </button>
        )}
      </div>
      {confirming && title && (
        <ConfirmDialog
          message={`¿Borrar el título «${title.name}»? Solo se puede si ningún nivel lo usa.`}
          confirmLabel="Borrar título"
          destructive
          onConfirm={remove}
          onCancel={() => setConfirming(false)}
        />
      )}
    </form>
  );
}
