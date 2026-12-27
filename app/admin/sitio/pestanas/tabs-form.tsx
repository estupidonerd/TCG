"use client";

import { useState, useTransition, type FormEvent } from "react";
import { CHALLENGES_LABEL_MAX, CHALLENGE_TABS, enabledTabs, type TabsEnabled } from "@/lib/challenges/types";
import { saveTabsConfig } from "../banners/actions";

const inputClass =
  "w-full rounded border border-line-strong bg-surface px-3 py-2 text-sm text-fg focus:border-accent focus:outline-none";
const primaryButton =
  "min-h-11 rounded bg-primary px-4 py-2 text-sm font-semibold text-on-primary-soft transition-opacity hover:opacity-90 disabled:cursor-not-allowed disabled:opacity-50";

// Nombre del elemento del menú principal y qué subpestañas se muestran. Mientras
// no haya ninguna encendida, el elemento no aparece en el menú de los jugadores.
export function TabsForm({ initialLabel, initialEnabled }: { initialLabel: string; initialEnabled: TabsEnabled }) {
  const [label, setLabel] = useState(initialLabel);
  const [enabled, setEnabled] = useState<TabsEnabled>(initialEnabled);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();

  const activeCount = enabledTabs(enabled).length;

  const handleSubmit = (event: FormEvent) => {
    event.preventDefault();
    if (pending) return;
    setError(null);
    setNotice(null);
    startTransition(async () => {
      try {
        const result = await saveTabsConfig(label, enabled);
        if (!result.ok) {
          setError(result.error);
          return;
        }
        setNotice("Guardado. Los jugadores lo ven al abrir o actualizar la página.");
      } catch {
        setError("No se pudo guardar. Intenta de nuevo.");
      }
    });
  };

  return (
    <form onSubmit={handleSubmit} className="flex flex-col gap-6 rounded-lg border border-line bg-surface p-4">
      <label className="flex flex-col gap-1">
        <span className="text-sm font-semibold text-fg">Nombre en el menú</span>
        <input
          type="text"
          value={label}
          onChange={(e) => setLabel(e.target.value)}
          maxLength={CHALLENGES_LABEL_MAX}
          required
          className={`${inputClass} max-w-xs`}
          disabled={pending}
        />
        <span className="text-xs text-muted">
          {label.length}/{CHALLENGES_LABEL_MAX}. Es lo que dice el elemento del menú principal de los jugadores.
        </span>
      </label>

      <fieldset className="flex flex-col gap-1">
        <legend className="text-sm font-semibold text-fg">Subpestañas que se muestran</legend>
        <ul className="flex flex-col divide-y divide-line">
          {CHALLENGE_TABS.map((tab) => (
            <li key={tab.slot}>
              <label className="flex min-h-12 cursor-pointer items-center justify-between gap-3 py-2">
                <span className="text-sm text-fg">{tab.label}</span>
                <input
                  type="checkbox"
                  role="switch"
                  checked={enabled[tab.slot]}
                  onChange={(e) => setEnabled((prev) => ({ ...prev, [tab.slot]: e.target.checked }))}
                  disabled={pending}
                  className="h-5 w-5 accent-accent"
                  aria-label={`Mostrar ${tab.label}`}
                />
              </label>
            </li>
          ))}
        </ul>
        <p className="text-xs text-muted">
          {activeCount === 0
            ? "No hay ninguna encendida: el elemento del menú no aparece para los jugadores."
            : `${activeCount} ${activeCount === 1 ? "encendida" : "encendidas"}. Se muestran siempre en este orden.`}
        </p>
      </fieldset>

      {error && (
        <p role="alert" className="rounded border border-danger/40 bg-danger/10 px-3 py-2 text-sm text-danger">
          {error}
        </p>
      )}
      {notice && (
        <p role="status" className="text-sm font-semibold text-accent">
          {notice}
        </p>
      )}
      <div>
        <button type="submit" disabled={pending} className={primaryButton}>
          {pending ? "Guardando…" : "Guardar"}
        </button>
      </div>
    </form>
  );
}
