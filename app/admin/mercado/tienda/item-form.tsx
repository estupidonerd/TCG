"use client";

import { useState, useTransition, type FormEvent } from "react";
import { useRouter } from "next/navigation";
import { SHOP_LIMITS, isoToColombiaLocal } from "@/lib/shop/admin";
import { KIND_LABELS } from "@/lib/shop/format";
import { formatKb, weightWarning } from "@/lib/splash/types";
import type { AdminShopItem, ShopKind } from "@/lib/shop/types";
import { deleteShopItem, saveShopItem } from "./actions";

export type PackOption = { id: string; name: string; givesLegendary: boolean };
export type SetOption = { id: string; name: string };
export type ForgeItemOption = { id: string; name: string; active: boolean };

const KINDS: ShopKind[] = ["pack", "random_card", "shield", "forge_item"];
const inputClass =
  "w-full rounded border border-line-strong bg-surface px-3 py-2 text-sm text-fg focus:border-accent focus:outline-none";
const primaryButton =
  "min-h-11 rounded bg-primary px-4 py-2 text-sm font-semibold text-on-primary-soft transition-opacity hover:opacity-90 disabled:cursor-not-allowed disabled:opacity-50";
const secondaryButton =
  "min-h-11 rounded border border-line-strong bg-surface px-4 py-2 text-sm font-semibold text-fg transition-colors hover:border-accent hover:text-accent disabled:cursor-not-allowed disabled:opacity-50";

function Field({ label, hint, children }: { label: string; hint?: string; children: React.ReactNode }) {
  return (
    <label className="flex flex-col gap-1">
      <span className="text-sm font-semibold text-fg">{label}</span>
      {children}
      {hint && <span className="text-xs text-muted">{hint}</span>}
    </label>
  );
}

// El formulario de un artículo (nuevo o existente). El tipo no se puede cambiar al editar.
export function ItemForm({
  item,
  packs,
  sets,
  forgeItems,
  onDone,
}: {
  item: AdminShopItem | null;
  packs: PackOption[];
  sets: SetOption[];
  forgeItems: ForgeItemOption[];
  onDone?: () => void;
}) {
  const router = useRouter();
  const [kind, setKind] = useState<ShopKind>((item?.kind as ShopKind | undefined) ?? "pack");
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();
  const [preview, setPreview] = useState<string | null>(null);
  const [picked, setPicked] = useState<{ name: string; size: number } | null>(null);
  const [packId, setPackId] = useState(item?.ref_id ?? "");
  const chosenPack = packs.find((p) => p.id === packId);

  const weights = item?.config?.weights ?? {};
  const chosenSets = new Set(item?.config?.set_ids ?? []);

  function onSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setError(null);
    setNotice(null);
    const formData = new FormData(event.currentTarget);
    formData.set("kind", kind);
    startTransition(async () => {
      const res = await saveShopItem(formData);
      if (!res.ok) {
        setError(res.error);
        return;
      }
      setNotice("Guardado.");
      router.refresh();
      onDone?.();
    });
  }

  function remove() {
    if (!item) return;
    const hasSales = item.purchases > 0;
    const ok = window.confirm(
      hasSales
        ? "Este artículo ya tiene compras: no se borra, se desactiva y deja de verse en la tienda. ¿Seguimos?"
        : "¿Borrar este artículo? No se puede deshacer.",
    );
    if (!ok) return;
    startTransition(async () => {
      const res = await deleteShopItem(item.id);
      if (!res.ok) {
        setError(res.error);
        return;
      }
      setNotice(res.action === "deactivated" ? "Se desactivó (tenía compras)." : "Se borró.");
      router.refresh();
      onDone?.();
    });
  }

  return (
    <form onSubmit={onSubmit} className="flex flex-col gap-4 rounded-lg border border-line bg-surface p-4">
      {item && <input type="hidden" name="id" value={item.id} />}

      <Field label="Tipo">
        <select
          value={kind}
          onChange={(e) => setKind(e.target.value as ShopKind)}
          disabled={Boolean(item)}
          className={inputClass}
        >
          {KINDS.map((k) => (
            <option key={k} value={k}>
              {KIND_LABELS[k]}
            </option>
          ))}
        </select>
      </Field>

      <Field label="Título">
        <input name="title" defaultValue={item?.title ?? ""} maxLength={SHOP_LIMITS.title} required className={inputClass} />
      </Field>
      <Field label="Descripción (opcional)">
        <textarea
          name="description"
          defaultValue={item?.description ?? ""}
          maxLength={SHOP_LIMITS.description}
          rows={2}
          className={inputClass}
        />
      </Field>

      <div className="flex flex-col gap-2">
        <Field
          label="Imagen (opcional)"
          hint="WebP, JPG o PNG de hasta 1 MB. Un sobre sin imagen usa la de su tipo de sobre."
        >
          <input
            type="file"
            name="image"
            accept="image/webp,image/jpeg,image/png"
            onChange={(e) => {
              const f = e.target.files?.[0];
              setPreview(f ? URL.createObjectURL(f) : null);
              setPicked(f ? { name: f.name, size: f.size } : null);
            }}
            className="text-sm text-fg file:mr-2 file:min-h-10 file:cursor-pointer file:rounded file:border-0 file:bg-accent file:px-3 file:py-1.5 file:text-sm file:font-semibold file:text-on-primary"
          />
        </Field>
        {picked && (
          <p className="text-xs text-fg">
            Elegiste <strong>{picked.name}</strong> ({formatKb(picked.size)}). Se sube al guardar.
            {weightWarning(picked.size) ? ` ${weightWarning(picked.size)}.` : ""}
          </p>
        )}
        {(preview || item?.image_url) && (
          // eslint-disable-next-line @next/next/no-img-element
          <img src={preview ?? item?.image_url ?? ""} alt="" className="h-24 w-auto self-start rounded border border-line object-contain" />
        )}
        {item?.image_url && (
          <label className="flex items-center gap-2 text-sm text-fg">
            <input type="checkbox" name="remove_image" className="h-4 w-4" /> Quitar imagen
          </label>
        )}
      </div>

      {kind === "pack" && (
        <Field
          label="Tipo de sobre que se vende"
          hint="Un sobre de la tienda se comporta como uno de código: se sortea con ese tipo de sobre tal cual."
        >
          <select name="ref_id" value={packId} onChange={(e) => setPackId(e.target.value)} required className={inputClass}>
            <option value="" disabled>
              Elige un tipo de sobre
            </option>
            {packs.map((p) => (
              <option key={p.id} value={p.id}>
                {p.name}
                {p.givesLegendary ? " (puede dar legendarias)" : ""}
              </option>
            ))}
          </select>
          {chosenPack?.givesLegendary && (
            <span role="status" className="rounded border border-highlight bg-highlight/10 px-3 py-2 text-xs font-semibold text-fg">
              Ojo: este tipo de sobre puede dar legendarias (tiene peso de legendaria o su primera carta garantizada es
              legendaria). Se vende igual; la decisión es tuya.
            </span>
          )}
        </Field>
      )}

      {kind === "forge_item" && (
        <Field
          label="Objeto de forja que se vende"
          hint="Se crean en Mercado > Forja. Uno inactivo no se muestra en la tienda."
        >
          <select name="forge_item_id" defaultValue={item?.ref_id ?? ""} required className={inputClass}>
            <option value="" disabled>
              Elige un objeto
            </option>
            {forgeItems.map((f) => (
              <option key={f.id} value={f.id}>
                {f.name}
                {f.active ? "" : " (inactivo)"}
              </option>
            ))}
          </select>
        </Field>
      )}

      {kind === "random_card" && (
        <fieldset className="flex flex-col gap-3 rounded border border-line p-3">
          <legend className="px-1 text-sm font-semibold text-fg">Qué carta puede salir</legend>
          <p className="text-xs text-muted">
            Pesos por rareza (no tienen que sumar 100). La legendaria solo sale si le pones peso (decisión tuya; el panel de
            equilibrio te lo recuerda). Nunca sale una variante ni una carta oculta. Si no hay cartas de la rareza
            sorteada, se sortea entre las demás. Los jugadores no ven estos pesos.
          </p>
          <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
            <Field label="Común">
              <input name="w_comun" inputMode="decimal" defaultValue={String(weights.comun ?? "")} className={inputClass} />
            </Field>
            <Field label="Rara">
              <input name="w_rara" inputMode="decimal" defaultValue={String(weights.rara ?? "")} className={inputClass} />
            </Field>
            <Field label="Épica">
              <input name="w_epica" inputMode="decimal" defaultValue={String(weights.epica ?? "")} className={inputClass} />
            </Field>
            <Field label="Legendaria">
              <input name="w_legendaria" inputMode="decimal" defaultValue={String(weights.legendaria ?? "")} className={inputClass} />
            </Field>
          </div>
          <div className="flex flex-col gap-1">
            <span className="text-sm font-semibold text-fg">Expansiones (ninguna marcada = todas)</span>
            <div className="flex flex-wrap gap-x-4 gap-y-1">
              {sets.map((s) => (
                <label key={s.id} className="flex items-center gap-2 text-sm text-fg">
                  <input type="checkbox" name="set_ids" value={s.id} defaultChecked={chosenSets.has(s.id)} className="h-4 w-4" />
                  {s.name}
                </label>
              ))}
            </div>
          </div>
        </fieldset>
      )}

      <div className="grid grid-cols-2 gap-3 sm:grid-cols-3">
        <Field label="Precio (monedas)">
          <input name="price" inputMode="numeric" defaultValue={String(item?.price ?? "")} required className={inputClass} />
        </Field>
        {(kind === "shield" || kind === "forge_item") && (
          <Field label="Cantidad por compra" hint="Si no cabe completa en el inventario, no se cobra.">
            <input name="quantity" inputMode="numeric" defaultValue={String(item?.quantity ?? 1)} className={inputClass} />
          </Field>
        )}
        <Field label="Orden" hint="De menor a mayor.">
          <input name="sort_order" inputMode="numeric" defaultValue={String(item?.sort_order ?? 0)} className={inputClass} />
        </Field>
      </div>

      <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
        <Field label="Disponible desde (hora de Colombia)" hint="Vacío = ya.">
          <input type="datetime-local" name="starts_at" defaultValue={isoToColombiaLocal(item?.starts_at ?? null)} className={inputClass} />
        </Field>
        <Field label="Disponible hasta (hora de Colombia)" hint="Vacío = sin fin.">
          <input type="datetime-local" name="ends_at" defaultValue={isoToColombiaLocal(item?.ends_at ?? null)} className={inputClass} />
        </Field>
      </div>

      <div className="grid grid-cols-1 gap-3 sm:grid-cols-3">
        <Field
          label="Stock general"
          hint={item ? `Vendidas: ${item.global_sold}. Vacío = sin tope.` : "Vacío = sin tope."}
        >
          <input name="global_stock" inputMode="numeric" defaultValue={item?.global_stock === null || item === null ? "" : String(item.global_stock)} className={inputClass} />
        </Field>
        <Field label="Límite por jugador" hint="Vacío = sin límite.">
          <input name="per_user_limit" inputMode="numeric" defaultValue={item?.per_user_limit === null || item === null ? "" : String(item.per_user_limit)} className={inputClass} />
        </Field>
        <Field label="Período del límite" hint="Semana: de jueves a miércoles. Ciclo: 28 días.">
          <select name="per_user_period" defaultValue={item?.per_user_period ?? ""} className={inputClass}>
            <option value="">—</option>
            <option value="day">Por día</option>
            <option value="week">Por semana</option>
            <option value="cycle">Por ciclo</option>
            <option value="forever">En total</option>
          </select>
        </Field>
      </div>

      <label className="flex items-center gap-2 text-sm font-semibold text-fg">
        <input type="checkbox" name="active" defaultChecked={item?.active ?? false} className="h-4 w-4" />
        Activo (se ve y se puede comprar)
      </label>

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

      <div className="flex flex-wrap gap-2">
        <button type="submit" disabled={pending} className={primaryButton}>
          {pending ? "Guardando…" : item ? "Guardar cambios" : "Crear artículo"}
        </button>
        {item && (
          <button type="button" onClick={remove} disabled={pending} className={secondaryButton}>
            {item.purchases > 0 ? "Desactivar" : "Borrar"}
          </button>
        )}
      </div>
    </form>
  );
}
