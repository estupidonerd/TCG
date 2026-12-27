"use client";

import { useState, type FormEvent } from "react";
import Link from "next/link";
import { PATHS } from "@/lib/nav/routes";
import { createClient } from "@/lib/supabase/client";
import type { PatronStatus } from "@/lib/patreon/shared";
import { PATREON_TEXTS, buttonLabel, longDay } from "@/lib/patreon/texts";
import { Actions, PatreonWindow, WriteToUs, inputStyle, mutedStyle, primaryStyle, quietStyle, textStyle } from "./patreon-window";

const T = PATREON_TEXTS;

// El mismo aspecto que el botón externo de la Tienda; en espera se ve gris.
const BASE =
  "inline-flex min-h-11 max-w-full touch-manipulation items-center justify-center gap-2 rounded-xl border-2 bg-surface px-4 py-1.5 text-sm font-bold transition-colors focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary sm:px-5 sm:text-base";
const ACTIVE = "border-accent text-accent hover:border-primary hover:text-primary";
const WAITING = "border-line-strong text-muted";

function CheckIcon() {
  return (
    <svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" strokeWidth="3" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" className="shrink-0">
      <path d="M5 12.5 10 17.5 19 7" />
    </svg>
  );
}

export function PatreonButton({ initial }: { initial: PatronStatus }) {
  const [status, setStatus] = useState(initial);
  const [open, setOpen] = useState(false);
  const waiting = status.state === "pending" || status.state === "review" || status.state === "conflict";

  return (
    <>
      <button type="button" onClick={() => setOpen(true)} className={`${BASE} ${waiting ? WAITING : ACTIVE}`}>
        <span className="min-w-0 truncate">{buttonLabel(status.state)}</span>
        {status.state === "patron" && <CheckIcon />}
      </button>
      {open && <Window status={status} onStatus={setStatus} onClose={() => setOpen(false)} />}
    </>
  );
}

function Window({ status, onStatus, onClose }: { status: PatronStatus; onStatus: (s: PatronStatus) => void; onClose: () => void }) {
  // Recién verificado en esta ventana: el título cambia a «Listo».
  const [justDone, setJustDone] = useState(false);
  const [fixing, setFixing] = useState(false);
  const saved = (next: PatronStatus) => {
    onStatus(next);
    setFixing(false);
    if (next.state === "patron") setJustDone(true);
  };
  const close = (
    <button type="button" onClick={onClose} style={quietStyle}>
      {T.close}
    </button>
  );

  if (status.state === "patron") {
    return (
      <PatreonWindow title={justDone ? T.patron.done : T.patron.title} onClose={onClose}>
        {status.tier && <p style={textStyle}>{T.patron.level(status.tier)}</p>}
        {status.next_pack_day && <p style={textStyle}>{T.patron.next(longDay(status.next_pack_day))}</p>}
        {status.stored > 0 && (
          <p style={textStyle}>
            {T.patron.stored(status.stored)}{" "}
            <Link href={PATHS.sobres} style={{ color: "var(--accent)", textDecoration: "underline" }}>
              {T.patron.open}
            </Link>
          </p>
        )}
        <Actions>
          <button type="button" onClick={onClose} style={primaryStyle}>
            {T.close}
          </button>
        </Actions>
      </PatreonWindow>
    );
  }

  if (status.state === "pending" && !fixing) {
    return (
      <PatreonWindow title={T.pending.title} onClose={onClose}>
        <p style={textStyle}>{T.pending.body}</p>
        <p style={mutedStyle}>
          {status.name} · {status.email}
        </p>
        <WriteToUs url={status.url} message={status.message} />
        <p style={mutedStyle}>{status.corrections_left > 0 ? T.pending.left(status.corrections_left) : T.pending.none}</p>
        <Actions>
          {close}
          {status.corrections_left > 0 && (
            <button type="button" onClick={() => setFixing(true)} style={{ ...quietStyle, color: "var(--accent)" }}>
              {T.pending.fix}
            </button>
          )}
        </Actions>
      </PatreonWindow>
    );
  }

  if (status.state === "review" || status.state === "conflict") {
    const copy = status.state === "review" ? T.review : T.conflict;
    return (
      <PatreonWindow title={copy.title} onClose={onClose}>
        <p style={textStyle}>{copy.body}</p>
        <WriteToUs url={status.url} message={status.message} />
        <Actions>{close}</Actions>
      </PatreonWindow>
    );
  }

  // Sin solicitud, rechazada o corrigiendo la pendiente.
  if (status.state === "rejected" && status.retry_day) {
    return (
      <PatreonWindow title={T.form.title} onClose={onClose}>
        <p style={textStyle}>{T.form.retry(longDay(status.retry_day))}</p>
        <Actions>{close}</Actions>
      </PatreonWindow>
    );
  }
  return (
    <PatreonWindow title={T.form.title} onClose={onClose}>
      <Form status={status} onSaved={saved} onClose={onClose} />
    </PatreonWindow>
  );
}

function Form({ status, onSaved, onClose }: { status: PatronStatus; onSaved: (s: PatronStatus) => void; onClose: () => void }) {
  const [name, setName] = useState(status.name ?? "");
  // Tras un rechazo no se repite el correo rechazado: vuelve el de la cuenta.
  const [email, setEmail] = useState((status.state === "rejected" ? status.account_email : status.email) ?? "");
  const [sending, setSending] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const submit = async (event: FormEvent) => {
    event.preventDefault();
    setSending(true);
    setError(null);
    try {
      const { data, error: rpcError } = await createClient().rpc("request_patron_check", { p_name: name, p_email: email });
      // P0001: un aviso escrito para el jugador.
      if (rpcError) return setError(rpcError.code === "P0001" ? rpcError.message : T.form.failed);
      onSaved(data as PatronStatus);
    } catch {
      setError(T.form.failed);
    } finally {
      setSending(false);
    }
  };

  return (
    <form onSubmit={submit}>
      {status.state === "rejected" && <p style={{ ...textStyle, color: "var(--primary)" }}>{T.form.rejected}</p>}
      <p style={textStyle}>{T.form.intro}</p>
      <label style={{ ...textStyle, display: "block", fontWeight: 600 }}>
        {T.form.name}
        <input value={name} onChange={(e) => setName(e.target.value)} required maxLength={80} autoComplete="name" style={inputStyle} />
      </label>
      <label style={{ ...textStyle, display: "block", fontWeight: 600 }}>
        {T.form.email}
        <input type="email" value={email} onChange={(e) => setEmail(e.target.value)} required maxLength={254} autoComplete="email" style={inputStyle} />
      </label>
      <p style={mutedStyle}>{T.form.emailHint}</p>
      <p style={{ ...textStyle, borderLeft: "4px solid var(--primary)", paddingLeft: "10px" }}>{T.form.honor}</p>
      {error && (
        <p role="alert" style={{ ...mutedStyle, fontSize: "13px", color: "var(--primary)" }}>
          {error}
        </p>
      )}
      <Actions>
        <button type="button" onClick={onClose} style={quietStyle}>
          {T.close}
        </button>
        <button type="submit" disabled={sending} style={{ ...primaryStyle, opacity: sending ? 0.6 : 1 }}>
          {sending ? T.form.sending : T.form.submit}
        </button>
      </Actions>
    </form>
  );
}
