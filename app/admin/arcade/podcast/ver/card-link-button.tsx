"use client";

import { useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { linkEpisodeCard, unlinkEpisodeCard } from "../actions";

// «Vincular» (solo si hay UNA carta con ese nombre) o «Quitar vínculo».
export function CardLinkButton({ episodeId, mode }: { episodeId: string; mode: "link" | "unlink" }) {
  const router = useRouter();
  const [error, setError] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();

  const run = () => {
    setError(null);
    startTransition(async () => {
      try {
        const result = mode === "link" ? await linkEpisodeCard(episodeId) : await unlinkEpisodeCard(episodeId);
        if (!result.ok) {
          setError(result.error);
          return;
        }
        router.refresh();
      } catch {
        setError("No se pudo completar. Intenta de nuevo.");
      }
    });
  };

  return (
    <span className="flex flex-col items-start gap-1">
      <button
        type="button"
        onClick={run}
        disabled={pending}
        className="min-h-9 rounded border border-line-strong bg-surface px-3 text-xs font-semibold text-fg transition-colors hover:border-accent hover:text-accent disabled:opacity-60"
      >
        {pending ? "Guardando…" : mode === "link" ? "Vincular" : "Quitar vínculo"}
      </button>
      {error && (
        <span role="alert" className="text-xs text-danger">
          {error}
        </span>
      )}
    </span>
  );
}
