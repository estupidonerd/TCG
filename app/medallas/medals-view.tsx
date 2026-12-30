"use client";

import { useEffect, useState } from "react";
import { MedalBadge, MedalIconOrGeneric, MedalTile } from "@/components/medals/medal-icon";
import { useMedals } from "@/components/providers/medal-provider";
import { createClient } from "@/lib/supabase/client";
import { NextLevel, PendingSection } from "./pending-section";
import { groupByFamily, type MedalGroup } from "@/lib/medals/families";
import type { MedalCatalog, MyMedals, PlayerMedal } from "@/lib/medals/types";
import { splitPending } from "@/lib/medals/progress";
import { medalNameText } from "@/lib/medals/tint";
import { formatColombiaDay } from "@/lib/utils/colombia-time";

// La pantalla de Medallas: arriba las que el jugador ya tiene. Cada familia es una ficha con el nivel más alto ganado, con
// lo que le falta para el siguiente; al tocarla se ve su historial: el nivel más alto de cada título anterior (ver
// lib/medals/families.ts). Debajo, en gris (pending-section.tsx), las familias en las que todavía no ganó nada, según lo
// que la base deja ver de cada una; de las ocultas solo queda el aviso genérico de que hay más por descubrir.
// Se puede destacar cualquier nivel listado (uno solo a la vez): lo ven los demás junto a tu nombre en Amigos e
// Intercambios.
export function MedalsView({
  initial,
  catalog = null,
  awarded = 0,
}: {
  initial: MyMedals | null;
  catalog?: MedalCatalog | null;
  awarded?: number;
}) {
  // El ícono genérico del admin reemplaza al dibujo fijo solo en esta pantalla.
  const generic = catalog?.generic_icon_url ?? null;
  const { refresh } = useMedals();
  // Si al abrir la página se ganó algo, se vuelve a leer el estado para que salga la animación.
  useEffect(() => {
    if (awarded > 0) refresh();
    // eslint-disable-next-line react-hooks/exhaustive-deps -- refresh cambia en cada estado nuevo
  }, [awarded]);
  const [data, setData] = useState<MyMedals | null>(initial);
  const [pendingId, setPendingId] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [openKey, setOpenKey] = useState<string | null>(null);
  const { next, missing } = splitPending(catalog?.families ?? [], data?.medals ?? []);
  const secrets = catalog?.secrets ?? [];
  const hasPending = missing.length > 0 || secrets.length > 0;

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

  const featureButton = (medal: PlayerMedal, className: string) => (
    <button
      type="button"
      onClick={() => void setFeatured(medal.is_featured ? null : medal.id)}
      disabled={pendingId !== null}
      aria-pressed={medal.is_featured}
      aria-label={medal.is_featured ? `Quitar ${medal.name} de destacada` : `Destacar ${medal.name}`}
      className={`touch-manipulation rounded-full px-3 py-2 text-xs font-bold transition-opacity disabled:opacity-60 ${
        medal.is_featured ? "bg-highlight text-marca-noche" : "border border-line-strong bg-surface text-fg hover:border-accent hover:text-accent"
      } ${className}`}
    >
      {pendingId === medal.id ? "Guardando…" : medal.is_featured ? "Destacada · Quitar" : "Destacar"}
    </button>
  );

  const card = ({ key, top, earlier }: MedalGroup) => {
    const open = openKey === key && earlier.length > 0;
    const featuredEarlier = earlier.find((m) => m.is_featured);
    const following = top.family_name ? next.get(top.family_name) : undefined;
    const toggle = earlier.length > 0 ? () => setOpenKey(open ? null : key) : undefined;
    return (
      <li
        key={key}
        className={`flex flex-col items-center gap-2 rounded-xl border-2 bg-surface p-3 text-center ${
          top.is_featured || featuredEarlier ? "border-highlight" : "border-line"
        } ${open ? "col-span-full" : ""}`}
      >
        {/* Tocar la ficha abre lo mismo que el botón de abajo (que es el camino con teclado y lector de pantalla). */}
        <div onClick={toggle} className={`flex flex-col items-center gap-2 ${toggle ? "cursor-pointer" : ""}`}>
          {/* El ícono se muestra entero, sin recorte, sobre un círculo (del color del título; sin título, el del tema). */}
          <MedalTile src={top.icon_url} fallbackSrc={generic} tint={top} label={top.name} className="h-28 w-28" />
          <MedalBadge markUrl={top.mark_url} group={top.group_number} tint={top} />
          <p className="text-sm font-black uppercase leading-tight text-fg">{medalNameText(top.name)}</p>
        </div>
        {top.description && <p className="text-xs text-fg/60">{top.description}</p>}
        <p className="text-[11px] text-muted">Conseguida el {formatColombiaDay(top.awarded_at)}</p>
        <div className="mt-auto flex w-full flex-col items-center gap-2">
          {following && <NextLevel medal={following} />}
          {featureButton(top, "w-full max-w-xs")}
          {featuredEarlier && !open && <p className="text-xs font-semibold text-fg/70">Destacas: {medalNameText(featuredEarlier.name)}</p>}
          {toggle && (
            <button
              type="button"
              onClick={toggle}
              aria-expanded={open}
              className="touch-manipulation py-1 text-xs font-bold text-accent underline underline-offset-4"
            >
              {open ? "Ocultar niveles anteriores" : "Ver niveles anteriores"}
            </button>
          )}
        </div>
        {open && (
          <ul className="flex w-full flex-col gap-2 border-t border-line pt-3 text-left">
            {earlier.map((medal) => (
              <li key={medal.id} className="flex items-center gap-3">
                <MedalTile src={medal.icon_url} fallbackSrc={generic} tint={medal} label={medal.name} className="h-12 w-12" />
                <div className="flex min-w-0 flex-1 flex-col items-start gap-1">
                  <p className="text-xs font-black uppercase leading-tight text-fg">{medalNameText(medal.name)}</p>
                  <MedalBadge markUrl={medal.mark_url} group={medal.group_number} tint={medal} />
                  <p className="text-[11px] text-muted">Conseguida el {formatColombiaDay(medal.awarded_at)}</p>
                </div>
                {featureButton(medal, "shrink-0")}
              </li>
            ))}
          </ul>
        )}
      </li>
    );
  };

  return (
    <div className="mx-auto flex max-w-2xl flex-col gap-6">
      {/* Con un mat equipado, una sola caja envuelve el título, el texto explicativo y el aviso (clase mat-header). */}
      <div className="mat-header flex flex-col gap-3">
        <h1 className="text-3xl sm:text-4xl">Medallas</h1>
        <p className="text-sm text-fg/70">
          Elige una medalla que ya tengas para destacarla: los demás jugadores la verán junto a tu nombre. Las que están en gris
          todavía te faltan.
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
          <MedalIconOrGeneric src={generic} className="h-14 w-14" />
          <p className="max-w-xs text-sm text-fg/60">
            {hasPending
              ? "Todavía no tienes ninguna medalla. Abajo ves las que puedes conseguir."
              : "Todavía no tienes ninguna medalla. Sigue jugando: aparecerán aquí cuando las consigas."}
          </p>
        </div>
      ) : (
        <ul className="grid grid-flow-row-dense grid-cols-2 gap-3 sm:grid-cols-3">{groupByFamily(data.medals).map(card)}</ul>
      )}

      <PendingSection families={missing} secrets={secrets} generic={generic} />
    </div>
  );
}
