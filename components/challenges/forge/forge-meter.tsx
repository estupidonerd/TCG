import { VariantMark } from "@/components/cards/variant-mark";
import { levelLabel, levelSteps } from "@/lib/forge/format";
import type { ForgeLevel } from "@/lib/forge/types";

// Un medidor cualitativo de tres tramos («bajas», «medias», «altas»). Nunca muestra porcentajes:
// la base de datos solo entrega el nivel.
export function ForgeMeter({ title, level }: { title: string; level: ForgeLevel }) {
  const steps = levelSteps(level);
  return (
    <div className="flex flex-col gap-1.5">
      <div className="flex items-baseline justify-between gap-2">
        <p className="text-sm font-semibold text-fg">{title}</p>
        <p className="text-sm font-bold text-accent">{levelLabel(level)}</p>
      </div>
      <div className="grid grid-cols-3 gap-1.5" role="img" aria-label={`${title}: ${levelLabel(level).toLowerCase()}`}>
        {[1, 2, 3].map((step) => (
          <span
            key={step}
            className={`h-2.5 rounded-full ${step <= steps ? "bg-accent" : "border border-line-strong bg-page"}`}
          />
        ))}
      </div>
    </div>
  );
}

// «Hay una variante posible», con el ❖ de las variantes.
export function VariantPossible() {
  return (
    <p className="inline-flex items-center gap-1.5 self-start rounded-full border border-accent px-3 py-1 text-sm font-semibold text-accent">
      <VariantMark size="sm" />
      Hay una variante posible
    </p>
  );
}
