"use client";

import { useState, useTransition } from "react";
import Image from "next/image";
import { useRouter } from "next/navigation";
import { CoinAmount } from "@/components/coins/coin-amount";
import { CYCLE_STATUS_LABELS, dayLabel } from "@/lib/shop/legendary";
import type { LegendaryCycleRow } from "@/lib/shop/types";
import type { AdminCosmetic } from "@/lib/cosmetics/types";
import { formatKb, weightWarning } from "@/lib/splash/types";
import { saveCycle, searchCards, type CardOption } from "./actions";
import { ExtraEditor } from "./extra-editor";
import { PackEditor } from "./pack-editor";

const inputClass =
  "w-full rounded border border-line-strong bg-surface px-3 py-2 text-sm text-fg focus:border-accent focus:outline-none";
const primaryButton =
  "min-h-11 rounded bg-primary px-4 py-2 text-sm font-semibold text-on-primary-soft transition-opacity hover:opacity-90 disabled:cursor-not-allowed disabled:opacity-50";
const smallButton =
  "min-h-9 rounded border border-line-strong bg-surface px-3 text-xs font-semibold text-fg transition-colors hover:border-accent hover:text-accent disabled:cursor-not-allowed disabled:opacity-50";

const STATUS_STYLE: Record<LegendaryCycleRow["status"], string> = {
  "sin carta": "border-line-strong text-muted",
  lista: "border-accent text-accent",
  activa: "border-highlight bg-highlight/10 text-fg",
  cerrada: "border-line-strong text-muted",
};

// Un ciclo: las fechas salen solas (no se escriben), y se elige la carta, el precio y una imagen
// especial opcional. Un ciclo sin carta es válido. Con compras, la carta ya no se puede cambiar.
function CycleRow({
  row,
  current,
  cosmetics,
  baseImageUrl,
}: {
  row: LegendaryCycleRow;
  current: boolean;
  cosmetics: AdminCosmetic[];
  baseImageUrl: string | null;
}) {
  const router = useRouter();
  const [cardId, setCardId] = useState<string>(row.card?.card_id ?? "");
  const [cardName, setCardName] = useState<string>(row.card?.name ?? "");
  const [cardImage, setCardImage] = useState<string | null>(row.card?.image_front_url ?? null);
  const [query, setQuery] = useState("");
  const [options, setOptions] = useState<CardOption[] | null>(null);
  const [price, setPrice] = useState(String(row.price));
  const [removeImage, setRemoveImage] = useState(false);
  const [picked, setPicked] = useState<{ name: string; size: number } | null>(null);
  const [fileKey, setFileKey] = useState(0);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();
  const [searching, startSearch] = useTransition();

  const closed = row.status === "cerrada";
  const locked = row.purchases > 0;

  function search(text: string) {
    setQuery(text);
    startSearch(async () => setOptions(await searchCards(text)));
  }

  function onSave(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setError(null);
    setNotice(null);
    const formData = new FormData(event.currentTarget);
    formData.set("cycle_number", String(row.cycle_number));
    formData.set("card_id", cardId);
    formData.set("price", price);
    formData.set("remove_image", removeImage ? "on" : "");
    startTransition(async () => {
      const res = await saveCycle(formData);
      if (!res.ok) {
        setError(res.error);
        return;
      }
      setNotice("Guardado.");
      setRemoveImage(false);
      setPicked(null);
      setFileKey((k) => k + 1);
      router.refresh();
    });
  }

  return (
    <li className={`rounded-lg border bg-surface p-4 ${current ? "border-highlight" : "border-line"}`}>
      <form onSubmit={onSave} className="flex flex-col gap-4">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div className="flex flex-col">
            <h3 className="text-base font-bold text-fg">
              Ciclo {row.cycle_number}
              {current && <span className="ml-2 text-xs font-semibold text-accent">(el actual)</span>}
            </h3>
            <p className="text-xs text-muted">
              {dayLabel(row.starts_day)} 00:00 → {dayLabel(row.ends_day)} 23:59 (hora de Colombia, 28 días)
            </p>
          </div>
          <span className={`rounded-full border px-2.5 py-0.5 text-xs font-bold ${STATUS_STYLE[row.status]}`}>
            {CYCLE_STATUS_LABELS[row.status]}
          </span>
        </div>

        <div className="grid gap-4 md:grid-cols-2">
          {/* Carta */}
          <div className="flex flex-col gap-2">
            <span className="text-sm font-semibold text-fg">Carta</span>
            <div className="flex items-center gap-3">
              <div className="relative h-16 w-12 shrink-0 overflow-hidden rounded border border-line bg-gray-200">
                {cardId && cardImage && <Image src={cardImage} alt="" fill sizes="48px" className="object-cover" draggable={false} />}
              </div>
              <p className="min-w-0 flex-1 text-sm text-fg">
                {cardId ? <strong>{cardName || row.card?.name}</strong> : <span className="text-muted">Sin carta: este ciclo no hay legendaria.</span>}
                {row.card && !row.card.visible && cardId === row.card.card_id && (
                  <span className="block text-xs text-danger">Esta carta ya no está visible: los jugadores ven el ciclo como «sin legendaria».</span>
                )}
              </p>
              {cardId && !locked && !closed && (
                <button type="button" className={smallButton} onClick={() => { setCardId(""); setCardName(""); setCardImage(null); }}>
                  Quitar
                </button>
              )}
            </div>
            {locked ? (
              <p className="text-xs text-muted">
                Este ciclo ya tiene {row.purchases} {row.purchases === 1 ? "compra" : "compras"}: la carta ya no se puede cambiar.
              </p>
            ) : closed ? (
              <p className="text-xs text-muted">Este ciclo ya terminó: no se puede editar.</p>
            ) : (
              <div className="flex flex-col gap-1.5">
                <input
                  type="search"
                  value={query}
                  onChange={(e) => search(e.target.value)}
                  onFocus={() => options === null && search("")}
                  placeholder="Buscar una carta por nombre (las legendarias salen primero)"
                  aria-label={`Buscar la carta del ciclo ${row.cycle_number}`}
                  className={inputClass}
                />
                {options !== null && (
                  <ul className="max-h-56 overflow-y-auto rounded border border-line bg-surface">
                    {options.length === 0 && <li className="px-3 py-2 text-sm text-muted">{searching ? "Buscando…" : "No hay cartas con ese nombre."}</li>}
                    {options.map((c) => (
                      <li key={c.card_id}>
                        <button
                          type="button"
                          onClick={() => { setCardId(c.card_id); setCardName(c.name); setCardImage(c.image_front_url); setOptions(null); setQuery(""); }}
                          className="flex min-h-11 w-full items-center gap-3 px-3 text-left text-sm text-fg hover:bg-page"
                        >
                          <span className="relative h-9 w-7 shrink-0 overflow-hidden rounded border border-line bg-gray-200">
                            {c.image_front_url && <Image src={c.image_front_url} alt="" fill sizes="28px" className="object-cover" draggable={false} />}
                          </span>
                          <span className="min-w-0 flex-1 truncate">{c.name}</span>
                          <span className={`text-xs ${c.rarity === "legendaria" ? "font-bold text-accent" : "text-muted"}`}>
                            {c.rarity === "legendaria" ? "Legendaria" : c.rarity}
                          </span>
                        </button>
                      </li>
                    ))}
                  </ul>
                )}
              </div>
            )}
          </div>

          {/* Precio, imagen y extra */}
          <div className="flex flex-col gap-3">
            <label className="flex flex-col gap-1">
              <span className="text-sm font-semibold text-fg">Precio (monedas)</span>
              <input
                inputMode="numeric"
                value={price}
                onChange={(e) => setPrice(e.target.value)}
                disabled={closed}
                className={`${inputClass} max-w-40`}
              />
              <span className="text-xs text-muted">
                Por defecto 2.000. Ahora: <CoinAmount amount={row.price} />
              </span>
            </label>

            <div className="flex flex-col gap-1.5">
              <span className="text-sm font-semibold text-fg">Imagen especial (opcional)</span>
              <input
                key={fileKey}
                type="file"
                name="image"
                accept="image/webp,image/jpeg,image/png"
                disabled={closed}
                onChange={(e) => {
                  const f = e.target.files?.[0];
                  setPicked(f ? { name: f.name, size: f.size } : null);
                }}
                aria-label={`Imagen especial del ciclo ${row.cycle_number}`}
                className="text-sm text-fg file:mr-2 file:min-h-10 file:cursor-pointer file:rounded file:border-0 file:bg-accent file:px-3 file:py-1.5 file:text-sm file:font-semibold file:text-on-primary"
              />
              <span className="text-xs text-muted">Reemplaza a la imagen del banner mientras dure el ciclo. WebP, JPG o PNG de hasta 1 MB.</span>
              {picked && (
                <span className="text-xs text-fg">
                  Elegiste <strong>{picked.name}</strong> ({formatKb(picked.size)}). Se sube al guardar.
                  {weightWarning(picked.size) ? ` ${weightWarning(picked.size)}.` : ""}
                </span>
              )}
              {row.banner_url && (
                <div className="flex flex-wrap items-center gap-3">
                  {/* eslint-disable-next-line @next/next/no-img-element */}
                  <img src={row.banner_url} alt="" className="h-14 w-auto rounded border border-line object-contain" />
                  <label className="flex items-center gap-2 text-sm text-fg">
                    <input type="checkbox" checked={removeImage} onChange={(e) => setRemoveImage(e.target.checked)} className="h-4 w-4" /> Quitar imagen
                  </label>
                </div>
              )}
            </div>

            <p className="text-xs text-muted">
              {row.extra ? "Este ciclo tiene un extra sorpresa (abajo)." : "Este ciclo no tiene extra: puedes elegirle una skin y un dorso sorpresa abajo."}
            </p>
          </div>
        </div>

        {error && (
          <p role="alert" className="rounded border border-danger/40 bg-danger/10 px-3 py-2 text-sm text-danger">
            {error}
          </p>
        )}
        {notice && (
          <p role="status" className="text-sm font-semibold text-accent">
            {notice}
          </p>
        )}
        <div className="flex flex-wrap items-center gap-3">
          <button type="submit" disabled={pending || closed} className={primaryButton}>
            {pending ? "Guardando…" : "Guardar ciclo"}
          </button>
          <span className="text-xs text-muted">
            {row.purchases} {row.purchases === 1 ? "compra" : "compras"}
          </span>
        </div>
      </form>
      {/* El sobre de la compra y el extra son otros formularios (un formulario no puede ir dentro de otro): se guardan aparte
          del ciclo, y NO se bloquean con compras (la carta sí). */}
      {row.item_id ? (
        <>
          <PackEditor row={row} closed={closed} baseImageUrl={baseImageUrl} />
          <ExtraEditor row={row} closed={closed} cosmetics={cosmetics} />
        </>
      ) : (
        <p className="mt-4 border-t border-line pt-3 text-xs text-muted">
          Elige primero la carta del ciclo y guárdalo: así podrás agregarle un sobre propio y un extra opcionales.
        </p>
      )}
    </li>
  );
}

export function CycleTable({
  cycles,
  currentCycle,
  cosmetics,
  baseImageUrl,
}: {
  cycles: LegendaryCycleRow[];
  currentCycle: number;
  cosmetics: AdminCosmetic[];
  baseImageUrl: string | null;
}) {
  return (
    <ul className="flex flex-col gap-3">
      {cycles.map((row) => (
        <CycleRow key={`${row.cycle_number}-${row.item_id ?? "x"}-${row.card?.card_id ?? ""}-${row.price}-${row.banner_url ?? ""}-${row.pack_image_url ?? ""}-${row.pack_skin}`} row={row} current={row.cycle_number === currentCycle} cosmetics={cosmetics} baseImageUrl={baseImageUrl} />
      ))}
    </ul>
  );
}
