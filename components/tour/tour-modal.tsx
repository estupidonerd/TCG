"use client";

import { useEffect, useState, type CSSProperties } from "react";
import { createPortal } from "react-dom";
import { motion } from "framer-motion";
import { usePrefersReducedMotion } from "@/lib/hooks/use-prefers-reduced-motion";
import { TOUR_BUTTONS as B, TOUR_STEPS } from "@/lib/tour/texts";

// Mismo patrón que las demás ventanas: portal a document.body y estilos en línea con colores de VALOR SIMPLE, por los
// problemas de Safari (ver components/ui/confirm-dialog.tsx). Claro y oscuro.
const quiet: CSSProperties = {
  background: "transparent",
  border: "none",
  padding: "10px 12px",
  fontSize: "14px",
  fontWeight: 600,
  color: "var(--form-muted)",
  cursor: "pointer",
};

export function TourModal({ onClose }: { onClose: () => void }) {
  const [step, setStep] = useState(0);
  const reducedMotion = usePrefersReducedMotion();
  const current = TOUR_STEPS[step];
  const last = step === TOUR_STEPS.length - 1;

  // La pantalla de atrás no se desplaza mientras está abierto, y Esc es «Saltar».
  useEffect(() => {
    const previous = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    return () => {
      document.body.style.overflow = previous;
    };
  }, []);
  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      if (event.key === "Escape") onClose();
    };
    document.addEventListener("keydown", onKey);
    return () => document.removeEventListener("keydown", onKey);
  }, [onClose]);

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
    >
      <div
        role="dialog"
        aria-modal="true"
        aria-labelledby="tour-title"
        data-tour=""
        style={{
          width: "100%",
          maxWidth: "384px",
          maxHeight: "100%",
          overflowY: "auto",
          borderRadius: "16px",
          backgroundColor: "var(--surface-raised)",
          border: "1px solid var(--dialog-line)",
          padding: "16px 24px 20px",
          boxShadow: "0 20px 25px rgba(0, 0, 0, 0.25)",
        }}
      >
        <div style={{ display: "flex", justifyContent: "flex-end" }}>
          <button type="button" onClick={onClose} style={{ ...quiet, padding: "6px 0" }}>
            {B.skip}
          </button>
        </div>

        {/* Alto mínimo: los botones no saltan de sitio al cambiar de pantalla. */}
        <motion.div
          key={step}
          initial={reducedMotion ? false : { opacity: 0, x: 16 }}
          animate={{ opacity: 1, x: 0 }}
          transition={{ duration: 0.25, ease: "easeOut" }}
          aria-live="polite"
          style={{ textAlign: "center", minHeight: "210px", display: "flex", flexDirection: "column", alignItems: "center", justifyContent: "center" }}
        >
          <span style={{ fontSize: "48px" }} aria-hidden="true">
            {current.emoji}
          </span>
          <h2 id="tour-title" style={{ margin: "12px 0 0", fontSize: "20px", color: "var(--fg)" }}>
            {current.title}
          </h2>
          <p style={{ margin: "8px 0 0", fontSize: "15px", lineHeight: 1.6, color: "var(--fg)" }}>{current.text}</p>
        </motion.div>

        <div role="img" aria-label={B.step(step + 1, TOUR_STEPS.length)} style={{ marginTop: "16px", display: "flex", justifyContent: "center", gap: "8px" }}>
          {TOUR_STEPS.map((s, i) => (
            <span
              key={s.title}
              style={{ width: "8px", height: "8px", borderRadius: "999px", background: i === step ? "var(--accent)" : "var(--form-border)" }}
            />
          ))}
        </div>

        <div style={{ marginTop: "16px", display: "flex", alignItems: "center", justifyContent: "space-between", gap: "12px" }}>
          <button type="button" onClick={() => setStep((s) => s - 1)} style={{ ...quiet, visibility: step === 0 ? "hidden" : "visible" }}>
            {B.back}
          </button>
          <button
            type="button"
            autoFocus
            onClick={() => (last ? onClose() : setStep((s) => s + 1))}
            style={{
              background: "var(--accent-solid)",
              border: "none",
              borderRadius: "999px",
              padding: "10px 28px",
              fontSize: "14px",
              fontWeight: 700,
              color: "var(--on-primary)",
              cursor: "pointer",
            }}
          >
            {last ? B.finish : B.next}
          </button>
        </div>
      </div>
    </div>,
    document.body,
  );
}
