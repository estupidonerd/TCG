import type { PublicProfile } from "@/lib/supabase/types";
import { MedalIcon } from "./medal-icon";
import { isSilhouette, titleFrame } from "@/lib/medals/tint";

// El ícono de la medalla destacada de otro jugador, al lado de su nombre (Amigos e Intercambios). Si no eligió ninguna (o
// la medalla no tiene ícono) no dibuja nada: ni un hueco. Se muestra tal cual es, sin recorte circular ni bordes.
export function FeaturedMedalMark({ medal }: { medal: PublicProfile["featured_medal"] }) {
  if (!medal?.icon_url) return null;
  // Siempre un círculo del mismo tamaño: con el fondo y el borde del título, o del tema sin título. En pequeño el ícono
  // va sin tinte: el nivel se ve por el color del círculo y el nombre completo va como nombre accesible. Sin título va
  // como silueta.
  const frame = titleFrame(medal);
  const silhouette = isSilhouette(medal);
  return (
    <span
      className={`inline-flex h-7 w-7 shrink-0 items-center justify-center rounded-full border-2 ${frame ? "" : `border-line-strong ${silhouette ? "bg-surface" : "bg-medal-tile"}`}`}
      style={frame ?? undefined}
      title={`Medalla destacada: ${medal.name}`}
    >
      <MedalIcon src={medal.icon_url} silhouette={silhouette} className="h-4 w-4" label={`Medalla destacada: ${medal.name}`} />
    </span>
  );
}
