"use client";

import { useCallback, useEffect, useState, type ReactNode } from "react";
import { createClient } from "@/lib/supabase/client";
import { hasReadyPack, nearestNextText, readPackOffer, readyPacksText, type PackOffer, type PackSchedule } from "@/lib/packs/auto";
import type { RedeemResult } from "@/lib/supabase/types";
import { PackPreview } from "./pack-preview";
import { usePackImage } from "./use-pack-image";
import { announcePacksPending } from "./packs-events";

// Lo que devuelven claim_scheduled_pack y choose_pack_offer: lo mismo que un canje, sin redemption_id. won_star solo
// viene de choose_pack_offer.
export type ClaimedPack = Omit<RedeemResult, "redemption_id"> & { claim_id: string; stored_count: number; won_star?: boolean };

function ScheduleCard({
  schedule,
  opening,
  disabled,
  onOpen,
}: {
  schedule: PackSchedule;
  opening: boolean;
  disabled: boolean;
  onOpen: () => void;
}) {
  // La imagen propia del sobre; si no tiene, la genérica.
  const face = usePackImage(schedule.pack_image_url);

  return (
    <li className="flex items-center gap-4 rounded-xl border border-line bg-surface p-4">
      <button type="button" onClick={onOpen} disabled={disabled} tabIndex={-1} aria-hidden="true" className="touch-manipulation">
        <PackPreview imageUrl={face.url} skin={schedule.skin} />
      </button>
      <div className="flex min-w-0 flex-1 flex-col items-start gap-2">
        <p className="text-lg font-bold">{readyPacksText(schedule.stored_count)}</p>
        <button
          type="button"
          onClick={onOpen}
          disabled={disabled}
          className="w-full touch-manipulation rounded-xl bg-primary px-4 py-3 font-bold text-on-primary-soft transition-opacity hover:opacity-90 disabled:cursor-not-allowed disabled:opacity-40"
        >
          {opening ? "Abriendo…" : "Abrir sobre"}
        </button>
      </div>
    </li>
  );
}

// La sección «Tus sobres» de /sobres: una tarjeta por programación con sobres listos y, debajo, UNA sola línea con la
// fecha más cercana entre todas. Sin sobres ni fecha se muestra `empty`. Si el sobre es de «Elegir 1 de 3», avisa con
// onOffer en vez de abrirlo.
export function MyPacks({
  onOpened,
  onOffer,
  notice = null,
  empty = null,
}: {
  onOpened: (pack: ClaimedPack) => void;
  onOffer: (offer: PackOffer) => void;
  // Un aviso con el que arranca (por ejemplo, una elección que se canceló).
  notice?: string | null;
  // Lo que se ve cuando no hay ningún sobre listo ni fecha del próximo.
  empty?: ReactNode;
}) {
  const [schedules, setSchedules] = useState<PackSchedule[]>([]);
  const [openingId, setOpeningId] = useState<string | null>(null);
  const [loaded, setLoaded] = useState(false);
  const [error, setError] = useState<string | null>(notice);

  const load = useCallback(async () => {
    const { data, error: loadError } = await createClient().rpc("get_my_pack_schedules");
    setLoaded(true);
    if (loadError) {
      setError("No pudimos cargar tus sobres. Intenta de nuevo en un momento.");
      return;
    }
    const list = (data as PackSchedule[] | null) ?? [];
    setSchedules(list);
    announcePacksPending(hasReadyPack(list));
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  const failed = async (message: string) => {
    setOpeningId(null);
    setError(message);
    // Puede que se haya abierto en otra pestaña: se vuelve a leer.
    await load();
  };

  const open = async (id: string) => {
    setError(null);
    setOpeningId(id);
    const supabase = createClient();
    const { data: offerData, error: offerError } = await supabase.rpc("get_pack_offer", { p_player_row_id: id });
    if (offerError) return failed(offerError.message);
    const offer = readPackOffer(offerData);
    if (offer) return onOffer(offer);
    const { data, error: claimError } = await supabase.rpc("claim_scheduled_pack", { p_player_row_id: id });
    if (claimError) return failed(claimError.message);
    const pack = data as ClaimedPack;
    announcePacksPending(hasReadyPack(schedules.map((s) => (s.id === id ? { ...s, stored_count: pack.stored_count } : s))));
    onOpened(pack);
  };

  const ready = schedules.filter((s) => s.stored_count > 0);
  const nextLine = nearestNextText(schedules);
  if (!loaded && !error) return null;
  if (ready.length === 0 && !nextLine && !error) return <>{empty}</>;

  return (
    // Con un mat equipado, una sola caja envuelve el título y las tarjetas (clase mat-header).
    <section className="mat-header flex w-full max-w-md flex-col gap-3">
      <h1 className="text-center text-3xl sm:text-4xl">Tus sobres</h1>
      {error && (
        <p role="alert" className="rounded border border-danger/40 bg-danger/10 px-3 py-2 text-center text-sm text-danger">
          {error}
        </p>
      )}
      <ul className="flex flex-col gap-3">
        {ready.map((schedule) => (
          <ScheduleCard
            key={schedule.id}
            schedule={schedule}
            opening={openingId === schedule.id}
            disabled={openingId !== null}
            onOpen={() => void open(schedule.id)}
          />
        ))}
        {nextLine && (
          <li className="rounded-xl border border-line bg-surface px-4 py-3 text-center text-sm text-muted">{nextLine}</li>
        )}
      </ul>
    </section>
  );
}
