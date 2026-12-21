import type { PublicProfile } from "@/lib/supabase/types";
import { MedalIcon } from "./medal-icon";

// El ícono de la medalla destacada de otro jugador, al lado de su nombre (Amigos e Intercambios). Si no eligió ninguna (o
// la medalla no tiene ícono) no dibuja nada: ni un hueco. Se muestra tal cual es, sin recorte circular ni bordes.
export function FeaturedMedalMark({ medal }: { medal: PublicProfile["featured_medal"] }) {
  if (!medal?.icon_url) return null;
  return (
    <span className="inline-flex shrink-0 items-center" title={`Medalla destacada: ${medal.name}`}>
      <MedalIcon src={medal.icon_url} className="h-5 w-5" />
      <span className="sr-only">Medalla destacada: {medal.name}</span>
    </span>
  );
}
