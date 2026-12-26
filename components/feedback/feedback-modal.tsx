"use client";

import { createPortal } from "react-dom";
import { HELP_TEXTS } from "@/lib/help/texts";
import { FeedbackForm } from "./feedback-form";

// La ventana del botón flotante «Enviar feedback», con o sin sesión. Mismo patrón que ConfirmDialog: portal a
// document.body y estilos en línea (sin clases de Tailwind) para no repetir los problemas puntuales de Safari que ya se
// pisaron con otros modales de la app.
export function FeedbackModal({ onClose }: { onClose: () => void }) {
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
        aria-label={HELP_TEXTS.form.modalTitle}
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
        }}
      >
        <p style={{ margin: "0 0 16px", fontSize: "16px", fontWeight: 700, color: "var(--fg)" }}>{HELP_TEXTS.form.modalTitle}</p>
        <FeedbackForm onClose={onClose} />
      </div>
    </div>,
    document.body,
  );
}
