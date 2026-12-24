"use client";

import { useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { ErrorMessage } from "@/components/admin/submit-button";
import type { Overview } from "@/lib/patreon/admin";
import { tierLabel } from "@/lib/patreon/shared";
import { secondaryButton } from "../sobres-automaticos/fields";
import { releasePin } from "./actions";

const dateText = (iso: string) =>
  new Intl.DateTimeFormat("es-CO", { day: "numeric", month: "long", year: "numeric", timeZone: "America/Bogota" }).format(new Date(iso));

// Los niveles fijados a mano, con quién y cuándo. Soltar no cambia nada hoy: manda el siguiente CSV.
export function PinnedList({ pinned }: { pinned: Overview["pinned"] }) {
  const router = useRouter();
  const [error, setError] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();

  const release = (userId: string) => {
    setError(null);
    startTransition(async () => {
      const result = await releasePin(userId);
      if (!result.ok) return setError(result.error);
      router.refresh();
    });
  };

  return (
    <section aria-label="Fijados a mano" className="flex flex-col gap-3">
      <h2 className="text-lg">Fijados a mano ({pinned.length})</h2>
      {pinned.length === 0 ? (
        <p className="text-sm text-marca-noche/70">No hay niveles fijados.</p>
      ) : (
        <p className="max-w-2xl text-xs text-marca-noche/60">
          El CSV no les cambia el nivel. Al soltar uno, no cambia nada hoy: desde la siguiente importación vuelve a mandar la lista.
        </p>
      )}
      <ErrorMessage message={error} />
      {pinned.map((p) => (
        <div key={p.user_id} className="flex flex-wrap items-center gap-3 rounded-lg border border-marca-noche/15 bg-white p-4">
          <div className="min-w-0 flex-1">
            <p className="text-sm font-bold">
              {p.player} <span className="font-normal text-marca-noche/60">({p.code})</span> · {tierLabel(p.tier)}
            </p>
            <p className="break-all text-xs text-marca-noche/60">
              Lo fijó {p.pinned_by ?? "una cuenta eliminada"}
              {p.pinned_at ? ` el ${dateText(p.pinned_at)}` : ""}
              {p.email ? ` · ${p.email}` : " · sin correo de Patreon"}
            </p>
          </div>
          <button type="button" onClick={() => release(p.user_id)} disabled={pending} className={secondaryButton}>
            Soltar
          </button>
        </div>
      ))}
    </section>
  );
}
