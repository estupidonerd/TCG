"use client";

import { useState } from "react";
import { MedalIconOrGeneric } from "@/components/medals/medal-icon";
import { useMedals } from "@/components/providers/medal-provider";
import { createClient } from "@/lib/supabase/client";
import type { MyMedals } from "@/lib/medals/types";
import { formatColombiaDay } from "@/lib/utils/colombia-time";

// La pantalla de Medallas: SOLO las que el jugador ya tiene (con su ícono y nombre). Las que todavía no consiguió no se
// listan ni se nombran: queda un aviso genérico de que hay más por descubrir, sin decir cuántas ni cuáles. Cada medalla
// tiene su botón «Destacar» (una sola a la vez): la destacada la ven los demás junto a tu nombre en Amigos e Intercambios.
export function MedalsView({ initial }: { initial: MyMedals | null }) {
  const { refresh } = useMedals();
  const [data, setData] = useState<MyMedals | null>(initial);
  const [pendingId, setPendingId] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);

  const setFeatured = async (medalId: string | null) => {
    if (!data) return;
    setError(null);
    setPendingId(medalId ?? data.featured_medal_id);
    try {
      const supabase = createClient();
      const { error: rpcError } = await supabase.rpc("set_featured_medal", { p_medal_id: medalId });
      if (rpcError) {
        setError("No se pudo cambiar tu medalla destacada. Intenta de nuevo.");
        return;
      }
      setData({
        ...data,
        featured_medal_id: medalId,
        medals: data.medals.map((m) => ({ ...m, is_featured: m.id === medalId })),
      });
      // El chip del encabezado muestra la destacada: se vuelve a consultar.
      refresh();
    } catch {
      setError("No se pudo cambiar tu medalla destacada. Intenta de nuevo.");
    } finally {
      setPendingId(null);
    }
  };

  return (
    <div className="mx-auto flex max-w-2xl flex-col gap-6">
      {/* Con un mat equipado, una sola caja envuelve el título, el texto explicativo y el aviso (clase mat-header). */}
      <div className="mat-header flex flex-col gap-3">
        <h1 className="text-3xl sm:text-4xl">Medallas</h1>
        <p className="text-sm text-fg/70">
          Estas son las medallas que ya conseguiste. Elige una para destacarla: los demás jugadores la verán junto a tu nombre.
        </p>
        {data?.has_more && (
          <p className="inline-flex items-center gap-2 text-xs font-semibold text-muted">
            <span aria-hidden="true">✨</span>
            Hay más medallas por descubrir.
          </p>
        )}
      </div>

      {error && (
        <p role="alert" className="rounded-xl border border-danger/40 bg-danger/10 px-3 py-2 text-sm text-danger">
          {error}
        </p>
      )}

      {data === null ? (
        <div className="mat-card flex flex-col items-center gap-2 py-12 text-center">
          <p className="max-w-xs text-sm text-fg/60">No pudimos cargar tus medallas. Recarga la página para intentarlo de nuevo.</p>
        </div>
      ) : data.medals.length === 0 ? (
        <div className="mat-card flex flex-col items-center gap-3 py-12 text-center">
          <MedalIconOrGeneric src={null} className="h-14 w-14" />
          <p className="max-w-xs text-sm text-fg/60">
            Todavía no tienes ninguna medalla. Sigue jugando: aparecerán aquí cuando las consigas.
          </p>
        </div>
      ) : (
        <ul className="grid grid-cols-2 gap-3 sm:grid-cols-3">
          {data.medals.map((medal) => {
            const busy = pendingId === medal.id;
            return (
              <li
                key={medal.id}
                className={`flex flex-col items-center gap-2 rounded-xl border-2 bg-surface p-3 text-center ${
                  medal.is_featured ? "border-highlight" : "border-line"
                }`}
              >
                {/* El ícono se muestra tal cual es: sin recorte circular ni bordes redondeados. */}
                <MedalIconOrGeneric src={medal.icon_url} className="h-24 w-24" />
                <p className="text-sm font-black uppercase leading-tight text-fg">{medal.name}</p>
                {medal.description && <p className="text-xs text-fg/60">{medal.description}</p>}
                <p className="text-[11px] text-fg/40">Conseguida el {formatColombiaDay(medal.awarded_at)}</p>
                <button
                  type="button"
                  onClick={() => void setFeatured(medal.is_featured ? null : medal.id)}
                  disabled={pendingId !== null}
                  aria-pressed={medal.is_featured}
                  className={`mt-auto w-full touch-manipulation rounded-full px-3 py-2 text-xs font-bold transition-opacity disabled:opacity-60 ${
                    medal.is_featured
                      ? "bg-highlight text-fg"
                      : "border border-line-strong bg-surface text-fg hover:border-accent hover:text-accent"
                  }`}
                >
                  {busy ? "Guardando…" : medal.is_featured ? "Destacada · Quitar" : "Destacar"}
                </button>
              </li>
            );
          })}
        </ul>
      )}
    </div>
  );
}
