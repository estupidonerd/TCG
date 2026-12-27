"use client";

import { useMemo, useState, useTransition } from "react";
import { FORGE_LIMITS, numText, percentText } from "@/lib/forge/admin";
import { RARITY_LABELS } from "@/lib/supabase/types";
import type { Rarity } from "@/lib/supabase/types";
import { REASON_TEXT, MAXED_TEXT, itemEffectText } from "@/lib/forge/format";
import type { AdminForgeItem, ForgeOutcome, ForgeSimulation } from "@/lib/forge/types";
import { runForgeSimulation } from "./actions";

export type SimCard = { id: string; name: string; rarity: Rarity; isVariant: boolean };

const buttonClass =
  "min-h-11 rounded border border-line-strong bg-surface px-4 py-2 text-sm font-semibold text-fg transition-colors hover:border-accent hover:text-accent disabled:cursor-not-allowed disabled:opacity-50";
const primaryButton =
  "min-h-11 rounded bg-primary px-4 py-2 text-sm font-semibold text-on-primary-soft transition-opacity hover:opacity-90 disabled:cursor-not-allowed disabled:opacity-50";
const OUTCOMES: { key: ForgeOutcome; label: string }[] = [
  { key: "fail", label: "Falla" },
  { key: "variant", label: "Variante" },
  { key: "rare", label: "Rara" },
  { key: "epic", label: "Épica" },
  { key: "common", label: "Común (forja segura)" },
  { key: "legendary", label: "Legendaria" },
];

// El simulador: elige cartas con cantidad y simula miles de forjas SIN tocar ningún dato.
export function Simulator({ cards, items }: { cards: SimCard[]; items: AdminForgeItem[] }) {
  const [itemId, setItemId] = useState("");
  const [query, setQuery] = useState("");
  const [chosen, setChosen] = useState<{ id: string; quantity: number }[]>([]);
  const [runs, setRuns] = useState("1000");
  const [error, setError] = useState<string | null>(null);
  const [data, setData] = useState<ForgeSimulation | null>(null);
  const [pending, startTransition] = useTransition();

  const byId = useMemo(() => new Map(cards.map((c) => [c.id, c])), [cards]);
  const matches = useMemo(() => {
    const q = query.trim().toLowerCase();
    if (q.length < 2) return [];
    return cards.filter((c) => c.name.toLowerCase().includes(q)).slice(0, 6);
  }, [cards, query]);
  const total = chosen.reduce((sum, c) => sum + c.quantity, 0);

  const add = (id: string) => {
    setChosen((current) => (current.some((c) => c.id === id) ? current : [...current, { id, quantity: 1 }]));
    setQuery("");
  };
  const setQuantity = (id: string, quantity: number) =>
    setChosen((current) => current.map((c) => (c.id === id ? { ...c, quantity } : c)));

  const simulate = () => {
    if (pending) return;
    setError(null);
    startTransition(async () => {
      try {
        const result = await runForgeSimulation(
          chosen.map((c) => ({ card_id: c.id, quantity: c.quantity })),
          runs.trim() === "" ? Number.NaN : Number(runs),
          itemId,
        );
        if (!result.ok) {
          setError(result.error);
          return;
        }
        setData(result.data);
      } catch {
        setError("No se pudo completar. Intenta de nuevo.");
      }
    });
  };

  return (
    <div className="flex flex-col gap-4 rounded-lg border border-line bg-surface p-4">
      <label className="flex flex-col gap-1">
        <span className="text-xs font-semibold uppercase tracking-wide text-muted">Agregar una carta</span>
        <input
          type="search"
          value={query}
          onChange={(e) => setQuery(e.target.value)}
          placeholder="Escribe al menos 2 letras del nombre…"
          className="w-full rounded border border-line-strong bg-surface px-3 py-2 text-sm text-fg focus:border-accent focus:outline-none"
        />
      </label>
      {matches.length > 0 && (
        <ul className="flex flex-col gap-1">
          {matches.map((card) => (
            <li key={card.id}>
              <button
                type="button"
                onClick={() => add(card.id)}
                className="flex min-h-11 w-full items-center justify-between gap-2 rounded border border-line bg-surface px-3 py-2 text-left text-sm text-fg hover:border-accent"
              >
                <span>
                  {card.name}
                  {card.isVariant && " ❖"}
                </span>
                <span className="text-xs text-muted">{RARITY_LABELS[card.rarity]}</span>
              </button>
            </li>
          ))}
        </ul>
      )}

      {chosen.length > 0 && (
        <ul className="flex flex-col gap-2">
          {chosen.map((c) => {
            const card = byId.get(c.id);
            return (
              <li key={c.id} className="flex flex-wrap items-center gap-2 rounded border border-line px-3 py-2 text-sm">
                <span className="min-w-0 flex-1 font-semibold text-fg">
                  {card?.name ?? "Carta"}
                  {card?.isVariant && " ❖"}
                  <span className="ml-2 text-xs font-normal text-muted">{card ? RARITY_LABELS[card.rarity] : ""}</span>
                </span>
                <label className="flex items-center gap-1 text-xs text-muted">
                  Copias
                  <input
                    type="number"
                    min={1}
                    max={100}
                    value={c.quantity}
                    onChange={(e) => setQuantity(c.id, Math.max(1, Math.trunc(Number(e.target.value)) || 1))}
                    className="w-16 rounded border border-line-strong bg-surface px-2 py-1 text-sm text-fg"
                  />
                </label>
                <button
                  type="button"
                  onClick={() => setChosen((current) => current.filter((x) => x.id !== c.id))}
                  className="min-h-9 rounded px-2 text-xs font-semibold text-muted hover:text-danger"
                >
                  Quitar
                </button>
              </li>
            );
          })}
        </ul>
      )}

      <div className="flex flex-wrap items-end gap-3">
        <label className="flex flex-col gap-1">
          <span className="text-sm font-semibold text-fg">Objeto</span>
          <select
            value={itemId}
            onChange={(e) => setItemId(e.target.value)}
            className="rounded border border-line-strong bg-surface px-3 py-2 text-sm text-fg focus:border-accent focus:outline-none"
          >
            <option value="">Ninguno</option>
            {items.map((i) => (
              <option key={i.id} value={i.id}>
                {i.name} · {itemEffectText(i)}
                {i.active ? "" : " (inactivo)"}
              </option>
            ))}
          </select>
        </label>
        <label className="flex flex-col gap-1">
          <span className="text-sm font-semibold text-fg">Simulaciones</span>
          <input
            type="number"
            min={FORGE_LIMITS.simulationRuns.min}
            max={FORGE_LIMITS.simulationRuns.max}
            value={runs}
            onChange={(e) => setRuns(e.target.value)}
            className="w-28 rounded border border-line-strong bg-surface px-3 py-2 text-sm text-fg focus:border-accent focus:outline-none"
          />
        </label>
        <button type="button" onClick={simulate} disabled={pending || chosen.length === 0} className={primaryButton}>
          {pending ? "Simulando…" : `Simular con ${total} ${total === 1 ? "carta" : "cartas"}`}
        </button>
        <button type="button" onClick={() => { setChosen([]); setData(null); setError(null); }} className={buttonClass}>
          Limpiar
        </button>
      </div>
      {error && (
        <p role="alert" className="rounded border border-danger/40 bg-danger/10 px-3 py-2 text-sm text-danger">
          {error}
        </p>
      )}

      {data && (
        <div className="flex flex-col gap-3">
          <p className="text-sm text-muted">
            {data.runs} simulaciones con {data.cards} {data.cards === 1 ? "carta" : "cartas"}.{" "}
            {data.has_variant
              ? `Hay variante posible: ${data.candidates
                  .map((c) => `${byId.get(c.card_id)?.name ?? "variante"} (base x${c.weight})`)
                  .join(", ")}.`
              : "No hay variante posible con estas cartas."}
          </p>
          {data.item && (
            <p className="text-sm text-fg">
              {data.item.usable
                ? `Con el objeto aplicado.${data.item.maxed ? ` ${MAXED_TEXT} (llegó al piso del fallo).` : ""}`
                : `El objeto no se puede usar (${data.item.reason ? REASON_TEXT[data.item.reason] : ""}): se simuló sin él.`}
            </p>
          )}
          <p className="text-sm text-muted">
            La común saldría de: {data.common_sets.length > 0 ? data.common_sets.join(" o ") : "ninguna expansión"}. La
            legendaria saldría de: {data.legendary_sets.length > 0 ? data.legendary_sets.join(" o ") : "ninguna expansión"}.
          </p>
          <div className="overflow-x-auto rounded border border-line">
            <table className="w-full text-left text-sm">
              <caption className="sr-only">Resultado de la simulación</caption>
              <thead className="border-b border-line text-xs uppercase text-muted">
                <tr>
                  <th scope="col" className="px-3 py-2">Resultado</th>
                  <th scope="col" className="px-3 py-2 text-right">Peso</th>
                  <th scope="col" className="px-3 py-2 text-right">Probabilidad</th>
                  <th scope="col" className="px-3 py-2 text-right">Salió</th>
                </tr>
              </thead>
              <tbody>
                {OUTCOMES.map(({ key, label }) => (
                  <tr key={key} className="border-b border-line last:border-0">
                    <th scope="row" className="px-3 py-2 font-semibold text-fg">{label}</th>
                    <td className="px-3 py-2 text-right tabular-nums">{numText(data.weights[key])}</td>
                    <td className="px-3 py-2 text-right tabular-nums">{percentText(data.probabilities[key])}</td>
                    <td className="px-3 py-2 text-right tabular-nums">
                      {data.counts[key]} <span className="text-muted">({percentText(data.counts[key] / data.runs)})</span>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>
      )}
    </div>
  );
}
