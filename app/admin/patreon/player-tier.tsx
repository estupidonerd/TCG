"use client";

import { useState, useTransition, type FormEvent } from "react";
import { useRouter } from "next/navigation";
import { fieldInputClass } from "@/components/admin/form-field";
import { ErrorMessage } from "@/components/admin/submit-button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import type { FoundPatron } from "@/lib/patreon/admin";
import { PATRON_TIERS, TIER_LABELS, tierLabel } from "@/lib/patreon/shared";
import { primaryButton, secondaryButton } from "../sobres-automaticos/fields";
import { searchPlayers, setTier } from "./actions";
import { PIN_HELP, PinSelect } from "./pin-select";

export function PlayerTier() {
  const [search, setSearch] = useState("");
  const [players, setPlayers] = useState<FoundPatron[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();

  const find = () => {
    setError(null);
    startTransition(async () => {
      const result = await searchPlayers(search);
      if (!result.ok) return setError(result.error);
      setPlayers(result.players);
    });
  };

  const submit = (e: FormEvent) => {
    e.preventDefault();
    find();
  };

  return (
    <section aria-label="Buscar jugador" className="flex flex-col gap-3">
      <h2 className="text-lg">Buscar jugador</h2>
      <form onSubmit={submit} className="flex flex-wrap gap-2">
        <div className="w-full max-w-sm">
          <input
            value={search}
            onChange={(e) => setSearch(e.target.value)}
            placeholder="Nombre, código o correo (mínimo 2 letras)"
            aria-label="Buscar jugador"
            className={fieldInputClass}
          />
        </div>
        <button type="submit" disabled={pending || search.trim().length < 2} className={secondaryButton}>
          Buscar
        </button>
      </form>
      <ErrorMessage message={error} />
      {players && players.length === 0 && <p className="text-sm text-marca-noche/70">Nadie coincide.</p>}
      {players?.map((p) => (
        <Player key={`${p.user_id}-${p.tier}-${p.link_email}-${p.pinned}`} player={p} onSaved={find} />
      ))}
    </section>
  );
}

function Player({ player: p, onSaved }: { player: FoundPatron; onSaved: () => void }) {
  const router = useRouter();
  const [value, setValue] = useState<string>(p.tier ?? "");
  const [email, setEmail] = useState(p.link_email ?? "");
  const [pin, setPin] = useState(p.pinned);
  const [confirm, setConfirm] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();

  const save = () => {
    setConfirm(null);
    setError(null);
    startTransition(async () => {
      const result = await setTier(p.user_id, value, email, pin);
      if (!result.ok) return setError(result.error);
      router.refresh();
      onSaved();
    });
  };

  const ask = () => {
    if (value === "") setConfirm(`Le quitas el nivel a ${p.player} y se borra su vínculo con Patreon. Conserva sus medallas y sus sobres guardados.`);
    else if (email.trim() === "" && !pin)
      setConfirm(`Sin correo de Patreon, la siguiente importación del CSV le quitará el nivel a ${p.player}.`);
    else save();
  };

  return (
    <div className="flex flex-col gap-2 rounded-lg border border-marca-noche/15 bg-white p-4">
      <p className="text-sm font-bold">
        {p.player} <span className="font-normal text-marca-noche/60">({p.code})</span>
      </p>
      <p className="break-all text-xs text-marca-noche/60">
        {p.account_email} · Nivel: {tierLabel(p.tier)}
        {p.suspended ? " (suspendido por conflicto)" : ""}
        {p.source ? ` · ${p.source === "auto" ? "verificado solo" : "puesto a mano"}` : ""}
        {p.pinned ? " · fijado a mano" : ""}
        {!p.tier && p.is_patron ? " · marcado sin verificar" : ""}
      </p>
      <div className="flex flex-wrap gap-2">
        <div className="w-40">
          <select value={value} onChange={(e) => setValue(e.target.value)} aria-label="Nivel" className={fieldInputClass}>
            <option value="">Ninguno</option>
            {PATRON_TIERS.map((t) => (
              <option key={t} value={t}>
                {TIER_LABELS[t]}
              </option>
            ))}
          </select>
        </div>
        <div className="w-full max-w-xs">
          <input value={email} onChange={(e) => setEmail(e.target.value)} placeholder="Correo de Patreon" aria-label="Correo de Patreon" className={fieldInputClass} />
        </div>
        {value !== "" && (
          <div className="w-44">
            <PinSelect pin={pin} onChange={setPin} />
          </div>
        )}
        <button type="button" onClick={ask} disabled={pending} className={primaryButton}>
          {pending ? "Guardando…" : "Guardar"}
        </button>
      </div>
      {value !== "" && <p className="text-xs text-marca-noche/60">{PIN_HELP}</p>}
      <ErrorMessage message={error} />
      {confirm && <ConfirmDialog message={confirm} confirmLabel="Sí, guardar" onConfirm={save} onCancel={() => setConfirm(null)} />}
    </div>
  );
}
