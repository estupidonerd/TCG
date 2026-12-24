"use client";

import { useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { FormField, fieldInputClass } from "@/components/admin/form-field";
import { ErrorMessage } from "@/components/admin/submit-button";
import type { PatreonSettingsForm, TierMapRow } from "@/lib/patreon/admin";
import { PATRON_TIERS, TIER_LABELS } from "@/lib/patreon/shared";
import { primaryButton, secondaryButton } from "../sobres-automaticos/fields";
import { saveSettings, saveTierMap, saveTierMedals, type Result } from "./actions";

// Cada bloque se guarda por separado.
function useSave() {
  const router = useRouter();
  const [error, setError] = useState<string | null>(null);
  const [saved, setSaved] = useState(false);
  const [pending, startTransition] = useTransition();
  const save = (action: () => Promise<Result>) => {
    setError(null);
    setSaved(false);
    startTransition(async () => {
      const result = await action();
      if (!result.ok) return setError(result.error);
      setSaved(true);
      router.refresh();
    });
  };
  return { error, saved, pending, save };
}

function SaveRow({ state, label, onSave }: { state: ReturnType<typeof useSave>; label: string; onSave: () => void }) {
  return (
    <>
      <ErrorMessage message={state.error} />
      <div className="flex items-center gap-3">
        <button type="button" onClick={onSave} disabled={state.pending} className={primaryButton}>
          {state.pending ? "Guardando…" : label}
        </button>
        {state.saved && !state.pending && (
          <span role="status" className="text-sm font-semibold text-marca-violeta">
            Guardado
          </span>
        )}
      </div>
    </>
  );
}

export function PatreonSettings({
  settings,
  tierMap,
  tierMedals,
  medals,
}: {
  settings: PatreonSettingsForm;
  tierMap: TierMapRow[];
  tierMedals: Record<string, string>;
  medals: { id: string; name: string }[];
}) {
  const [form, setForm] = useState(settings);
  const [rows, setRows] = useState(tierMap);
  const [chosen, setChosen] = useState(tierMedals);
  const general = useSave();
  const names = useSave();
  const awards = useSave();
  const set = (patch: Partial<PatreonSettingsForm>) => setForm((f) => ({ ...f, ...patch }));
  const setRow = (i: number, patch: Partial<TierMapRow>) => setRows((list) => list.map((r, k) => (k === i ? { ...r, ...patch } : r)));

  return (
    <>
      <section aria-label="Botón y mensaje" className="flex max-w-2xl flex-col gap-3">
        <h2 className="text-lg">Botón y mensaje</h2>
        <FormField label="Enlace de mensajes de Patreon" hint="Con https://. Si lo dejas vacío, el botón «Soy Patreon» no se muestra.">
          <input value={form.url} onChange={(e) => set({ url: e.target.value })} maxLength={500} placeholder="https://" className={fieldInputClass} />
        </FormField>
        <FormField label="Mensaje" hint="{nombre}, {codigo} y {correo} se reemplazan por los datos de cada jugador.">
          <textarea value={form.template} onChange={(e) => set({ template: e.target.value })} maxLength={600} rows={3} className={fieldInputClass} />
        </FormField>
        <div className="grid gap-3 sm:grid-cols-2">
          <FormField label="Desde cuánto es Acólito (USD)" hint="Solo se usa si el nombre del nivel no está en la lista.">
            <input value={form.cutAcolito} onChange={(e) => set({ cutAcolito: e.target.value })} inputMode="decimal" className={fieldInputClass} />
          </FormField>
          <FormField label="Desde cuánto es Heraldo (USD)">
            <input value={form.cutHeraldo} onChange={(e) => set({ cutHeraldo: e.target.value })} inputMode="decimal" className={fieldInputClass} />
          </FormField>
        </div>
        <SaveRow state={general} label="Guardar" onSave={() => general.save(() => saveSettings(form))} />
      </section>

      <section aria-label="Niveles de Patreon" className="flex max-w-2xl flex-col gap-3">
        <h2 className="text-lg">Niveles de Patreon</h2>
        <p className="text-xs text-marca-noche/60">Cómo se llama el nivel en Patreon y a qué nivel del juego equivale.</p>
        {rows.map((row, i) => (
          <div key={i} className="flex gap-2">
            <input value={row.tier_name} onChange={(e) => setRow(i, { tier_name: e.target.value })} aria-label="Nombre en Patreon" className={fieldInputClass} />
            <div className="w-36 shrink-0">
              <select value={row.game_tier} onChange={(e) => setRow(i, { game_tier: e.target.value })} aria-label="Nivel del juego" className={fieldInputClass}>
                <option value="">Elige</option>
                {PATRON_TIERS.map((t) => (
                  <option key={t} value={t}>
                    {TIER_LABELS[t]}
                  </option>
                ))}
              </select>
            </div>
            <button type="button" onClick={() => setRows((list) => list.filter((_, k) => k !== i))} aria-label={`Quitar ${row.tier_name}`} className={secondaryButton}>
              ✕
            </button>
          </div>
        ))}
        <button type="button" onClick={() => setRows((list) => [...list, { tier_name: "", game_tier: "" }])} className={`${secondaryButton} self-start`}>
          Agregar nombre
        </button>
        <SaveRow state={names} label="Guardar niveles" onSave={() => names.save(() => saveTierMap(rows))} />
      </section>

      <section aria-label="Medallas por nivel" className="flex max-w-2xl flex-col gap-3">
        <h2 className="text-lg">Medallas por nivel</h2>
        <p className="text-xs text-marca-noche/60">Cada nivel recibe su medalla y las de los niveles anteriores.</p>
        {PATRON_TIERS.map((t) => (
          <FormField key={t} label={TIER_LABELS[t]}>
            <select value={chosen[t] ?? ""} onChange={(e) => setChosen((c) => ({ ...c, [t]: e.target.value }))} className={fieldInputClass}>
              <option value="">Sin medalla</option>
              {medals.map((m) => (
                <option key={m.id} value={m.id}>
                  {m.name}
                </option>
              ))}
            </select>
          </FormField>
        ))}
        <SaveRow state={awards} label="Guardar medallas" onSave={() => awards.save(() => saveTierMedals(chosen))} />
      </section>
    </>
  );
}
