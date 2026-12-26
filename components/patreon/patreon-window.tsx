"use client";

import { useState, type CSSProperties, type ReactNode } from "react";
import { createClient } from "@/lib/supabase/client";
import { createPortal } from "react-dom";
import { PATREON_TEXTS } from "@/lib/patreon/texts";

const T = PATREON_TEXTS;

// Las ventanas de Patreon. Mismo patrón que FeedbackModal: portal a document.body y estilos en línea con colores de
// VALOR SIMPLE, para no repetir los problemas de Safari (ver components/ui/confirm-dialog.tsx). Claro y oscuro.
const button: CSSProperties = { borderRadius: "999px", padding: "10px 20px", fontSize: "14px", fontWeight: 700, cursor: "pointer", border: "none" };
export const primaryStyle: CSSProperties = { ...button, background: "var(--accent-solid)", color: "var(--on-primary)" };
export const quietStyle: CSSProperties = { ...button, background: "transparent", color: "var(--form-muted)", fontWeight: 600 };
export const textStyle: CSSProperties = { margin: "8px 0 0", fontSize: "14px", lineHeight: 1.6, color: "var(--fg)" };
export const mutedStyle: CSSProperties = { margin: "8px 0 0", fontSize: "12px", lineHeight: 1.5, color: "var(--form-muted)" };
export const inputStyle: CSSProperties = {
  marginTop: "4px",
  width: "100%",
  borderRadius: "10px",
  border: "1px solid var(--form-border)",
  background: "var(--surface-raised)",
  padding: "10px 12px",
  // 16px: con menos, Safari en iPhone acerca la pantalla al tocar el campo.
  fontSize: "16px",
  fontFamily: "inherit",
  fontWeight: 400,
  color: "var(--fg)",
  boxSizing: "border-box",
};

export function PatreonWindow({ title, onClose, children }: { title: string; onClose: () => void; children: ReactNode }) {
  return createPortal(
    <div
      data-no-mat
      style={{
        position: "fixed",
        top: 0,
        right: 0,
        bottom: 0,
        left: 0,
        zIndex: 999999,
        display: "flex",
        alignItems: "center",
        justifyContent: "center",
        padding: "16px",
        backgroundColor: "rgba(0, 0, 33, 0.6)",
      }}
      onClick={onClose}
    >
      <div
        role="dialog"
        aria-modal="true"
        aria-label={title}
        onClick={(event) => event.stopPropagation()}
        style={{
          width: "100%",
          maxWidth: "384px",
          maxHeight: "100%",
          overflowY: "auto",
          borderRadius: "16px",
          backgroundColor: "var(--surface-raised)",
          border: "1px solid var(--dialog-line)",
          padding: "24px",
          boxShadow: "0 20px 25px rgba(0, 0, 0, 0.25)",
          textAlign: "left",
        }}
      >
        <p style={{ margin: 0, fontSize: "18px", fontWeight: 700, color: "var(--fg)" }}>{title}</p>
        {children}
      </div>
    </div>,
    document.body,
  );
}

export function Actions({ children }: { children: ReactNode }) {
  return <div style={{ marginTop: "20px", display: "flex", flexWrap: "wrap", justifyContent: "flex-end", gap: "12px" }}>{children}</div>;
}

// Abre el enlace de mensajes de Patreon en otra pestaña y de paso copia el mensaje. Es un enlace de verdad (no
// window.open), así ningún navegador lo bloquea; si no se puede copiar, el mensaje queda a la vista.
export function WriteToUs({ url, message }: { url: string | null; message: string }) {
  const [result, setResult] = useState<"copied" | "manual" | null>(null);
  const [email, setEmail] = useState<string | null>(null);

  const copy = () => {
    // El correo de contacto (el mismo de Ayuda). Si no se puede leer o no hay, esa línea no sale.
    void createClient()
      .from("game_settings")
      .select("contact_email")
      .eq("id", true)
      .maybeSingle()
      .then(({ data }) => setEmail((data as { contact_email: string | null } | null)?.contact_email ?? null));
    if (!navigator.clipboard) return setResult("manual");
    navigator.clipboard.writeText(message).then(
      () => setResult("copied"),
      () => setResult("manual"),
    );
  };

  if (!url) return null;
  return (
    <div style={{ marginTop: "16px" }}>
      <a href={url} target="_blank" rel="noopener noreferrer" onClick={copy} style={{ ...primaryStyle, display: "inline-block", textDecoration: "none" }}>
        {T.write.button}
        <span className="sr-only">{T.write.newTab}</span>
      </a>
      {result === "copied" && (
        <p role="status" style={mutedStyle}>
          {T.write.copied}
        </p>
      )}
      {result === "manual" && (
        <label style={{ ...mutedStyle, display: "block" }}>
          {T.write.manual}
          <textarea readOnly value={message} rows={4} onFocus={(e) => e.currentTarget.select()} style={inputStyle} />
        </label>
      )}
      {result && email && (
        <p style={mutedStyle}>
          {T.write.otherwise}{" "}
          <a href={`mailto:${email}`} style={{ color: "var(--accent)", textDecoration: "underline", wordBreak: "break-all" }}>
            {email}
          </a>
          .
        </p>
      )}
    </div>
  );
}
