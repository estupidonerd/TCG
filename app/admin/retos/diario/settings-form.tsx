"use client";

import { useState, useTransition, type FormEvent } from "react";
import { DAILY_KINDS, DAILY_LIMITS, type DailySettings } from "@/lib/challenges/daily/admin";
import { saveDailySettings } from "./actions";

const inputClass =
  "w-full rounded border border-line-strong bg-surface px-3 py-2 text-sm text-fg focus:border-accent focus:outline-none";
const weightClass =
  "w-20 shrink-0 rounded border border-line-strong bg-surface px-3 py-2 text-center text-sm text-fg focus:border-accent focus:outline-none";
const primaryButton =
  "min-h-11 rounded bg-primary px-4 py-2 text-sm font-semibold text-on-primary-soft transition-opacity hover:opacity-90 disabled:cursor-not-allowed disabled:opacity-50";

type Draft = Record<Exclude<keyof DailySettings, "weights">, string> & { weights: Record<string, string> };

function toDraft(settings: DailySettings): Draft {
  return {
    questionCount: String(settings.questionCount),
    coinsPerCorrect: String(settings.coinsPerCorrect),
    perfectBonus: String(settings.perfectBonus),
    secondsPerQuestion: String(settings.secondsPerQuestion),
    secondsExtraLong: String(settings.secondsExtraLong),
    weights: Object.fromEntries(Object.entries(settings.weights).map(([k, v]) => [k, String(v)])),
  };
}

// Un número entero escrito en un campo; vacío o con letras no es válido (la acción
// del servidor lo vuelve a revisar).
const num = (text: string) => (text.trim() === "" ? Number.NaN : Number(text));

export function SettingsForm({ initial }: { initial: DailySettings }) {
  const [draft, setDraft] = useState<Draft>(() => toDraft(initial));
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();
  const L = DAILY_LIMITS;

  const setField = (field: Exclude<keyof Draft, "weights">, value: string) => setDraft((d) => ({ ...d, [field]: value }));

  const handleSubmit = (event: FormEvent) => {
    event.preventDefault();
    if (pending) return;
    setError(null);
    setNotice(null);
    startTransition(async () => {
      try {
        const result = await saveDailySettings({
          questionCount: num(draft.questionCount),
          coinsPerCorrect: num(draft.coinsPerCorrect),
          perfectBonus: num(draft.perfectBonus),
          secondsPerQuestion: num(draft.secondsPerQuestion),
          secondsExtraLong: num(draft.secondsExtraLong),
          weights: Object.fromEntries(Object.entries(draft.weights).map(([k, v]) => [k, num(v)])),
        });
        if (!result.ok) {
          setError(result.error);
          return;
        }
        setNotice("Guardado. Vale para las rondas que todavía no se hayan armado; la de hoy, si ya existe, no cambia.");
      } catch {
        setError("No se pudo guardar. Intenta de nuevo.");
      }
    });
  };

  const field = (
    id: Exclude<keyof Draft, "weights">,
    label: string,
    range: { min: number; max: number },
    hint: string,
  ) => (
    <label className="flex flex-col gap-1">
      <span className="text-sm font-semibold text-fg">{label}</span>
      <input
        type="number"
        inputMode="numeric"
        step={1}
        min={range.min}
        max={range.max}
        value={draft[id]}
        onChange={(e) => setField(id, e.target.value)}
        required
        disabled={pending}
        className={`${inputClass} max-w-40`}
      />
      <span className="text-xs text-muted">{hint}</span>
    </label>
  );

  return (
    <form onSubmit={handleSubmit} className="flex flex-col gap-6 rounded-lg border border-line bg-surface p-4">
      <div className="grid gap-5 sm:grid-cols-2">
        {field("questionCount", "Preguntas por día", L.questionCount, `De ${L.questionCount.min} a ${L.questionCount.max}.`)}
        {field("coinsPerCorrect", "Monedas por acierto", L.coins, "Se suman al acertar, a tiempo.")}
        {field("perfectBonus", "Bono de ronda perfecta", L.coins, "Extra por acertar todas. 0 = sin bono.")}
        {field("secondsPerQuestion", "Segundos por pregunta", L.seconds, "0 = sin límite de tiempo.")}
        {field("secondsExtraLong", "Segundos extra con frase", L.extraSeconds, "Se suman a las preguntas que traen una frase larga.")}
      </div>

      <fieldset className="flex flex-col gap-2">
        <legend className="text-sm font-semibold text-fg">Peso de cada tipo de pregunta</legend>
        <p className="text-xs text-muted">
          De {L.weight.min} a {L.weight.max}. Cuanto más peso, más seguido sale. 0 apaga el tipo. Un tipo sin datos
          suficientes se salta solo.
        </p>
        <ul className="grid gap-x-6 sm:grid-cols-2">
          {DAILY_KINDS.map(({ kind, label, help }) => (
            <li key={kind} className="flex items-center justify-between gap-3 border-b border-line py-2">
              <label htmlFor={`peso-${kind}`} className="flex min-w-0 flex-1 flex-col">
                <span className="text-sm text-fg">{label}</span>
                <span className="text-xs text-muted">{help}</span>
              </label>
              <input
                id={`peso-${kind}`}
                type="number"
                inputMode="numeric"
                step={1}
                min={L.weight.min}
                max={L.weight.max}
                value={draft.weights[kind]}
                onChange={(e) => setDraft((d) => ({ ...d, weights: { ...d.weights, [kind]: e.target.value } }))}
                required
                disabled={pending}
                className={weightClass}
              />
            </li>
          ))}
        </ul>
      </fieldset>

      {error && (
        <p role="alert" className="rounded border border-danger/40 bg-danger/10 px-3 py-2 text-sm text-danger">
          {error}
        </p>
      )}
      {notice && (
        <p role="status" className="rounded border border-accent/40 bg-accent/10 px-3 py-2 text-sm text-fg">
          {notice}
        </p>
      )}
      <div>
        <button type="submit" disabled={pending} className={primaryButton}>
          {pending ? "Guardando…" : "Guardar ajustes"}
        </button>
      </div>
    </form>
  );
}
