import { ADMIN } from "@/lib/admin/routes";
import Link from "next/link";
import Image from "next/image";
import { createClient } from "@/lib/supabase/server";
import { RARITY_LABELS } from "@/lib/supabase/types";
import type { PackType } from "@/lib/supabase/types";
import { EmptyState } from "@/components/ui/empty-state";
import { PackRowActions } from "./pack-row-actions";

export default async function AdminPacksPage({
  searchParams,
}: {
  searchParams: Promise<{ archivados?: string }>;
}) {
  // ?archivados=1: muestra solo los archivados (para recuperarlos).
  const showArchived = (await searchParams).archivados === "1";
  const supabase = await createClient();
  const { data: packs } = await supabase
    .from("pack_types")
    .select("id, name, cards_count, rarity_weights, allowed_set_ids, guaranteed_rarity, image_url, archived_at")
    .order("name");

  const all = (packs as PackType[] | null) ?? [];
  const archivedCount = all.filter((p) => p.archived_at).length;
  const rows = all.filter((p) => Boolean(p.archived_at) === showArchived);

  return (
    <div className="flex flex-col gap-4">
      <div className="flex items-center justify-between gap-4">
        <h1 className="text-2xl">{showArchived ? "Sobres archivados" : "Sobres"}</h1>
        <Link
          href={ADMIN.sobreNuevo}
          className="rounded bg-marca-rojo px-4 py-2 text-sm font-semibold text-marca-claro"
        >
          Nuevo tipo de sobre
        </Link>
      </div>

      <div>
        <Link
          href={showArchived ? ADMIN.sobres : `${ADMIN.sobres}?archivados=1`}
          className="text-sm font-semibold text-marca-violeta hover:underline"
        >
          {showArchived ? "← Ver los sobres activos" : `Ver archivados (${archivedCount})`}
        </Link>
      </div>

      <div className="flex flex-col gap-3">
        {rows.map((pack) => (
          <div
            key={pack.id}
            className="flex flex-col gap-3 rounded-lg border border-marca-noche/10 bg-white p-4 sm:flex-row sm:items-start sm:justify-between"
          >
          <Link
            href={`${ADMIN.sobres}/${pack.id}`}
            className="flex min-w-0 items-center gap-3 hover:text-marca-violeta"
          >
            <div className="relative h-12 w-12 shrink-0 overflow-hidden rounded bg-marca-noche/10">
              {pack.image_url && (
                <Image
                  src={pack.image_url}
                  alt=""
                  fill
                  sizes="48px"
                  className="object-cover"
                />
              )}
            </div>
            <div className="flex flex-wrap items-center justify-between gap-2">
              <span className="font-semibold text-marca-noche">{pack.name}</span>
              <span className="text-xs text-marca-noche/60">
                {pack.cards_count} {pack.cards_count === 1 ? "carta" : "cartas"} ·{" "}
                {pack.allowed_set_ids?.length ?? 0}{" "}
                {(pack.allowed_set_ids?.length ?? 0) === 1 ? "expansión" : "expansiones"}
                {pack.guaranteed_rarity &&
                  ` · garantiza ${RARITY_LABELS[pack.guaranteed_rarity]}`}
              </span>
            </div>
          </Link>
          <PackRowActions id={pack.id} name={pack.name} archived={Boolean(pack.archived_at)} />
          </div>
        ))}
        {rows.length === 0 && (
          <EmptyState
            icon="📦"
            message={showArchived ? "No hay sobres archivados." : "Todavía no hay tipos de sobre."}
            compact
          />
        )}
      </div>
    </div>
  );
}
