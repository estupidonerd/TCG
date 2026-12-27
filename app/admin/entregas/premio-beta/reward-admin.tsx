"use client";

import { useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { FormField, fieldInputClass } from "@/components/admin/form-field";
import { ErrorMessage } from "@/components/admin/submit-button";
import { DEFAULT_PARAMS, type RewardParams } from "@/lib/beta/reward";
import { previewReward, runReward, setArmed } from "./actions";
import type { LogRow, Preview, Summary } from "./types";

const card = "flex flex-col gap-3 rounded-lg border border-marca-noche/10 bg-white p-4";
const th = "px-2 py-1.5 text-left text-xs font-bold text-marca-noche/60";
const td = "px-2 py-1.5 text-sm";

const PARAM_LABELS: [keyof RewardParams, string][] = [
  ["cardsPerPack", "Cartas por sobre"],
  ["perLeftover", "Monedas por carta sobrante"],
  ["base", "Monedas base"],
  ["baseLegendary", "Monedas base con legendaria"],
];

// Lo que se pone en cero, lo que se borra y lo que se conserva, con su etiqueta.
const RESET_LABELS: [string, string][] = [
  ["decks", "Mazos que quedan vacíos"],
  ["deck_accounts", "Cuentas con esos mazos"],
  ["pending_trades", "Intercambios pendientes que se rechazan"],
  ["listings", "Publicaciones de mercado (todavía no hay mercado)"],
  ["wallets", "Cuentas con saldo que queda en 0"],
  ["wallet_coins", "Monedas que se retiran"],
  ["daily_attempts", "Retos diarios (y con ellos la racha)"],
  ["shield_uses", "Escudos usados"],
  ["weekly_claims", "Cartas de la semana reclamadas"],
  ["items", "Escudos y forjas extra en inventario"],
  ["forge_runs", "Forjas del historial"],
  ["cosmetics", "Skins y dorsos"],
  ["equipped", "Equipos de skin o dorso"],
  ["purchases", "Compras de la tienda"],
  ["season_rows", "Puntos y avisos de temporada"],
  ["packs_counters", "Contadores de sobres abiertos"],
  ["pending_gifts", "Regalos sin abrir que se anulan"],
  ["trades_hidden", "Intercambios del historial que se ocultan"],
  ["stored_packs", "Sobres automáticos acumulados"],
  ["pending_offers", "Elecciones de 1 de 3 pendientes"],
  ["automatic_medals", "Medallas automáticas que se quitan"],
  ["medal_cards_returned", "Cartas de medallas manuales y de Patreon que se devuelven"],
];
const KEEP_LABELS: [string, string][] = [
  ["profiles", "Perfiles"],
  ["redemptions", "Códigos canjeados"],
  ["manual_medals", "Medallas manuales otorgadas"],
  ["contacts", "Amigos guardados"],
  ["blocked", "Bloqueos"],
  ["banned", "Cuentas baneadas (no reciben ni pierden)"],
  ["ledger", "Movimientos del libro de monedas"],
];

function Totals({ title, values, labels }: { title: string; values: Record<string, number>; labels: [string, string][] }) {
  return (
    <div className={card}>
      <h2 className="text-lg">{title}</h2>
      <dl className="grid gap-x-4 gap-y-1 text-sm sm:grid-cols-2">
        {labels.map(([key, label]) => (
          <div key={key} className="flex justify-between gap-3 border-b border-marca-noche/5 py-0.5">
            <dt className="text-marca-noche/70">{label}</dt>
            <dd className="font-bold tabular-nums">{values[key] ?? 0}</dd>
          </div>
        ))}
      </dl>
    </div>
  );
}

function Help() {
  return (
    <div className="rounded bg-marca-amarillo/30 px-3 py-2 text-sm">
      <p>
        Se ejecuta una sola vez, con el juego en «Cerrado». Antes, saca la copia de seguridad: no hay botón para revertir.
      </p>
      <p className="mt-1 font-bold">
        Después de ejecutar el premio NO se debe correr el rollback de la migración: borraría lo que quedó guardado.
      </p>
    </div>
  );
}

export function RewardAdmin({
  armed,
  packTypes,
  suggested,
  initialPreview,
  initialError,
  log,
}: {
  armed: boolean;
  packTypes: { id: string; name: string }[];
  suggested: string;
  initialPreview: Preview | null;
  initialError: string | null;
  log: LogRow[];
}) {
  const router = useRouter();
  const [packTypeId, setPackTypeId] = useState(suggested);
  const [params, setParams] = useState<Record<keyof RewardParams, string>>(
    () => Object.fromEntries(Object.entries(DEFAULT_PARAMS).map(([k, v]) => [k, String(v)])) as Record<keyof RewardParams, string>,
  );
  const [preview, setPreview] = useState(initialPreview);
  // La vista previa es de lo último que se calculó: si se cambia algo, hay que recalcular antes de ejecutar.
  const [stale, setStale] = useState(false);
  const [error, setError] = useState(initialError);
  const [word, setWord] = useState("");
  const [summary, setSummary] = useState<Summary | null>(null);
  const [pending, startTransition] = useTransition();

  const numbers = () => Object.fromEntries(Object.entries(params).map(([k, v]) => [k, v === "" ? NaN : Number(v)])) as RewardParams;

  const recalculate = () => {
    setError(null);
    startTransition(async () => {
      const result = await previewReward(packTypeId, numbers());
      if (!result.ok) return setError(result.error);
      setPreview(result.value);
      setStale(false);
    });
  };

  const toggleArmed = (next: boolean) => {
    setError(null);
    startTransition(async () => {
      const result = await setArmed(next);
      if (!result.ok) return setError(result.error);
      router.refresh();
      const again = await previewReward(packTypeId, numbers());
      if (again.ok) setPreview(again.value);
      setStale(false);
    });
  };

  const run = () => {
    setError(null);
    startTransition(async () => {
      const result = await runReward(packTypeId, numbers(), word);
      if (!result.ok) return setError(result.error);
      setSummary(result.value);
      router.refresh();
    });
  };

  // Ya ejecutado: solo lectura, con el registro.
  if (log.length > 0) {
    return (
      <div className="flex flex-col gap-4">
        <h1 className="text-2xl">Premio de cierre de la beta</h1>
        <Help />
        {summary && (
          <p role="status" className="rounded border border-marca-violeta/40 bg-marca-violeta/10 px-3 py-2 text-sm font-semibold">
            Listo: {summary.accounts} cuentas premiadas, {summary.packs} sobres en {summary.gifts} regalos, {summary.coins} monedas,{" "}
            {summary.legendary} con legendaria, {summary.cards_removed} cartas quitadas, {summary.decks} mazos vaciados y{" "}
            {summary.trades} intercambios rechazados.
          </p>
        )}
        <div className={card}>
          <h2 className="text-lg">
            Registro · {log.length} cuentas · {new Date(log[0].executed_at).toLocaleString("es-CO", { timeZone: "America/Bogota" })}
          </h2>
          <div className="overflow-x-auto">
            <table className="w-full min-w-[36rem]">
              <thead>
                <tr>
                  {["Jugador", "Código", "Cartas", "Sobres", "Sobrantes", "Monedas", "Legendaria"].map((h) => (
                    <th key={h} className={th}>
                      {h}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {log.map((r, i) => (
                  <tr key={i} className="border-t border-marca-noche/10">
                    <td className={td}>{r.name ?? "Sin nombre"}</td>
                    <td className={td}>{r.code}</td>
                    <td className={td}>{r.cards_before}</td>
                    <td className={td}>{r.packs_granted}</td>
                    <td className={td}>{r.leftover_cards}</td>
                    <td className={td}>{r.coins_granted}</td>
                    <td className={td}>{r.had_legendary ? "Sí" : "No"}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>
      </div>
    );
  }

  const canRun = Boolean(preview) && !stale && preview!.blockers.length === 0 && word === "PREMIO" && !pending;

  return (
    <div className="flex flex-col gap-4">
      <h1 className="text-2xl">Premio de cierre de la beta</h1>
      <Help />
      <ErrorMessage message={error} />

      <div className={card}>
        <label className="flex items-start gap-3">
          <input
            type="checkbox"
            role="switch"
            checked={armed}
            onChange={(e) => toggleArmed(e.target.checked)}
            disabled={pending}
            className="mt-1 h-5 w-5 accent-accent"
          />
          <span className="flex flex-col">
            <span className="text-sm font-bold">Interruptor del premio {armed ? "(armado)" : "(apagado)"}</span>
            <span className="text-xs text-marca-noche/60">Apagado, no se puede ejecutar. Se apaga solo al terminar.</span>
          </span>
        </label>
      </div>

      <div className={card}>
        <FormField label="Tipo de sobre del premio" hint="El de BetaRewards. No puede haber forma de que dé una legendaria.">
          <select
            value={packTypeId}
            onChange={(e) => {
              setPackTypeId(e.target.value);
              setStale(true);
            }}
            className={fieldInputClass}
          >
            <option value="">Elige un tipo de sobre</option>
            {packTypes.map((p) => (
              <option key={p.id} value={p.id}>
                {p.name}
              </option>
            ))}
          </select>
        </FormField>
        <div className="grid gap-3 sm:grid-cols-4">
          {PARAM_LABELS.map(([key, label]) => (
            <FormField key={key} label={label}>
              <input
                type="number"
                min={key === "cardsPerPack" ? 1 : 0}
                value={params[key]}
                onChange={(e) => {
                  setParams((p) => ({ ...p, [key]: e.target.value }));
                  setStale(true);
                }}
                className={fieldInputClass}
              />
            </FormField>
          ))}
        </div>
        <button
          type="button"
          onClick={recalculate}
          disabled={pending}
          className="self-start rounded border border-marca-violeta px-4 py-2 text-sm font-semibold text-marca-violeta disabled:opacity-50"
        >
          {pending ? "Un momento…" : "Actualizar vista previa"}
        </button>
        {stale && <p className="text-xs font-semibold text-marca-rojo">Cambiaste algo: actualiza la vista previa antes de ejecutar.</p>}
      </div>

      {preview && (
        <>
          <div className={card}>
            <h2 className="text-lg">Lo que se reparte</h2>
            <p className="text-sm">
              <b>{preview.totals.accounts}</b> cuentas · <b>{preview.totals.cards}</b> cartas que se quitan · <b>{preview.totals.packs}</b> sobres
              en <b>{preview.totals.gifts}</b> regalos · <b>{preview.totals.coins}</b> monedas · <b>{preview.totals.shields}</b> escudos ·{" "}
              <b>{preview.totals.legendary}</b> con legendaria
            </p>
            <div className="overflow-x-auto">
              <table className="w-full min-w-[36rem]">
                <thead>
                  <tr>
                    {["Jugador", "Código", "Cartas", "Sobres", "Sobrantes", "Monedas", "Legendaria"].map((h) => (
                      <th key={h} className={th}>
                        {h}
                      </th>
                    ))}
                  </tr>
                </thead>
                <tbody>
                  {preview.accounts.map((a) => (
                    <tr key={a.user_id} className="border-t border-marca-noche/10">
                      <td className={td}>{a.name ?? "Sin nombre"}</td>
                      <td className={td}>{a.code}</td>
                      <td className={td}>{a.cards_before}</td>
                      <td className={td}>{a.packs}</td>
                      <td className={td}>{a.leftover}</td>
                      <td className={td}>{a.coins}</td>
                      <td className={td}>{a.had_legendary ? "Sí" : "No"}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </div>
          <Totals title="Lo que se reinicia" values={preview.reset} labels={RESET_LABELS} />
          <Totals title="Lo que se conserva" values={preview.keep} labels={KEEP_LABELS} />
        </>
      )}

      <div className={card}>
        <h2 className="text-lg">Ejecutar</h2>
        {preview && preview.blockers.length > 0 && (
          <ul className="list-disc pl-5 text-sm font-semibold text-marca-rojo">
            {preview.blockers.map((b) => (
              <li key={b}>{b}</li>
            ))}
          </ul>
        )}
        <FormField label="Escribe PREMIO para confirmar">
          <input value={word} onChange={(e) => setWord(e.target.value)} autoComplete="off" className={fieldInputClass} />
        </FormField>
        <button
          type="button"
          onClick={run}
          disabled={!canRun}
          className="self-start rounded bg-marca-rojo px-4 py-2 text-sm font-semibold text-marca-claro disabled:cursor-not-allowed disabled:opacity-40"
        >
          Ejecutar premio
        </button>
      </div>
    </div>
  );
}
