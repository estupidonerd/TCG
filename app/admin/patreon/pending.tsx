"use client";

import { useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { fieldInputClass } from "@/components/admin/form-field";
import { ErrorMessage } from "@/components/admin/submit-button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import type { Overview, OverviewRequest } from "@/lib/patreon/admin";
import { PATRON_TIERS, TIER_LABELS, adminReason, tierLabel } from "@/lib/patreon/shared";
import { dangerButton, primaryButton, secondaryButton } from "../sobres-automaticos/fields";
import { assignEmail, reviewRequest, type Result } from "./actions";
import { PIN_HELP, PinSelect } from "./pin-select";

const card = "flex flex-col gap-2 rounded-lg border border-marca-noche/15 bg-white p-4";

export function PendingList({ data }: { data: Overview }) {
  const total = data.requests.length + data.unverified.length + data.without_tier.length;
  return (
    <section aria-label="Por resolver" className="flex flex-col gap-3">
      <h2 className="text-lg">Por resolver ({total})</h2>
      {total === 0 && <p className="text-sm text-marca-noche/70">No hay nada por resolver.</p>}

      {data.requests.map((r) => (
        <Request key={r.id} request={r} />
      ))}

      {data.unverified.map((u) => (
        <div key={u.user_id} className={card}>
          <p className="text-sm font-bold">
            {u.player} <span className="font-normal text-marca-noche/60">({u.code})</span>
          </p>
          <p className="text-sm">{adminReason("marcado_sin_verificar")}.</p>
          <p className="break-all text-xs text-marca-noche/60">
            Correo de la cuenta: {u.account_email}. Su correo no está en el CSV; no se le ha quitado nada. Ponle el nivel en
            «Buscar jugador».
          </p>
        </div>
      ))}

      {data.without_tier.map((m) => (
        <div key={m.email} className={card}>
          <p className="text-sm font-bold">{m.name ?? "Sin nombre"}</p>
          <p className="text-sm">{adminReason(m.reason)}.</p>
          <p className="break-all text-xs text-marca-noche/60">
            En el CSV: {m.email} · nivel «{m.patreon_tier ?? "vacío"}» · {m.amount ?? "sin monto"}
            {m.discord ? ` · Discord: ${m.discord}` : ""}. Todavía ninguna cuenta lo reclama.
          </p>
        </div>
      ))}
    </section>
  );
}

function Request({ request: r }: { request: OverviewRequest }) {
  const router = useRouter();
  const [mode, setMode] = useState<"approve" | "reject" | null>(null);
  const [tier, setTier] = useState<string>(r.csv?.tier ?? "");
  const [email, setEmail] = useState(r.claimed_email ?? "");
  const [name, setName] = useState(r.csv?.name ?? r.claimed_name ?? "");
  const [note, setNote] = useState("");
  const [pin, setPin] = useState(false);
  const [confirm, setConfirm] = useState<{ message: string; run: () => Promise<Result> } | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();
  // Con otra cuenta de por medio, lo que resuelve es asignar el correo.
  const disputed = r.others.length > 0;

  const run = (action: () => Promise<Result>) => {
    setError(null);
    startTransition(async () => {
      const result = await action();
      if (!result.ok) return setError(result.error);
      setMode(null);
      router.refresh();
    });
  };

  const askAssign = () => {
    if (!r.claimed_email) return;
    if (!tier) return setError("Elige el nivel de Patreon.");
    const losers = r.others.map((o) => `${o.name} (${o.code})`).join(", ");
    setConfirm({
      message: `El correo ${r.claimed_email} queda en la cuenta de ${r.player}. ${losers} pierde el nivel y TODAS las medallas de Patreon. Queda registrado y el correo bloqueado.`,
      run: () => assignEmail(r.claimed_email as string, r.user_id, tier, note, pin),
    });
  };

  const approve = () => {
    const action = () => reviewRequest(r.id, true, tier, email, name, note, pin);
    if (!tier) return setError("Elige el nivel de Patreon.");
    if (email.trim() === "" && !pin) {
      setConfirm({
        message: "Vas a aprobar sin correo de Patreon. La siguiente importación del CSV le quitará el nivel porque no habrá con qué emparejarlo.",
        run: action,
      });
    } else run(action);
  };

  const tierSelect = (
    <select value={tier} onChange={(e) => setTier(e.target.value)} className={fieldInputClass} aria-label="Nivel">
      <option value="">Elige un nivel</option>
      {PATRON_TIERS.map((t) => (
        <option key={t} value={t}>
          {TIER_LABELS[t]}
        </option>
      ))}
    </select>
  );

  return (
    <div className={`${card} ${r.status === "conflict" ? "border-marca-rojo" : ""}`}>
      <div className="flex flex-wrap items-center gap-2">
        <p className="text-sm font-bold">
          {r.player} <span className="font-normal text-marca-noche/60">({r.code})</span>
        </p>
        {r.status === "conflict" && (
          <span className="rounded bg-marca-rojo px-2 py-0.5 text-xs font-bold uppercase text-marca-claro">Conflicto</span>
        )}
      </div>
      <p className="text-sm">{adminReason(r.reason)}.</p>
      <dl className="grid gap-x-4 gap-y-1 text-xs text-marca-noche/70 sm:grid-cols-2">
        <div className="break-all">
          <dt className="inline font-semibold">Escribió: </dt>
          <dd className="inline">
            {r.claimed_name ?? "sin nombre"} · {r.claimed_email ?? "sin correo"}
          </dd>
        </div>
        <div className="break-all">
          <dt className="inline font-semibold">Correo de la cuenta: </dt>
          <dd className="inline">{r.account_email}</dd>
        </div>
        <div className="break-all">
          <dt className="inline font-semibold">En el CSV: </dt>
          <dd className="inline">
            {r.csv
              ? `${r.csv.name ?? "sin nombre"} · «${r.csv.patreon_tier ?? "sin nivel"}» (${tierLabel(r.csv.tier)}) · Discord: ${r.csv.discord ?? "no tiene"}`
              : "no aparece"}
          </dd>
        </div>
        {disputed && (
          <div>
            <dt className="inline font-semibold">También lo tiene o lo reclama: </dt>
            <dd className="inline">{r.others.map((o) => `${o.name} (${o.code})`).join(", ")}</dd>
          </div>
        )}
      </dl>

      {mode === "approve" && (
        <div className="grid gap-2 sm:grid-cols-3">
          {tierSelect}
          <input value={email} onChange={(e) => setEmail(e.target.value)} placeholder="Correo de Patreon" aria-label="Correo de Patreon" className={fieldInputClass} />
          <input value={name} onChange={(e) => setName(e.target.value)} placeholder="Nombre en Patreon" aria-label="Nombre en Patreon" className={fieldInputClass} />
        </div>
      )}
      {(mode === "approve" || (disputed && r.claimed_email)) && (
        <div className="flex flex-wrap items-center gap-2">
          <div className="w-44">
            <PinSelect pin={pin} onChange={setPin} />
          </div>
          <p className="max-w-xl text-xs text-marca-noche/60">{PIN_HELP}</p>
        </div>
      )}
      {mode && (
        <input value={note} onChange={(e) => setNote(e.target.value)} maxLength={300} placeholder="Nota (opcional, solo la ven los admins)" aria-label="Nota" className={fieldInputClass} />
      )}

      <div className="flex flex-wrap items-center gap-2">
        {disputed && r.claimed_email && (
          <>
            {mode !== "approve" && <div className="w-40">{tierSelect}</div>}
            <button type="button" onClick={askAssign} disabled={pending} className={primaryButton}>
              Asignar el correo a esta cuenta
            </button>
          </>
        )}
        {!disputed && (
          <button type="button" onClick={() => (mode === "approve" ? approve() : setMode("approve"))} disabled={pending} className={primaryButton}>
            {mode === "approve" ? "Confirmar aprobación" : "Aprobar"}
          </button>
        )}
        <button
          type="button"
          onClick={() => (mode === "reject" ? run(() => reviewRequest(r.id, false, "", "", "", note, false)) : setMode("reject"))}
          disabled={pending}
          className={dangerButton}
        >
          {mode === "reject" ? "Confirmar rechazo" : "Rechazar"}
        </button>
        {mode && (
          <button type="button" onClick={() => setMode(null)} disabled={pending} className={secondaryButton}>
            Cancelar
          </button>
        )}
      </div>
      <ErrorMessage message={error} />
      {confirm && (
        <ConfirmDialog
          message={confirm.message}
          confirmLabel="Sí, hacerlo"
          destructive
          onConfirm={() => {
            setConfirm(null);
            run(confirm.run);
          }}
          onCancel={() => setConfirm(null)}
        />
      )}
    </div>
  );
}
