import { createClient } from "@/lib/supabase/server";
import { hasAnythingToPersonalize } from "@/lib/cosmetics/equipped";
import { getMyCosmetics } from "@/lib/cosmetics/get-my-cosmetics";
import { loadPlayerPreviewCard } from "@/lib/cosmetics/preview-card";
import { PersonalizeSection } from "./personalize-section";

export const metadata = { title: "Estilos" };

export default async function EstilosPage() {
  // Si la consulta falla (una migración que aún no está en ese proyecto) o los cosméticos están apagados, el taller
  // sale vacío.
  const cosmetics = await getMyCosmetics();

  if (!hasAnythingToPersonalize(cosmetics)) {
    return (
      <main className="flex min-h-[60svh] flex-col items-center justify-center px-6 py-12 text-center">
        <p className="mat-header w-full max-w-md text-lg font-bold text-fg">Tu taller de estilos está vacío ✏️</p>
      </main>
    );
  }

  // La vista previa usa una carta REAL (la primera de su colección).
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const previewCard = await loadPlayerPreviewCard(supabase, user!.id);

  return (
    <main className="mx-auto flex min-h-svh max-w-2xl flex-col gap-6 px-4 py-8 sm:px-6">
      <PersonalizeSection initial={cosmetics!} previewCard={previewCard} />
    </main>
  );
}
