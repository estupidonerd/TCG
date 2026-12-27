"use client";

import { useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { ErrorMessage } from "@/components/admin/submit-button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { releaseMedalCard } from "../actions";

// La marca «carta de medalla» (is_medal_reward) de la carta que se edita: qué medallas la usan y, si ninguna, el botón
// para quitarla. La marca no la borra el borrado de una medalla, así que esta es la salida.
export function MedalMark({ cardId, medals, isActive }: { cardId: string; medals: string[]; isActive: boolean }) {
  const router = useRouter();
  const [pending, startTransition] = useTransition();
  const [confirming, setConfirming] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const release = () => {
    setConfirming(false);
    setError(null);
    startTransition(async () => {
      const result = await releaseMedalCard(cardId);
      if (!result.ok) setError(result.error);
      router.refresh();
    });
  };

  return (
    <section aria-label="Carta de medalla" className="flex max-w-3xl flex-col items-start gap-2 rounded border border-marca-violeta/40 bg-marca-violeta/10 p-3">
      <span className="rounded bg-marca-violeta px-2 py-0.5 text-xs font-bold uppercase text-white">Carta de medalla</span>
      <p className="text-sm text-marca-noche">No sale en sobres ni de premio por defecto, y está oculta hasta que un jugador la consiga.</p>
      {medals.length > 0 ? (
        <p className="text-sm text-marca-noche">
          La usan: <span className="font-semibold">{medals.join(", ")}</span>. Para quitar la marca, primero quítale la carta de recompensa a esas medallas.
        </p>
      ) : (
        <>
          <p className="text-sm text-marca-noche">Ninguna medalla la usa.</p>
          <button
            type="button"
            onClick={() => setConfirming(true)}
            disabled={pending}
            className="rounded border border-marca-violeta px-3 py-1.5 text-sm font-semibold text-marca-violeta disabled:opacity-60"
          >
            {pending ? "Quitando…" : "Quitar marca"}
          </button>
        </>
      )}
      <ErrorMessage message={error} />
      {confirming && (
        <ConfirmDialog
          message={
            isActive
              ? "La carta deja de ser carta de medalla y podrá salir en sobres, premios de temporada y forja. Los ejemplares que ya salgan no se recogen. ¿Quitamos la marca?"
              : "La carta deja de ser carta de medalla. Ahora está inactiva, así que no sale en sobres, pero al activarla sí podrá salir. ¿Quitamos la marca?"
          }
          confirmLabel="Quitar marca"
          onConfirm={release}
          onCancel={() => setConfirming(false)}
        />
      )}
    </section>
  );
}
