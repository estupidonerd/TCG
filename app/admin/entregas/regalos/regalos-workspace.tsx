"use client";

import { useState } from "react";
import { CollapsibleSection } from "@/components/admin/collapsible-section";
import { PlayerSearch } from "@/components/admin/player-search";
import { ErrorMessage, SecondaryButton } from "@/components/admin/submit-button";
import type { PackTypeOption } from "@/app/admin/entregas/automaticos/data";
import type { PlayerOption } from "@/lib/admin/search-players";
import type { AdminCosmetic } from "@/lib/cosmetics/types";
import { BulkAdmin } from "./bulk-admin";
import type { GiftPickableCard } from "./gift-cards-field";
import { GiveMedal } from "./give-medal";
import { GiveStyle } from "./give-style";
import { PlayerWalletPanel } from "./player-wallet-panel";
import { RegalosAdmin } from "./regalos-admin";
import type { GiftBatchRow } from "./types";

const playerName = (player: PlayerOption) => player.name || player.email || player.code || "Sin nombre";

// Todo lo que se le da a un jugador. Se elige una vez arriba y lo usan monedas y objetos, medalla y estilo; el regalo
// de cartas y sobres admite además varios destinatarios, y el modo masivo trabaja solo con correos.
export function RegalosWorkspace({
  initialPlayer,
  openBulk,
  cards,
  packTypes,
  batches,
  batchesError,
  items,
  cosmetics,
  bulkPackTypes,
}: {
  // Cuando se llega con «Dar algo» desde Usuarios.
  initialPlayer: PlayerOption | null;
  // Cuando se llega por la ruta vieja del modo masivo.
  openBulk: boolean;
  cards: GiftPickableCard[];
  packTypes: { id: string; name: string }[];
  batches: GiftBatchRow[];
  batchesError: string | null;
  items: { item_key: string; label: string; max_quantity: number | null }[] | null;
  cosmetics: AdminCosmetic[] | null;
  // null: la migración de sobres automáticos no está en este proyecto.
  bulkPackTypes: PackTypeOption[] | null;
}) {
  const [player, setPlayer] = useState<PlayerOption | null>(initialPlayer);
  const [term, setTerm] = useState("");
  const [error, setError] = useState<string | null>(null);

  const needsPlayer = <p className="text-sm text-muted">Elige un jugador arriba.</p>;

  return (
    <div className="flex flex-col gap-4">
      <div className="rounded-lg border-2 border-marca-violeta/40 bg-surface p-4">
        {player ? (
          <div className="flex flex-wrap items-center justify-between gap-3">
            <div className="flex min-w-0 flex-col">
              <span className="text-xs font-bold uppercase tracking-wide text-muted">Jugador elegido</span>
              <span className="truncate text-lg font-bold text-fg">{playerName(player)}</span>
              <span className="truncate text-xs text-muted">
                {[player.code, player.email].filter(Boolean).join(" · ")}
              </span>
              {player.banned && <span className="text-xs font-bold uppercase text-marca-rojo">Cuenta suspendida</span>}
            </div>
            <SecondaryButton onClick={() => setPlayer(null)}>Cambiar</SecondaryButton>
          </div>
        ) : (
          <div className="flex max-w-lg flex-col gap-2">
            <PlayerSearch
              term={term}
              onTermChange={setTerm}
              onPick={(picked) => {
                setPlayer(picked);
                setTerm("");
                setError(null);
              }}
              onError={setError}
              label="Jugador"
              hint="Por nombre, código o correo. Vale para monedas, objetos, medalla y estilo."
              showEmail
              showBanned
            />
            <ErrorMessage message={error} />
          </div>
        )}
      </div>

      <CollapsibleSection id="regalos-cartas" title="Cartas y sobres" defaultOpen={!openBulk}>
        <RegalosAdmin
          cards={cards}
          packTypes={packTypes}
          batches={batches}
          batchesError={batchesError}
          initialPlayer={initialPlayer}
          player={player}
        />
      </CollapsibleSection>

      <CollapsibleSection id="regalos-monedas" title="Monedas y objetos" defaultOpen={Boolean(initialPlayer)}>
        {items === null ? (
          <p className="text-sm text-marca-rojo">
            No se pudo leer el catálogo de objetos. ¿Ya corriste la migración 20261006000000_coins_base.sql en este
            proyecto?
          </p>
        ) : player ? (
          <PlayerWalletPanel key={player.id} items={items} player={player} />
        ) : (
          needsPlayer
        )}
      </CollapsibleSection>

      <CollapsibleSection id="regalos-medalla" title="Medalla">
        {player ? <GiveMedal key={player.id} userId={player.id} name={playerName(player)} /> : needsPlayer}
      </CollapsibleSection>

      <CollapsibleSection id="regalos-estilo" title="Estilo">
        {cosmetics === null ? (
          <p className="text-sm text-marca-rojo">
            No se pudieron leer los estilos. ¿Ya corriste la migración 20261104000000 en este proyecto?
          </p>
        ) : player ? (
          <GiveStyle key={player.id} userId={player.id} name={playerName(player)} cosmetics={cosmetics} />
        ) : (
          needsPlayer
        )}
      </CollapsibleSection>

      <CollapsibleSection
        id="regalos-masivo"
        title="Masivo"
        note="Además de dar sobres a una lista de correos, aquí cambias cada cuántos días les llegan, pausas, reactivas y quitas sus programaciones. No usa el jugador elegido arriba."
        forceOpen={openBulk}
      >
        {bulkPackTypes === null ? (
          <p className="text-sm text-marca-rojo">
            No se pudieron leer los sobres automáticos. ¿Ya corriste la migración 20261113000000 en este proyecto?
          </p>
        ) : (
          <BulkAdmin packTypes={bulkPackTypes} />
        )}
      </CollapsibleSection>
    </div>
  );
}
