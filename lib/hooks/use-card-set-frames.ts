"use client";

import { useCallback, useEffect, useState } from "react";
import { setFrameFor, type SetFrame, type SetFrames } from "@/lib/cards/frame";
import { createClient } from "@/lib/supabase/client";

// Mientras no se sabe de qué expansión es una carta no se dibujan ni el marco ni los íconos, para que no se
// vean un instante con lo de siempre en una carta cuya expansión los cambia.
const PENDING: SetFrame = { frame_mode: "none", frame_color_hex: null, frame_url: null, icon_color_hex: null, pending: true };

// Ids por llamada (la función de la base acepta hasta 300).
const CHUNK = 150;

// Para las cartas que llegan de una función de Postgres (sobre, forja, semana, ciclo, premio de temporada),
// cuyo JSON no trae set_id: se pide en lote `id, set_id` de todas a la vez (get_card_set_ids, que no depende de que la carta
// sea visible para ti: una secreta que aún no tienes igual lleva el marco de su expansión) y se cruza con el mapa de
// expansiones que ya cargó la pantalla. Si ninguna expansión tiene marco propio (el mapa viene vacío) no se
// consulta nada.
export function useCardSetFrames(setFrames: SetFrames, cardIds: string[]) {
  const enabled = Object.keys(setFrames).length > 0;
  const key = enabled ? Array.from(new Set(cardIds)).sort().join(",") : "";
  // cardId -> set_id, o null si se preguntó y no se pudo saber.
  const [setIdByCard, setSetIdByCard] = useState<Record<string, string | null>>({});

  useEffect(() => {
    if (!key) return;
    let cancelled = false;
    const ids = key.split(",");
    const chunks: string[][] = [];
    for (let i = 0; i < ids.length; i += CHUNK) chunks.push(ids.slice(i, i + CHUNK));
    const supabase = createClient();
    const ask = async (chunk: string[]) => {
      try {
        const { data } = await supabase.rpc("get_card_set_ids", { p_card_ids: chunk });
        return (data ?? []) as { id: string; set_id: string }[];
      } catch {
        return [];
      }
    };
    void Promise.all(chunks.map(ask)).then((results) => {
      if (cancelled) return;
      // Lo que no volvió (error de red, carta borrada) queda en null: marco de siempre.
      const found: Record<string, string | null> = Object.fromEntries(ids.map((id) => [id, null]));
      for (const row of results.flat()) found[row.id] = row.set_id;
      setSetIdByCard((previous) => ({ ...previous, ...found }));
    });
    return () => {
      cancelled = true;
    };
  }, [key]);

  return useCallback(
    (cardId: string): SetFrame | null => {
      if (!enabled) return null;
      const setId = setIdByCard[cardId];
      if (setId === undefined) return PENDING;
      return setFrameFor(setFrames, setId);
    },
    [enabled, setIdByCard, setFrames],
  );
}
