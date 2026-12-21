"use client";

import { useState } from "react";
import Image from "next/image";
import { REASON_TEXT, itemEffectText } from "@/lib/forge/format";
import type { ForgeItem, ForgeItemStatus } from "@/lib/forge/types";

// La miniatura del objeto, del mismo tamaño que la de las cartas puestas en la mesa.
function Thumb({ url }: { url: string | null }) {
  return (
    <span className="relative flex h-12 w-9 shrink-0 items-center justify-center overflow-hidden rounded border border-line bg-surface">
      {url ? (
        <Image src={url} alt="" fill sizes="40px" className="object-contain" draggable={false} />
      ) : (
        <span aria-hidden="true" className="text-base text-muted">
          ◆
        </span>
      )}
    </span>
  );
}

// El objeto de la forja, dentro de la mesa: un menú para elegirlo y, ya elegido, una fila como las de las cartas, con
// su «−». Los que no se pueden usar con las cartas puestas salen apagados con el motivo (la base lo decide).
export function ForgeItemPicker({
  items,
  statuses,
  selected,
  showStatus,
  disabled,
  notice,
  onSelect,
}: {
  items: ForgeItem[];
  statuses: ForgeItemStatus[];
  selected: string | null;
  showStatus: boolean;
  disabled: boolean;
  // Por qué se soltó el que estaba puesto (con el menú abierto ya se ve en la lista).
  notice: string | null;
  onSelect: (id: string | null) => void;
}) {
  const [open, setOpen] = useState(false);
  const byId = new Map(statuses.map((s) => [s.id, s]));
  const chosen = items.find((i) => i.id === selected) ?? null;

  return (
    <div
      className="flex flex-col gap-2"
      onKeyDown={(event) => {
        if (event.key === "Escape") setOpen(false);
      }}
    >
      <div className={`flex items-center gap-3 rounded-xl border px-2 py-1.5 ${chosen ? "border-accent" : "border-line-strong"}`}>
        <button
          type="button"
          onClick={() => setOpen((value) => !value)}
          aria-expanded={open}
          aria-label={chosen ? `Objeto puesto: ${chosen.name}. Cambiar de objeto` : "Elegir un objeto (opcional)"}
          disabled={disabled}
          className="flex min-h-12 min-w-0 flex-1 touch-manipulation items-center gap-3 text-left disabled:cursor-not-allowed disabled:opacity-60"
        >
          <Thumb url={chosen?.image_url ?? null} />
          <span className={`min-w-0 flex-1 truncate text-sm font-light ${chosen ? "text-fg" : "text-muted"}`}>
            {chosen ? chosen.name : "Objeto (opcional)"}
          </span>
          <span aria-hidden="true" className="shrink-0 px-1 text-sm text-muted">
            {open ? "▴" : "▾"}
          </span>
        </button>
        {chosen && (
          <button
            type="button"
            onClick={() => {
              setOpen(false);
              onSelect(null);
            }}
            disabled={disabled}
            aria-label={`Quitar el objeto ${chosen.name}`}
            className="flex h-11 w-11 shrink-0 touch-manipulation items-center justify-center rounded-xl border-2 border-line-strong bg-surface text-lg font-bold text-fg transition-colors hover:border-accent hover:text-accent"
          >
            −
          </button>
        )}
      </div>

      {notice && !open && (
        <p role="status" className="px-1 text-xs text-danger">
          {notice}
        </p>
      )}

      {open && !disabled && (
        <ul aria-label="Tus objetos de forja" className="flex flex-col gap-1 rounded-xl border border-line-strong bg-surface p-1">
          {items.map((item) => {
            const status = showStatus ? byId.get(item.id) : undefined;
            const off = status !== undefined && !status.usable;
            return (
              <li key={item.id}>
                <button
                  type="button"
                  onClick={() => {
                    setOpen(false);
                    onSelect(item.id);
                  }}
                  disabled={off}
                  aria-pressed={selected === item.id}
                  className={`flex min-h-12 w-full touch-manipulation items-center gap-3 rounded-lg px-2 py-1.5 text-left disabled:cursor-not-allowed disabled:opacity-60 ${
                    selected === item.id ? "bg-accent/10" : "enabled:hover:bg-accent/10"
                  }`}
                >
                  <Thumb url={item.image_url} />
                  <span className="flex min-w-0 flex-1 flex-col">
                    <span className="text-sm font-light text-fg">
                      {item.name}
                      <span className="ml-1.5 text-muted">tienes {item.quantity}</span>
                    </span>
                    <span className="text-xs text-muted">{itemEffectText(item)}</span>
                    {off && status?.reason && <span className="text-xs text-danger">{REASON_TEXT[status.reason]}</span>}
                  </span>
                </button>
              </li>
            );
          })}
        </ul>
      )}
    </div>
  );
}
