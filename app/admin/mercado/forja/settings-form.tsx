"use client";

import { useState, useTransition, type FormEvent } from "react";
import { FORGE_LIMITS } from "@/lib/forge/admin";
import type { ForgeSettings } from "@/lib/forge/types";
import { saveForgeSettings } from "./actions";

const inputClass =
  "w-full max-w-32 rounded border border-line-strong bg-surface px-3 py-2 text-sm text-fg focus:border-accent focus:outline-none";
const primaryButton =
  "min-h-11 rounded bg-primary px-4 py-2 text-sm font-semibold text-on-primary-soft transition-opacity hover:opacity-90 disabled:cursor-not-allowed disabled:opacity-50";

// Todo el formulario como texto (un campo vacío o con letras no es válido: la acción del servidor
// lo vuelve a revisar, y la base también).
type Draft = Record<string, string>;

function toDraft(s: ForgeSettings): Draft {
  const o = s.odds;
  return {
    minCards: String(s.minCards),
    maxCards: String(s.maxCards),
    keepCopies: String(s.keepCopies),
    failFloor: String(s.failFloor),
    wFail: String(o.weights.fail),
    wVariant: String(o.weights.variant),
    wRare: String(o.weights.rare),
    wEpic: String(o.weights.epic),
    rareCardRare: String(o.per_copy.rare_card.rare),
    rareCardEpic: String(o.per_copy.rare_card.epic),
    epicCardRare: String(o.per_copy.epic_card.rare),
    epicCardEpic: String(o.per_copy.epic_card.epic),
    variantRare: String(o.per_copy.variant_no_other.rare),
    variantEpic: String(o.per_copy.variant_no_other.epic),
    extraRare: String(o.per_extra_card.rare),
    extraEpic: String(o.per_extra_card.epic),
    capRare: String(o.caps.rare),
    capEpic: String(o.caps.epic),
    lvRareMedias: String(o.levels.rare.medias),
    lvRareAltas: String(o.levels.rare.altas),
    lvEpicMedias: String(o.levels.epic.medias),
    lvEpicAltas: String(o.levels.epic.altas),
    cComun: String(s.consolation.comun),
    cRara: String(s.consolation.rara),
    cEpica: String(s.consolation.epica),
    cLegendaria: String(s.consolation.legendaria),
  };
}

const num = (text: string | undefined) => (text === undefined || text.trim() === "" ? Number.NaN : Number(text.replace(",", ".")));

function fromDraft(d: Draft) {
  return {
    minCards: num(d.minCards),
    maxCards: num(d.maxCards),
    keepCopies: num(d.keepCopies),
    failFloor: num(d.failFloor),
    odds: {
      weights: { fail: num(d.wFail), variant: num(d.wVariant), rare: num(d.wRare), epic: num(d.wEpic) },
      per_copy: {
        rare_card: { rare: num(d.rareCardRare), epic: num(d.rareCardEpic) },
        epic_card: { rare: num(d.epicCardRare), epic: num(d.epicCardEpic) },
        variant_no_other: { rare: num(d.variantRare), epic: num(d.variantEpic) },
      },
      per_extra_card: { rare: num(d.extraRare), epic: num(d.extraEpic) },
      caps: { rare: num(d.capRare), epic: num(d.capEpic) },
      levels: {
        rare: { medias: num(d.lvRareMedias), altas: num(d.lvRareAltas) },
        epic: { medias: num(d.lvEpicMedias), altas: num(d.lvEpicAltas) },
      },
    },
    consolation: { comun: num(d.cComun), rara: num(d.cRara), epica: num(d.cEpica), legendaria: num(d.cLegendaria) },
  };
}

export function SettingsForm({ initial }: { initial: ForgeSettings }) {
  const [draft, setDraft] = useState<Draft>(() => toDraft(initial));
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();

  const field = (id: string, label: string, hint?: string) => (
    <label key={id} className="flex flex-col gap-1">
      <span className="text-sm font-semibold text-fg">{label}</span>
      <input
        type="text"
        inputMode="decimal"
        value={draft[id]}
        onChange={(e) => setDraft((d) => ({ ...d, [id]: e.target.value }))}
        disabled={pending}
        className={inputClass}
      />
      {hint && <span className="text-xs text-muted">{hint}</span>}
    </label>
  );

  const handleSubmit = (event: FormEvent) => {
    event.preventDefault();
    if (pending) return;
    setError(null);
    setNotice(null);
    startTransition(async () => {
      try {
        const result = await saveForgeSettings(fromDraft(draft));
        if (!result.ok) {
          setError(result.error);
          return;
        }
        setNotice("Guardado. Vale desde la próxima forja.");
      } catch {
        setError("No se pudo guardar. Intenta de nuevo.");
      }
    });
  };

  const group = (title: string, hint: string, children: React.ReactNode) => (
    <fieldset className="flex flex-col gap-3 rounded-lg border border-line p-4">
      <legend className="px-1 text-sm font-bold text-fg">{title}</legend>
      <p className="text-xs text-muted">{hint}</p>
      <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">{children}</div>
    </fieldset>
  );

  return (
    <form onSubmit={handleSubmit} className="flex flex-col gap-5 rounded-lg border border-line bg-surface p-4">
      {group(
        "Cartas",
        `Cuántas cartas se ponen en una forja y cuántas copias se conservan siempre (los mazos pueden reservar más).`,
        <>
          {field("minCards", "Mínimo de cartas", `De ${FORGE_LIMITS.cards.min} a ${FORGE_LIMITS.cards.max}.`)}
          {field("maxCards", "Máximo de cartas", `De ${FORGE_LIMITS.cards.min} a ${FORGE_LIMITS.cards.max}.`)}
          {field("keepCopies", "Copias que se conservan", `De ${FORGE_LIMITS.keepCopies.min} a ${FORGE_LIMITS.keepCopies.max}.`)}
        </>,
      )}
      {group(
        "Pesos base",
        "Cuánto pesa cada resultado antes de los bonos. La probabilidad es el peso entre la suma de todos.",
        <>
          {field("wFail", "Falla")}
          {field("wVariant", "Variante", "Solo cuenta si hay una variante posible.")}
          {field("wRare", "Rara")}
          {field("wEpic", "Épica")}
          {field("failFloor", "Piso del fallo (puntos)", "Un boost nunca baja la posibilidad de fallar de este número (de 0 a 100).")}
        </>,
      )}
      {group(
        "Bono por cada copia puesta",
        "Lo que suma cada copia de esa clase de carta al peso de rara y al de épica.",
        <>
          {field("rareCardRare", "Carta rara: suma a rara")}
          {field("rareCardEpic", "Carta rara: suma a épica")}
          {field("epicCardRare", "Carta épica: suma a rara")}
          {field("epicCardEpic", "Carta épica: suma a épica")}
          {field("variantRare", "Variante: suma a rara", "Solo si no hay otra variante posible en la mezcla.")}
          {field("variantEpic", "Variante: suma a épica", "Solo si no hay otra variante posible en la mezcla.")}
        </>,
      )}
      {group(
        "Bono por carta extra y topes",
        "Por cada carta puesta por encima del mínimo, y el máximo que pueden llegar a pesar rara y épica.",
        <>
          {field("extraRare", "Por carta extra: a rara")}
          {field("extraEpic", "Por carta extra: a épica")}
          {field("capRare", "Tope del peso de rara")}
          {field("capEpic", "Tope del peso de épica")}
        </>,
      )}
      {group(
        "Medidores del jugador",
        "Desde qué peso el medidor dice «medias» y «altas». El jugador nunca ve porcentajes, solo estos niveles.",
        <>
          {field("lvRareMedias", "Rara: «medias» desde")}
          {field("lvRareAltas", "Rara: «altas» desde")}
          {field("lvEpicMedias", "Épica: «medias» desde")}
          {field("lvEpicAltas", "Épica: «altas» desde")}
        </>,
      )}
      {group(
        "Consuelo si la forja falla",
        "Monedas por cada carta perdida, según su rareza. No cuentan para la temporada.",
        <>
          {field("cComun", "Común")}
          {field("cRara", "Rara")}
          {field("cEpica", "Épica")}
          {field("cLegendaria", "Legendaria", "Las legendarias no se pueden forjar.")}
        </>,
      )}
      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" disabled={pending} className={primaryButton}>
          {pending ? "Guardando…" : "Guardar ajustes"}
        </button>
        {notice && (
          <p role="status" className="text-sm text-fg">
            {notice}
          </p>
        )}
        {error && (
          <p role="alert" className="text-sm text-danger">
            {error}
          </p>
        )}
      </div>
    </form>
  );
}
