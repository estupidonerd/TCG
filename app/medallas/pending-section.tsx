import { GrayMedalBadge, GrayMedalTile } from "@/components/medals/medal-icon";
import { progressOf } from "@/lib/medals/progress";
import { medalNameText } from "@/lib/medals/tint";
import type { MedalCatalog, PendingMedal } from "@/lib/medals/types";

// Lo que falta (1.3.E): las familias en las que todavía no ganó nada y, al final, las secretas (solo el ícono). Todo en
// gris y sin título visible: el color ya las separa de las ganadas. Lo que llega aquí viene filtrado por la base: de una
// secreta sin ganar no hay nombre que mostrar.
export function PendingSection({
  families,
  secrets,
  generic,
}: {
  families: PendingMedal[];
  secrets: MedalCatalog["secrets"];
  generic: string | null;
}) {
  if (families.length === 0 && secrets.length === 0) return null;

  return (
    <section aria-labelledby="medallas-que-faltan">
      <h2 id="medallas-que-faltan" className="sr-only">
        Medallas que te faltan
      </h2>
      <ul className="grid grid-cols-2 gap-3 sm:grid-cols-3">
        {families.map((medal, index) => (
          <li key={`familia-${index}`} className="flex flex-col items-center gap-2 rounded-xl border-2 border-line bg-surface p-3 text-center">
            <GrayMedalTile src={medal.icon_url ?? generic} className="h-28 w-28" />
            <GrayMedalBadge markUrl={medal.mark_url} group={medal.group_number} />
            <p className="text-sm font-black uppercase leading-tight text-fg/70">{medalNameText(medal.name)}</p>
            {medal.description && <p className="text-xs text-fg/60">{medal.description}</p>}
            <div className="mt-auto flex w-full flex-col items-center gap-1 pt-1">
              <Progress medal={medal} />
            </div>
          </li>
        ))}
        {secrets.map((secret) => (
          <li key={`secreta-${secret.order}`} className="flex items-center justify-center rounded-xl border-2 border-line bg-surface p-3">
            <GrayMedalTile src={secret.icon_url ?? generic} label="Medalla secreta" className="h-28 w-28" />
          </li>
        ))}
      </ul>
    </section>
  );
}

// Dentro de la ficha de una familia ya ganada: cuánto le falta para el siguiente nivel.
export function NextLevel({ medal }: { medal: PendingMedal }) {
  return (
    <div className="flex w-full max-w-xs flex-col items-center gap-1 border-t border-line pt-2">
      <p className="text-[11px] text-fg/60">
        Siguiente: <span className="font-bold">{medalNameText(medal.name)}</span>
      </p>
      <Progress medal={medal} />
    </div>
  );
}

// La barra con su texto («37 de 50») o «Pendiente»: el estado nunca va solo en color.
function Progress({ medal }: { medal: PendingMedal }) {
  const progress = progressOf(medal.value, medal.target);
  if (!progress) {
    return <span className="rounded-full border border-line-strong px-3 py-1 text-xs font-bold text-fg/60">Pendiente</span>;
  }
  return (
    <>
      <div
        role="progressbar"
        aria-label={`Progreso de ${medal.name}`}
        aria-valuenow={progress.now}
        aria-valuemin={0}
        aria-valuemax={progress.max}
        aria-valuetext={progress.text}
        className="h-2.5 w-full overflow-hidden rounded-full border border-line-strong bg-page"
      >
        <div className="h-full bg-medalla-barra" style={{ width: `${progress.percent}%` }} />
      </div>
      <p className="text-xs font-bold text-fg/70">{progress.text}</p>
    </>
  );
}
