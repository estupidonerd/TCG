"use client";

import Image from "next/image";
import { useEffect, useState } from "react";
import { createPortal } from "react-dom";
import { CARDS_PRIZE_TEXT, finalBandText, winnerCardNote, winnerHeadline } from "@/lib/seasons/format";
import type { NextSeason, PreviousSeason, SeasonWinner } from "@/lib/seasons/types";
import { CoinAmount } from "@/components/coins/coin-amount";
import { WinnersList } from "./season-winners";

const TITLES = ["Final de temporada", "Los ganadores", "Lo que viene"];

// La ventana emergente de fin de temporada, una sola vez por jugador, de tres pantallas: 1) «Final de temporada»
// con su total y su franja finales; 2) los ganadores (con borde dorado si el jugador es uno); 3) los datos de la
// temporada siguiente (nombre, portada, el premio o el cofre de adorno, y el premio de cartas). Se puede avanzar, volver y cerrar en cualquier
// pantalla; al cerrarla se avisa a la base (la acción la hace quien la monta). Los estilos van en línea (el mismo
// motivo que en los diálogos de confirmación: navegadores viejos).
export function SeasonEndWindow({
  previous,
  next,
  winners,
  onClose,
}: {
  previous: PreviousSeason;
  next: NextSeason | null;
  winners: SeasonWinner[];
  onClose: () => void;
}) {
  const [step, setStep] = useState(0);
  const headline = winnerHeadline(previous.my_awards);
  const cardNote = winnerCardNote(previous.my_awards);
  const last = TITLES.length - 1;

  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      if (event.key === "Escape") onClose();
    };
    document.addEventListener("keydown", onKey);
    return () => document.removeEventListener("keydown", onKey);
  }, [onClose]);

  const button = {
    minHeight: "44px",
    borderRadius: "12px",
    padding: "0 16px",
    fontWeight: 700,
    fontSize: "14px",
    cursor: "pointer",
    border: "2px solid var(--fg)",
    backgroundColor: "var(--surface-raised)",
    color: "var(--fg)",
  } as const;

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
        backgroundColor: "rgba(0, 0, 33, 0.7)",
      }}
    >
      <div
        role="dialog"
        aria-modal="true"
        aria-label={TITLES[step]}
        style={{
          width: "100%",
          maxWidth: "420px",
          maxHeight: "90vh",
          overflowY: "auto",
          borderRadius: "16px",
          backgroundColor: "var(--surface-raised)",
          color: "var(--fg)",
          padding: "24px",
          boxShadow: "0 20px 25px rgba(0, 0, 0, 0.3)",
          display: "flex",
          flexDirection: "column",
          gap: "16px",
        }}
      >
        <div style={{ display: "flex", alignItems: "center", justifyContent: "space-between", gap: "12px" }}>
          <p style={{ margin: 0, fontSize: "12px", fontWeight: 700, letterSpacing: "0.1em", textTransform: "uppercase" }}>
            {step + 1} de {TITLES.length}
          </p>
          <button type="button" onClick={onClose} aria-label="Cerrar" style={{ ...button, minWidth: "44px", padding: 0, fontSize: "20px" }}>
            ×
          </button>
        </div>

        <h2 style={{ margin: 0, fontSize: "22px", lineHeight: 1.15, color: "var(--primary)" }}>{TITLES[step]}</h2>

        {step === 0 && (
          <div style={{ display: "flex", flexDirection: "column", gap: "10px", textAlign: "center" }}>
            <p style={{ margin: 0, fontSize: "14px" }}>{previous.name}</p>
            <p style={{ margin: 0, fontSize: "40px", fontWeight: 900, lineHeight: 1 }}>
              <CoinAmount amount={previous.my_final.total} />
            </p>
            <p style={{ margin: 0, fontSize: "14px" }}>Tu total final</p>
            <p style={{ margin: 0, fontSize: "16px", fontWeight: 700 }}>{finalBandText(previous.my_final.band)}</p>
          </div>
        )}

        {step === 1 && (
          <div style={{ display: "flex", flexDirection: "column", gap: "10px" }}>
            {headline && <p style={{ margin: 0, fontWeight: 900, textTransform: "uppercase" }}>{headline}</p>}
            {cardNote && <p style={{ margin: 0, fontSize: "14px" }}>{cardNote}</p>}
            <WinnersList winners={winners} mine={headline !== null} empty="Esta temporada no tuvo ganadores." />
          </div>
        )}

        {step === 2 && (
          <div style={{ display: "flex", flexDirection: "column", gap: "10px", alignItems: "center", textAlign: "center" }}>
            {next ? (
              <>
                {next.cover_url && (
                  <div style={{ position: "relative", width: "100%", height: "120px", borderRadius: "12px", overflow: "hidden" }}>
                    <Image src={next.cover_url} alt="" fill sizes="380px" style={{ objectFit: "cover" }} draggable={false} />
                  </div>
                )}
                <p style={{ margin: 0, fontSize: "20px", fontWeight: 900, textTransform: "uppercase" }}>{next.name}</p>
                {next.prize_configured ? (
                  <>
                    {next.prize_image_url && (
                      <div style={{ position: "relative", width: "100%", height: "140px" }}>
                        <Image src={next.prize_image_url} alt="" fill sizes="380px" style={{ objectFit: "contain" }} draggable={false} />
                      </div>
                    )}
                    <p style={{ margin: 0, fontSize: "14px", whiteSpace: "pre-line" }}>{next.prize_text}</p>
                  </>
                ) : next.chest_image_url ? (
                  <div style={{ position: "relative", width: "128px", height: "128px" }}>
                    <Image src={next.chest_image_url} alt="" fill sizes="128px" style={{ objectFit: "contain" }} draggable={false} />
                  </div>
                ) : (
                  <span aria-hidden="true" style={{ fontSize: "64px", lineHeight: 1 }}>
                    🎁
                  </span>
                )}
                {next.cards_prize && <p style={{ margin: 0, fontSize: "14px" }}>{CARDS_PRIZE_TEXT}</p>}
              </>
            ) : (
              <p style={{ margin: 0, fontSize: "14px" }}>Pronto anunciamos la próxima temporada.</p>
            )}
          </div>
        )}

        <div style={{ display: "flex", gap: "8px", justifyContent: "space-between", flexWrap: "wrap" }}>
          <button type="button" onClick={() => setStep((s) => Math.max(0, s - 1))} disabled={step === 0} style={{ ...button, opacity: step === 0 ? 0.4 : 1 }}>
            Atrás
          </button>
          {step < last ? (
            <button type="button" onClick={() => setStep((s) => s + 1)} autoFocus style={{ ...button, border: "2px solid var(--primary)", backgroundColor: "var(--primary)", color: "var(--on-primary)" }}>
              Siguiente
            </button>
          ) : (
            <button type="button" onClick={onClose} autoFocus style={{ ...button, border: "2px solid var(--primary)", backgroundColor: "var(--primary)", color: "var(--on-primary)" }}>
              Cerrar
            </button>
          )}
        </div>
      </div>
    </div>,
    document.body,
  );
}
