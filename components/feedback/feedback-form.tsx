"use client";

import { useState, type CSSProperties, type FormEvent } from "react";
import { describeDevice } from "@/lib/feedback/device";
import { HELP_TEXTS } from "@/lib/help/texts";
import { createClient } from "@/lib/supabase/client";
import { FEEDBACK_TYPE_LABELS } from "@/lib/supabase/types";
import type { FeedbackType } from "@/lib/supabase/types";

const TYPES: FeedbackType[] = ["falla", "sugerencia", "otro"];
const T = HELP_TEXTS.form;

// El mismo formulario en /ayuda y en la ventana del botón flotante. Estilos en línea con colores de VALOR SIMPLE (los
// --form-* son rgba escritos, sin color-mix): así no se repiten los problemas de Safari en las ventanas (ver la nota de
// components/ui/confirm-dialog.tsx) y sirven en claro y en oscuro.
const button: CSSProperties = { borderRadius: "999px", padding: "10px 20px", fontSize: "14px", fontWeight: 700, cursor: "pointer", border: "none" };
const primary: CSSProperties = { ...button, background: "var(--accent-solid)", color: "var(--on-primary)" };
const quiet: CSSProperties = { ...button, background: "transparent", color: "var(--form-muted)", fontWeight: 600 };

// onClose: solo en la ventana. pagePath: la pantalla desde la que se envía (se lee al enviar).
export function FeedbackForm({ onClose }: { onClose?: () => void }) {
  const [type, setType] = useState<FeedbackType>("sugerencia");
  const [message, setMessage] = useState("");
  const [sending, setSending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [sent, setSent] = useState(false);

  const handleSubmit = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (message.trim().length === 0) {
      setError(T.empty);
      return;
    }
    setSending(true);
    setError(null);
    try {
      const { error: rpcError } = await createClient().rpc("send_feedback", {
        p_type: type,
        p_message: message,
        p_page_path: window.location.pathname,
        p_device_info: describeDevice(navigator.userAgent, navigator.maxTouchPoints),
      });
      if (rpcError) {
        // P0001: un aviso escrito para el jugador (el límite del día, por ejemplo).
        setError(rpcError.code === "P0001" ? rpcError.message : T.failed);
        return;
      }
      setSent(true);
      setMessage("");
    } catch {
      setError(T.failed);
    } finally {
      setSending(false);
    }
  };

  if (sent) {
    return (
      <div role="status">
        <p style={{ margin: 0, fontSize: "16px", fontWeight: 700, color: "var(--fg)" }}>{T.sentTitle}</p>
        <p style={{ marginTop: "8px", fontSize: "14px", lineHeight: 1.6, color: "var(--form-muted)" }}>{T.sentBody}</p>
        <div style={{ marginTop: "20px", display: "flex", justifyContent: "flex-end" }}>
          <button type="button" onClick={onClose ?? (() => setSent(false))} style={primary}>
            {onClose ? T.close : T.again}
          </button>
        </div>
      </div>
    );
  }

  return (
    <form onSubmit={handleSubmit}>
      <div role="group" aria-label={T.typeLabel} style={{ display: "flex", gap: "8px" }}>
        {TYPES.map((option) => {
          // «Falla» elegida va en rojo; las otras, en violeta.
          const chosen = option === "falla" ? "var(--primary)" : "var(--accent-solid)";
          return (
            <button
              key={option}
              type="button"
              aria-pressed={type === option}
              onClick={() => setType(option)}
              style={{
                flex: 1,
                borderRadius: "10px",
                border: `1px solid ${type === option ? chosen : "var(--form-border)"}`,
                background: type === option ? chosen : "transparent",
                color: type === option ? "var(--on-primary)" : "var(--fg)",
                padding: "10px 4px",
                fontSize: "13px",
                fontWeight: 600,
                cursor: "pointer",
              }}
            >
              {FEEDBACK_TYPE_LABELS[option]}
            </button>
          );
        })}
      </div>

      <textarea
        aria-label={T.messageLabel}
        value={message}
        onChange={(event) => setMessage(event.target.value)}
        placeholder={T.placeholder}
        rows={4}
        maxLength={1000}
        style={{
          marginTop: "16px",
          width: "100%",
          resize: "vertical",
          borderRadius: "10px",
          border: "1px solid var(--form-border)",
          background: "var(--surface-raised)",
          padding: "10px 12px",
          // 16px: con menos, Safari en iPhone acerca la pantalla al tocar el campo.
          fontSize: "16px",
          fontFamily: "inherit",
          color: "var(--fg)",
          boxSizing: "border-box",
        }}
      />
      <p style={{ marginTop: "4px", fontSize: "12px", lineHeight: 1.5, color: "var(--form-muted)" }}>{T.notice}</p>

      {error && (
        <p role="alert" style={{ marginTop: "8px", fontSize: "13px", color: "var(--primary)" }}>
          {error}
        </p>
      )}

      <div style={{ marginTop: "16px", display: "flex", justifyContent: "flex-end", gap: "12px" }}>
        {onClose && (
          <button type="button" onClick={onClose} style={quiet}>
            {T.cancel}
          </button>
        )}
        <button type="submit" disabled={sending} style={{ ...primary, opacity: sending ? 0.6 : 1 }}>
          {sending ? T.sending : T.send}
        </button>
      </div>
    </form>
  );
}
