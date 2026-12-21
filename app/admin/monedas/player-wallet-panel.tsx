"use client";

import { useState, useTransition, type FormEvent } from "react";
import { CoinAmount } from "@/components/coins/coin-amount";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import type { AdminUserWallet } from "@/lib/supabase/types";
import {
  adjustPlayerCoins,
  getPlayerWallet,
  grantPlayerItem,
  searchPlayers,
  type PlayerHit,
} from "./actions";

type CatalogItem = { item_key: string; label: string; max_quantity: number | null };

const inputClass =
  "w-full rounded border border-line-strong bg-surface px-3 py-2 text-sm text-fg focus:border-accent focus:outline-none";
const primaryButton =
  "rounded bg-primary px-4 py-2 text-sm font-semibold text-on-primary-soft transition-opacity hover:opacity-90 disabled:cursor-not-allowed disabled:opacity-50";

const dateFormat = new Intl.DateTimeFormat("es-CO", {
  timeZone: "America/Bogota",
  year: "numeric",
  month: "short",
  day: "numeric",
  hour: "numeric",
  minute: "2-digit",
});

// Buscar un jugador por correo, nombre o código, ver su saldo, sus objetos y sus
// movimientos, ajustar el saldo (con nota obligatoria) y darle objetos. Todo pasa
// por Server Actions que verifican is_admin y llaman a las funciones del admin.
export function PlayerWalletPanel({ items }: { items: CatalogItem[] }) {
  const [term, setTerm] = useState("");
  const [hits, setHits] = useState<PlayerHit[] | null>(null);
  const [selected, setSelected] = useState<PlayerHit | null>(null);
  const [wallet, setWallet] = useState<AdminUserWallet | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();

  const [amount, setAmount] = useState("");
  const [coinNote, setCoinNote] = useState("");
  const [confirmingAdjust, setConfirmingAdjust] = useState(false);
  const [itemKey, setItemKey] = useState(items[0]?.item_key ?? "");
  const [qty, setQty] = useState("1");
  const [itemNote, setItemNote] = useState("");

  const label = (p: PlayerHit) => p.display_name || p.email || p.player_code || p.id;

  const loadWallet = (player: PlayerHit) => {
    startTransition(async () => {
      const result = await getPlayerWallet(player.id);
      if ("error" in result) {
        setError(result.error);
        return;
      }
      setWallet(result.wallet);
    });
  };

  const handleSearch = (event: FormEvent) => {
    event.preventDefault();
    setError(null);
    setNotice(null);
    setSelected(null);
    setWallet(null);
    startTransition(async () => {
      const result = await searchPlayers(term);
      if ("error" in result) {
        setError(result.error);
        setHits(null);
        return;
      }
      setHits(result.users);
    });
  };

  const choose = (player: PlayerHit) => {
    setSelected(player);
    setError(null);
    setNotice(null);
    setAmount("");
    setCoinNote("");
    setItemNote("");
    loadWallet(player);
  };

  const parsedAmount = Number(amount);
  const amountOk = amount.trim() !== "" && Number.isInteger(parsedAmount) && parsedAmount !== 0;

  const applyAdjust = () => {
    if (!selected) return;
    setConfirmingAdjust(false);
    setError(null);
    setNotice(null);
    startTransition(async () => {
      const result = await adjustPlayerCoins(selected.id, parsedAmount, coinNote);
      if ("error" in result) {
        setError(result.error);
        return;
      }
      setAmount("");
      setCoinNote("");
      setNotice("Saldo actualizado.");
      loadWallet(selected);
    });
  };

  const handleGrantItem = (event: FormEvent) => {
    event.preventDefault();
    if (!selected) return;
    setError(null);
    setNotice(null);
    startTransition(async () => {
      const result = await grantPlayerItem(selected.id, itemKey, Number(qty), itemNote);
      if ("error" in result) {
        setError(result.error);
        return;
      }
      setItemNote("");
      setNotice(
        result.delivered === Number(qty)
          ? "Objeto entregado."
          : `Se entregaron ${result.delivered}: límite máximo alcanzado.`,
      );
      loadWallet(selected);
    });
  };

  return (
    <section aria-labelledby="jugador-saldo" className="flex flex-col gap-4">
      <h2 id="jugador-saldo" className="text-xl">
        Jugadores
      </h2>

      <form onSubmit={handleSearch} role="search" className="flex max-w-lg flex-col gap-2 sm:flex-row">
        <label className="min-w-0 flex-1">
          <span className="sr-only">Buscar jugador</span>
          <input
            type="search"
            value={term}
            onChange={(e) => setTerm(e.target.value)}
            placeholder="Correo, nombre o código del jugador…"
            autoComplete="off"
            className={inputClass}
          />
        </label>
        <button type="submit" disabled={pending} className={primaryButton}>
          Buscar
        </button>
      </form>

      {error && (
        <p role="alert" className="max-w-lg rounded border border-danger/40 bg-danger/10 px-3 py-2 text-sm text-danger">
          {error}
        </p>
      )}
      {notice && (
        <p role="status" className="max-w-lg rounded border border-accent/40 bg-accent/10 px-3 py-2 text-sm text-accent">
          {notice}
        </p>
      )}

      {hits && hits.length === 0 && <p className="text-sm text-muted">Ningún jugador coincide con la búsqueda.</p>}
      {hits && hits.length > 0 && !selected && (
        <ul className="flex max-w-lg flex-col divide-y divide-line rounded-lg border border-line bg-surface">
          {hits.map((player) => (
            <li key={player.id}>
              <button
                type="button"
                onClick={() => choose(player)}
                className="flex w-full flex-col items-start gap-0.5 px-4 py-3 text-left hover:bg-fg/5"
              >
                <span className="text-sm font-semibold text-fg">{label(player)}</span>
                <span className="text-xs text-muted">
                  {player.email || "sin correo"}
                  {player.player_code && ` · ${player.player_code}`}
                </span>
              </button>
            </li>
          ))}
        </ul>
      )}

      {selected && (
        <div className="flex flex-col gap-6 rounded-lg border border-line bg-surface p-4">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <div className="flex flex-col">
              <span className="text-lg font-bold text-fg">{label(selected)}</span>
              <span className="text-xs text-muted">{selected.email || "sin correo"}</span>
            </div>
            <button
              type="button"
              onClick={() => {
                setSelected(null);
                setWallet(null);
                setNotice(null);
              }}
              className="rounded border border-line-strong px-3 py-1.5 text-sm font-semibold text-fg hover:border-accent hover:text-accent"
            >
              Elegir otro jugador
            </button>
          </div>

          {!wallet ? (
            <p className="text-sm text-muted">Cargando…</p>
          ) : (
            <>
              <div className="flex flex-wrap items-center gap-6">
                <div className="flex flex-col">
                  <span className="text-xs text-muted">Saldo</span>
                  <CoinAmount amount={wallet.balance} className="text-2xl font-bold text-fg" />
                </div>
                {/* Los retirados solo se ven si el jugador todavía tiene alguno. */}
                {wallet.items.filter((item) => item.quantity > 0 || items.some((i) => i.item_key === item.item_key)).map((item) => (
                  <div key={item.item_key} className="flex flex-col">
                    <span className="text-xs text-muted">{item.label}</span>
                    <span className="text-lg font-bold text-fg">
                      {item.quantity}
                      {item.max_quantity !== null && (
                        <span className="text-sm font-normal text-muted"> de {item.max_quantity}</span>
                      )}
                    </span>
                  </div>
                ))}
              </div>

              <div className="grid gap-6 lg:grid-cols-2">
                <form
                  onSubmit={(e) => {
                    e.preventDefault();
                    if (amountOk && coinNote.trim()) setConfirmingAdjust(true);
                  }}
                  className="flex flex-col gap-3"
                  aria-labelledby="ajustar-saldo"
                >
                  <h3 id="ajustar-saldo" className="text-base">
                    Ajustar saldo
                  </h3>
                  <label className="flex flex-col gap-1">
                    <span className="text-sm font-semibold text-fg">Cifra (positiva suma, negativa resta)</span>
                    <input
                      type="number"
                      step={1}
                      inputMode="numeric"
                      value={amount}
                      onChange={(e) => setAmount(e.target.value)}
                      placeholder="Por ejemplo 50 o -20"
                      className={inputClass}
                    />
                  </label>
                  <label className="flex flex-col gap-1">
                    <span className="text-sm font-semibold text-fg">Nota (obligatoria)</span>
                    <textarea
                      value={coinNote}
                      onChange={(e) => setCoinNote(e.target.value)}
                      maxLength={300}
                      rows={2}
                      placeholder="Por qué haces este ajuste"
                      className={inputClass}
                    />
                  </label>
                  <button type="submit" disabled={pending || !amountOk || !coinNote.trim()} className={`${primaryButton} self-start`}>
                    Aplicar ajuste
                  </button>
                </form>

                <form onSubmit={handleGrantItem} className="flex flex-col gap-3" aria-labelledby="dar-objeto">
                  <h3 id="dar-objeto" className="text-base">
                    Dar objetos
                  </h3>
                  <div className="flex gap-3">
                    <label className="flex min-w-0 flex-1 flex-col gap-1">
                      <span className="text-sm font-semibold text-fg">Objeto</span>
                      <select value={itemKey} onChange={(e) => setItemKey(e.target.value)} className={inputClass}>
                        {items.map((item) => (
                          <option key={item.item_key} value={item.item_key}>
                            {item.label}
                          </option>
                        ))}
                      </select>
                    </label>
                    <label className="flex w-24 flex-col gap-1">
                      <span className="text-sm font-semibold text-fg">Cantidad</span>
                      <input
                        type="number"
                        min={1}
                        max={1000}
                        step={1}
                        value={qty}
                        onChange={(e) => setQty(e.target.value)}
                        className={inputClass}
                      />
                    </label>
                  </div>
                  <label className="flex flex-col gap-1">
                    <span className="text-sm font-semibold text-fg">Nota (obligatoria)</span>
                    <textarea
                      value={itemNote}
                      onChange={(e) => setItemNote(e.target.value)}
                      maxLength={300}
                      rows={2}
                      placeholder="Para qué se lo das"
                      className={inputClass}
                    />
                  </label>
                  <button
                    type="submit"
                    disabled={pending || !itemNote.trim() || !Number.isInteger(Number(qty)) || Number(qty) < 1}
                    className={`${primaryButton} self-start`}
                  >
                    Dar objeto
                  </button>
                </form>
              </div>

              <div className="flex flex-col gap-2">
                <h3 className="text-base">Últimos movimientos</h3>
                {wallet.history.length === 0 ? (
                  <p className="text-sm text-muted">Todavía no tiene movimientos.</p>
                ) : (
                  <ul className="flex flex-col divide-y divide-line">
                    {wallet.history.map((movement) => (
                      <li key={movement.id} className="flex items-start justify-between gap-3 py-2">
                        <div className="min-w-0">
                          <p className="text-sm font-semibold text-fg">{movement.label}</p>
                          <p className="text-xs text-muted">
                            {dateFormat.format(new Date(movement.created_at))}
                            {movement.ref_id && ` · ${movement.ref_id}`}
                          </p>
                        </div>
                        <CoinAmount
                          amount={movement.amount}
                          showSign
                          className={`shrink-0 text-sm font-bold ${movement.amount < 0 ? "text-danger" : "text-fg"}`}
                        />
                      </li>
                    ))}
                  </ul>
                )}
              </div>
            </>
          )}
        </div>
      )}

      {confirmingAdjust && selected && (
        <ConfirmDialog
          message={`Vas a ${parsedAmount > 0 ? "sumar" : "restar"} ${new Intl.NumberFormat("es-CO").format(Math.abs(parsedAmount))} al saldo de ${label(selected)}. ¿Seguro?`}
          confirmLabel="Aplicar ajuste"
          destructive={parsedAmount < 0}
          onConfirm={applyAdjust}
          onCancel={() => setConfirmingAdjust(false)}
        />
      )}
    </section>
  );
}
