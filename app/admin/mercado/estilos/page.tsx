import { requireAdminOrRedirect } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { loadAdminPreviewCard } from "@/lib/cosmetics/preview-card";
import type { AdminCosmetics } from "@/lib/cosmetics/types";
import { CosmeticsSection } from "./cosmetics-section";

export const metadata = { title: "Estilos" };

export default async function EstilosPage() {
  // Lee con el cliente service_role: comprueba el rol ella misma.
  await requireAdminOrRedirect();

  const admin = createAdminClient();
  const { data, error } = await admin.rpc("admin_list_cosmetics");
  // La carta real de las vistas previas (la misma carta de ejemplo del juego).
  const previewCard = await loadAdminPreviewCard(admin);

  return (
    <div className="flex flex-col gap-4">
      <h1 className="text-2xl">Estilos</h1>
      <p className="text-sm text-muted">
        Skins (cover y mat) y dorsos de carta. Con precio se venden en la tienda; sin precio son solo premio.
      </p>
      {error || !data ? (
        <p className="rounded border border-danger/40 bg-danger/10 px-3 py-2 text-sm text-danger">
          No se pudieron leer los estilos. ¿Ya corriste la migración 20261104000000 en este proyecto?
        </p>
      ) : (
        <CosmeticsSection data={data as AdminCosmetics} previewCard={previewCard} />
      )}
    </div>
  );
}
