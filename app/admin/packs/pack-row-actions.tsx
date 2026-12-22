"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { deletePackType, getPackUsage, setPackArchived, type PackUsage } from "./actions";

const plural = (n: number, uno: string, varios: string) => `${n} ${n === 1 ? uno : varios}`;

// Eliminar (solo si no tiene uso), archivar o desarchivar un tipo de sobre.
export function PackRowActions({ id, name, archived }: { id: string; name: string; archived: boolean }) {
  const router = useRouter();
  const [confirmingDelete, setConfirmingDelete] = useState(false);
  const [blocked, setBlocked] = useState<PackUsage | null>(null);
  const [archiveInfo, setArchiveInfo] = useState<PackUsage | null>(null);
  const [pending, setPending] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const run = async (fn: () => Promise<void>) => {
    setPending(true);
    setError(null);
    try {
      await fn();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Error inesperado.");
    } finally {
      setPending(false);
    }
  };

  const handleDelete = () =>
    run(async () => {
      setConfirmingDelete(false);
      const result = await deletePackType(id);
      if ("error" in result) setError(result.error);
      else if (result.deleted) router.refresh();
      else setBlocked(result.usage);
    });

  // Antes de archivar: cuántos códigos activos sin canjear tiene.
  const askArchive = () =>
    run(async () => {
      setArchiveInfo(await getPackUsage(id));
    });

  const archive = (value: boolean) =>
    run(async () => {
      const result = await setPackArchived(id, value);
      if (result.error) setError(result.error);
      else {
        setArchiveInfo(null);
        setBlocked(null);
        router.refresh();
      }
    });

  return (
    <div className="flex flex-col gap-2">
      <div className="flex flex-wrap gap-2">
        {archived && (
          <button
            type="button"
            onClick={() => archive(false)}
            disabled={pending}
            className="rounded border border-marca-violeta px-3 py-1 text-xs font-semibold text-marca-violeta hover:bg-marca-violeta hover:text-white disabled:opacity-60"
          >
            Desarchivar
          </button>
        )}
        <button
          type="button"
          onClick={() => setConfirmingDelete(true)}
          disabled={pending}
          className="rounded border border-marca-rojo/50 px-3 py-1 text-xs font-semibold text-marca-rojo hover:bg-marca-rojo hover:text-white disabled:opacity-60"
        >
          Eliminar
        </button>
      </div>

      {error && <p className="text-xs font-semibold text-marca-rojo">{error}</p>}

      {blocked && !archiveInfo && (
        <div role="status" className="flex flex-col gap-2 rounded border border-marca-amarillo bg-marca-amarillo/20 p-3 text-sm text-marca-noche">
          <p>
            Este sobre tiene {plural(blocked.codes, "código", "códigos")} y{" "}
            {plural(blocked.redemptions, "canje", "canjes")}
            {blocked.giftBatches > 0 && ` (y ${plural(blocked.giftBatches, "regalo", "regalos")})`}.
            {blocked.rules > 0 && ` ${plural(blocked.rules, "regla lo usa", "reglas lo usan")}.`}
            {blocked.schedules > 0 &&
              ` ${plural(blocked.schedules, "programación de jugador lo usa", "programaciones de jugadores lo usan")}.`}{" "}
            No se puede eliminar para no perder el historial.
            {archived ? " Ya está archivado." : " Puedes archivarlo."}
          </p>
          <div className="flex flex-wrap gap-2">
            {!archived && (
              <button
                type="button"
                onClick={askArchive}
                disabled={pending}
                className="rounded bg-marca-violeta px-3 py-1.5 text-xs font-semibold text-white disabled:opacity-60"
              >
                Archivar
              </button>
            )}
            <button
              type="button"
              onClick={() => setBlocked(null)}
              className="rounded border border-marca-noche/20 px-3 py-1.5 text-xs font-semibold"
            >
              Cerrar
            </button>
          </div>
        </div>
      )}

      {archiveInfo && (
        <div className="flex flex-col gap-2 rounded border border-marca-violeta/40 bg-marca-violeta/10 p-3 text-sm text-marca-noche">
          <p>
            Al archivar «{name}» deja de aparecer en la lista y en los selectores (crear códigos,
            regalos), pero se conserva todo.
          </p>
          <p className="font-semibold">
            {archiveInfo.activeUnusedCodes > 0
              ? `Tiene ${plural(archiveInfo.activeUnusedCodes, "código activo sin canjear", "códigos activos sin canjear")}: seguirán funcionando salvo que los desactives en Códigos.`
              : "No tiene códigos activos sin canjear."}
          </p>
          {archiveInfo.rules + archiveInfo.schedules > 0 && (
            <p className="font-semibold">Las reglas y programaciones que lo usan seguirán entregando sobres.</p>
          )}
          <div className="flex flex-wrap gap-2">
            <button
              type="button"
              onClick={() => archive(true)}
              disabled={pending}
              className="rounded bg-marca-violeta px-3 py-1.5 text-xs font-semibold text-white disabled:opacity-60"
            >
              {pending ? "Archivando…" : "Sí, archivar"}
            </button>
            <button
              type="button"
              onClick={() => setArchiveInfo(null)}
              disabled={pending}
              className="rounded border border-marca-noche/20 px-3 py-1.5 text-xs font-semibold"
            >
              Cancelar
            </button>
          </div>
        </div>
      )}

      {confirmingDelete && (
        <ConfirmDialog
          message={`¿Eliminar el tipo de sobre «${name}»? Solo se elimina si no tiene códigos, canjes, regalos ni reglas de sobres automáticos; si los tiene, podrás archivarlo. Eliminar no se puede deshacer.`}
          confirmLabel="Eliminar"
          destructive
          onConfirm={handleDelete}
          onCancel={() => setConfirmingDelete(false)}
        />
      )}
    </div>
  );
}
