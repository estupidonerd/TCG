import { MedalBadge, MedalIconOrGeneric, MedalTile } from "@/components/medals/medal-icon";
import { isSilhouette, titleFrame } from "@/lib/medals/tint";
import type { AdminTitle } from "@/lib/medals/types";

// Cómo se ve un ícono con un título, con los mismos componentes que ve el jugador: en grande (/medallas y la animación,
// con tinte), en pequeño (encabezado y junto a los nombres, sin tinte) y la chapa con la marca.
export function TitleLook({ icon, title }: { icon: string | null; title: Pick<AdminTitle, "color_token" | "color_hex" | "intensity" | "mark_url"> }) {
  const frame = titleFrame(title);
  return (
    <span className="flex items-center gap-3">
      <MedalTile src={icon} tint={title} className="h-16 w-16" />
      <span
        className={`inline-flex h-9 w-9 shrink-0 items-center justify-center rounded-full border-2 ${frame ? "" : "border-line-strong bg-surface"}`}
        style={frame ?? undefined}
      >
        <MedalIconOrGeneric src={icon} silhouette={isSilhouette(title)} className="h-4 w-4" />
      </span>
      <MedalBadge markUrl={title.mark_url} group={2} tint={title} />
    </span>
  );
}

// El ícono con cada uno de los títulos.
export function TitlePreview({ icon, titles }: { icon: string | null; titles: AdminTitle[] }) {
  return (
    <div className="rounded border border-marca-noche/15 p-3">
      <p className="text-sm font-bold text-marca-noche">El ícono con cada título</p>
      <p className="text-xs text-marca-noche/60">En grande, en pequeño y la chapa (con un «II» de ejemplo).</p>
      <ul className="mt-2 grid gap-3 sm:grid-cols-2">
        {titles.map((title) => (
          <li key={title.id} className="flex flex-col gap-1">
            <span className="text-xs font-semibold text-marca-noche">{title.name}</span>
            <TitleLook icon={icon} title={title} />
          </li>
        ))}
      </ul>
    </div>
  );
}
