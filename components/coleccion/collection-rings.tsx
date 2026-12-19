"use client";

import { motion } from "framer-motion";
import { usePrefersReducedMotion } from "@/lib/hooks/use-prefers-reduced-motion";
import {
  ringAriaLabel,
  ringFraction,
  ringIsComplete,
  ringLabel,
  type CollectionRing,
} from "@/lib/collection/progress";

// Anillos de progreso de la Colección (2.19): una fila deslizable con un anillo por expansión. Dentro, «tengo/total»;
// debajo, el nombre. Tocar un anillo filtra la Colección por esa expansión; tocarlo de nuevo quita el filtro.
// Los números los calcula la base (player_collection_progress): aquí solo se dibujan.
const SIZE = 72; // 72 px: por encima del mínimo de 64 px
const STROKE = 7;
const RADIUS = (SIZE - STROKE) / 2;
const CIRCUMFERENCE = 2 * Math.PI * RADIUS;

function Ring({
  ring,
  active,
  onToggle,
  reducedMotion,
}: {
  ring: CollectionRing;
  active: boolean;
  onToggle: () => void;
  reducedMotion: boolean;
}) {
  const complete = ringIsComplete(ring);
  const offset = CIRCUMFERENCE * (1 - ringFraction(ring.have, ring.total));
  return (
    <li className="relative flex w-24 shrink-0 snap-start flex-col items-center gap-1.5 rounded-2xl px-1 py-1.5">
      {/* El anillo es la barra de progreso; el botón de encima (invisible) hace el filtro. */}
      <div
        role="progressbar"
        aria-label={ringAriaLabel(ring)}
        aria-valuemin={0}
        aria-valuenow={Math.min(ring.have, ring.total)}
        aria-valuemax={ring.total}
        className={`relative ${complete && !reducedMotion ? "animate-ring-glow-once" : ""}`}
        style={{ width: SIZE, height: SIZE }}
      >
        <svg width={SIZE} height={SIZE} viewBox={`0 0 ${SIZE} ${SIZE}`} aria-hidden="true" className="-rotate-90">
          <circle cx={SIZE / 2} cy={SIZE / 2} r={RADIUS} fill="none" strokeWidth={STROKE} className="stroke-line-strong" />
          <motion.circle
            cx={SIZE / 2}
            cy={SIZE / 2}
            r={RADIUS}
            fill="none"
            strokeWidth={STROKE}
            strokeLinecap="round"
            strokeDasharray={CIRCUMFERENCE}
            className={complete ? "stroke-highlight" : "stroke-accent"}
            initial={{ strokeDashoffset: reducedMotion ? offset : CIRCUMFERENCE }}
            animate={{ strokeDashoffset: offset }}
            transition={reducedMotion ? { duration: 0 } : { duration: 0.9, ease: "easeOut" }}
          />
        </svg>
        <span
          aria-hidden="true"
          className="absolute inset-0 flex items-center justify-center text-sm font-black leading-none text-fg"
        >
          {ringLabel(ring)}
        </span>
      </div>
      <span aria-hidden="true" className="line-clamp-2 break-words text-center text-xs font-semibold leading-tight text-fg">
        {ring.name}
      </span>
      <button
        type="button"
        onClick={onToggle}
        aria-pressed={active}
        aria-label={`Filtrar por ${ring.name}`}
        className={`absolute inset-0 touch-manipulation rounded-2xl border-2 transition-colors focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent ${
          active ? "border-accent bg-accent/10" : "border-transparent hover:border-line-strong"
        }`}
      />
    </li>
  );
}

export function CollectionRings({
  rings,
  activeSetId,
  onToggle,
}: {
  rings: CollectionRing[];
  activeSetId: string;
  onToggle: (setId: string) => void;
}) {
  const reducedMotion = usePrefersReducedMotion();
  if (rings.length === 0) return null;
  return (
    <ul
      aria-label="Tu progreso por expansión"
      className="mat-unbleed -mx-4 flex snap-x gap-2 overflow-x-auto px-4 pb-2 sm:mx-0 sm:flex-wrap sm:overflow-visible sm:px-0"
    >
      {rings.map((ring) => (
        <Ring
          key={ring.set_id}
          ring={ring}
          active={activeSetId === ring.set_id}
          onToggle={() => onToggle(ring.set_id)}
          reducedMotion={reducedMotion}
        />
      ))}
    </ul>
  );
}
