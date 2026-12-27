"use client";

import { useTheme } from "@/components/providers/theme-provider";
import { THEME_CHOICES, THEME_LABELS } from "@/lib/theme/theme";

// Las tres opciones del tema, en una fila. Es un grupo de opciones (radio): una sola elegida.
export function ThemeSwitch({ label = "Tema", compact = false }: { label?: string; compact?: boolean }) {
  const { choice, setChoice } = useTheme();

  return (
    <div role="radiogroup" aria-label={label} className="grid w-full grid-cols-3 gap-1 rounded-lg border border-line bg-surface p-1">
      {THEME_CHOICES.map((value) => {
        const selected = choice === value;
        return (
          <button
            key={value}
            type="button"
            role="radio"
            aria-checked={selected}
            onClick={() => setChoice(value)}
            className={`touch-manipulation rounded-md px-1 font-semibold transition-colors ${compact ? "min-h-11 text-xs" : "min-h-11 text-sm"} ${
              selected ? "bg-accent-solid text-on-primary" : "text-fg hover:bg-fg/5"
            }`}
          >
            {THEME_LABELS[value]}
          </button>
        );
      })}
    </div>
  );
}
