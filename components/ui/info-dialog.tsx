"use client";

import { useEffect, type ReactNode } from "react";
import { createPortal } from "react-dom";

// Un aviso con un solo botón («Entendido»): para explicar algo sin pedir una decisión. Mismo
// criterio que components/ui/confirm-dialog.tsx: todo en estilos en línea con tokens de valor
// simple (var(--...)) y un portal a document.body, para que se vea igual en un Safari viejo y no
// quede atrapado dentro de otro elemento. Se cierra con el botón, con Escape o tocando fuera.
export function InfoDialog({
  title,
  children,
  closeLabel = "Entendido",
  onClose,
}: {
  title: string;
  children: ReactNode;
  closeLabel?: string;
  onClose: () => void;
}) {
  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      if (event.key === "Escape") onClose();
    };
    document.addEventListener("keydown", onKey);
    return () => document.removeEventListener("keydown", onKey);
  }, [onClose]);

  return createPortal(
    <div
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
          borderRadius: "16px",
          backgroundColor: "var(--surface-raised)",
          border: "1px solid var(--dialog-line)",
          padding: "24px",
          boxShadow: "0 20px 25px rgba(0, 0, 0, 0.25)",
        }}
      >
        <h2 style={{ margin: 0, fontSize: "20px", lineHeight: 1.2, color: "var(--primary)" }}>{title}</h2>
        <div style={{ marginTop: "12px", fontSize: "14px", lineHeight: 1.6, color: "var(--fg)" }}>{children}</div>
        <div style={{ marginTop: "20px", display: "flex", justifyContent: "flex-end" }}>
          <button
            type="button"
            onClick={onClose}
            autoFocus
            style={{
              background: "var(--accent-solid)",
              border: "none",
              borderRadius: "999px",
              padding: "8px 20px",
              fontSize: "14px",
              fontWeight: 700,
              color: "var(--on-primary)",
              cursor: "pointer",
            }}
          >
            {closeLabel}
          </button>
        </div>
      </div>
    </div>,
    document.body,
  );
}
