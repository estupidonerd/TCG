"use client";

import type { ReactNode } from "react";
import { createPortal } from "react-dom";

// Reemplazo de window.confirm(): su apariencia la define el navegador/SO,
// así que no hay forma de unificar el look tocando el diálogo nativo.
//
// Después de dos vueltas de bugs específicos de un Safari puntual (el
// fondo no oscurecía, después el botón de confirmar no se veía, después
// la caja blanca entera no aparecía) se abandonó la idea de ir
// parcheando clase por clase: TODO acá abajo está en estilos inline
// explícitos, sin ninguna clase de Tailwind (ni siquiera bg-white),
// para sacar de la ecuación cualquier duda sobre cómo ese navegador
// resuelve custom properties, color-mix() o lo que sea.
//
// Causa que sospechamos (no quedó anotada la versión de ese Safari): Tailwind 4
// necesita Safari 16.4 o más nuevo (capas de CSS, color-mix(), @property). En
// un Safari anterior sus clases no se aplican, y eso explica las tres fallas.
// Por eso aquí los colores van en estilos en línea con var() de tokens de
// valor simple (var() existe en Safari desde 2016 y los tokens están fuera de
// las capas de Tailwind), nunca con color-mix. Sigue montado
// con un portal a document.body para no quedar atrapado dentro del
// position:fixed de otro modal.
// Colores: tokens de VALOR SIMPLE por var() (surface-raised, fg, accent,
// primary, on-primary), nunca los que se calculan con color-mix (muted, line,
// line-strong ni opacidades tipo fg/60). Los grises translúcidos
// rgba(0, 0, 33, …) y la sombra siguen escritos aquí a propósito: como token
// necesitarían color-mix. Ver la nota de Safari en components/ui/confirm-dialog.tsx.
const COLOR = {
  violeta: "var(--accent-solid)",
  rojo: "var(--primary)",
  noche: "var(--fg)",
};

export function ConfirmDialog({
  message,
  confirmLabel = "Confirmar",
  cancelLabel = "Cancelar",
  destructive = false,
  confirmDisabled = false,
  children,
  onConfirm,
  onCancel,
}: {
  message: string;
  confirmLabel?: string;
  cancelLabel?: string;
  destructive?: boolean;
  confirmDisabled?: boolean;
  // Detalle o campos debajo del mensaje; con ellos la caja puede desplazarse en pantallas bajas.
  children?: ReactNode;
  onConfirm: () => void;
  onCancel: () => void;
}) {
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
      onClick={onCancel}
    >
      <div
        role="alertdialog"
        aria-modal="true"
        onClick={(event) => event.stopPropagation()}
        style={{
          width: "100%",
          maxWidth: "384px",
          borderRadius: "16px",
          backgroundColor: "var(--surface-raised)",
          border: "1px solid var(--dialog-line)",
          padding: "24px",
          boxShadow: "0 20px 25px rgba(0, 0, 0, 0.25)",
          // Con un mensaje muy largo, la caja se desplaza y los botones siguen al alcance.
          maxHeight: "calc(100vh - 32px)",
          overflowY: "auto",
        }}
      >
        <p style={{ margin: 0, fontSize: "14px", lineHeight: 1.6, color: COLOR.noche, overflowWrap: "anywhere" }}>
          {message}
        </p>
        {children}
        <div style={{ marginTop: "20px", display: "flex", justifyContent: "flex-end", gap: "12px" }}>
          <button
            type="button"
            onClick={onCancel}
            style={{
              background: "transparent",
              border: "none",
              borderRadius: "999px",
              padding: "8px 16px",
              fontSize: "14px",
              fontWeight: 600,
              color: "var(--fg-60)",
              cursor: "pointer",
            }}
          >
            {cancelLabel}
          </button>
          <button
            type="button"
            onClick={onConfirm}
            disabled={confirmDisabled}
            style={{
              opacity: confirmDisabled ? 0.5 : 1,
              background: destructive ? COLOR.rojo : COLOR.violeta,
              border: "none",
              borderRadius: "999px",
              padding: "8px 20px",
              fontSize: "14px",
              fontWeight: 700,
              color: "var(--on-primary)",
              cursor: confirmDisabled ? "not-allowed" : "pointer",
            }}
          >
            {confirmLabel}
          </button>
        </div>
      </div>
    </div>,
    document.body,
  );
}
