import { createClient } from "@/lib/supabase/server";
import { MedalsView } from "./medals-view";
import type { MyMedals } from "@/lib/medals/types";

export const metadata = { title: "Medallas" };

export default async function MedallasPage() {
  const supabase = await createClient();
  // Solo las medallas del propio jugador: la función usa auth.uid() y nunca devuelve reglas ni cartas de las que no tiene.
  const { data, error } = await supabase.rpc("get_my_medals");
  const initial = error ? null : ((data as MyMedals | null) ?? null);

  return (
    <main className="min-h-svh px-4 py-8 sm:px-6">
      <MedalsView initial={initial} />
    </main>
  );
}
