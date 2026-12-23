import { createClient } from "@/lib/supabase/server";
import { MedalsView } from "./medals-view";
import type { MedalCatalog, MyMedals } from "@/lib/medals/types";

export const metadata = { title: "Medallas" };

export default async function MedallasPage() {
  const supabase = await createClient();
  // Primero se revisan las de historial (como mucho cada 5 minutos; un error se ignora y se muestra lo que hay).
  const { data: awarded } = await supabase.rpc("evaluate_my_medals");
  // Lo que falta por conseguir. Si ve algo ya cumplido lo entrega, así que va ANTES de leer las ganadas. Con error no sale
  // esa sección y lo demás queda igual.
  const { data: catalogData, error: catalogError } = await supabase.rpc("get_my_medal_catalog");
  const catalog = catalogError ? null : ((catalogData as MedalCatalog | null) ?? null);
  // Solo las medallas del propio jugador: la función usa auth.uid() y nunca devuelve reglas ni cartas de las que no tiene.
  const { data, error } = await supabase.rpc("get_my_medals");
  const initial = error ? null : ((data as MyMedals | null) ?? null);

  return (
    <main className="min-h-svh px-4 py-8 sm:px-6">
      <MedalsView
        initial={initial}
        catalog={catalog}
        awarded={(typeof awarded === "number" ? awarded : 0) + (catalog?.awarded ?? 0)}
      />
    </main>
  );
}
