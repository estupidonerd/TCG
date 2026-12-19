"use client";

import { useState, useTransition, type FormEvent } from "react";
import { useRouter } from "next/navigation";
import { CoinAmount } from "@/components/coins/coin-amount";
import { PreviewCardBox, StickyPreview } from "@/components/admin/sticky-preview";
import {
  CosmeticFileField,
  EMPTY_PICKED,
  appendPicked,
  currentUrl,
  type PickedFile,
} from "@/components/admin/cosmetic-file-field";
import { BackPreview, SkinPreview, type PreviewTone } from "@/components/cosmetics/previews";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { COSMETIC_LIMITS, COSMETIC_PERIODS, deleteConfirmText } from "@/lib/cosmetics/admin";
import type { PreviewCard } from "@/lib/cosmetics/preview-card";
import type { AdminCosmetic, AdminCosmetics, CosmeticKind } from "@/lib/cosmetics/types";
import { PERIOD_LABELS } from "@/lib/shop/format";
import type { ShopPeriod } from "@/lib/shop/types";
import { searchPlayers, type PlayerHit } from "@/app/admin/monedas/actions";
import { deleteCosmetic, giveCosmetic, saveCosmetic, setCosmeticsEnabled } from "./cosmetics-actions";

const inputClass =
  "w-full rounded border border-line-strong bg-surface px-3 py-2 text-sm text-fg focus:border-accent focus:outline-none";
const primaryButton =
  "min-h-11 rounded bg-primary px-4 py-2 text-sm font-semibold text-on-primary-soft transition-opacity hover:opacity-90 disabled:cursor-not-allowed disabled:opacity-50";
const secondaryButton =
  "min-h-11 rounded border border-line-strong bg-surface px-4 py-2 text-sm font-semibold text-fg transition-colors hover:border-accent hover:text-accent disabled:cursor-not-allowed disabled:opacity-50";
const dangerButton =
  "min-h-11 rounded border border-danger/50 bg-surface px-4 py-2 text-sm font-semibold text-danger transition-colors hover:bg-danger/10 disabled:cursor-not-allowed disabled:opacity-50";

const KIND_LABEL: Record<CosmeticKind, string> = { skin: "Skin", back: "Dorso" };

function Field({ label, hint, children }: { label: string; hint?: string; children: React.ReactNode }) {
  return (
    <label className="flex flex-col gap-1">
      <span className="text-sm font-semibold text-fg">{label}</span>
      {children}
      {hint && <span className="text-xs text-muted">{hint}</span>}
    </label>
  );
}

// «Dar a un jugador»: se busca por correo, nombre o código y se le entrega como premio. No se equipa solo.
function GivePanel({ cosmetic }: { cosmetic: AdminCosmetic }) {
  const router = useRouter();
  const [term, setTerm] = useState("");
  const [hits, setHits] = useState<PlayerHit[] | null>(null);
  const [message, setMessage] = useState<{ ok: boolean; text: string } | null>(null);
  const [pending, startTransition] = useTransition();

  function search() {
    setMessage(null);
    startTransition(async () => {
      const res = await searchPlayers(term);
      if ("error" in res) {
        setHits(null);
        setMessage({ ok: false, text: res.error });
        return;
      }
      setHits(res.users);
      if (res.users.length === 0) setMessage({ ok: false, text: "No hay jugadores con ese dato." });
    });
  }

  function give(player: PlayerHit) {
    setMessage(null);
    startTransition(async () => {
      const res = await giveCosmetic(player.id, cosmetic.id);
      if (!res.ok) {
        setMessage({ ok: false, text: res.error });
        return;
      }
      setMessage({
        ok: true,
        text: res.delivered ? `Se lo diste a ${player.display_name || player.email}.` : `${player.display_name || player.email} ya lo tenía: no cambió nada.`,
      });
      router.refresh();
    });
  }

  return (
    <fieldset className="flex flex-col gap-2 rounded border border-line p-3">
      <legend className="px-1 text-sm font-semibold text-fg">Dar a un jugador</legend>
      <p className="text-xs text-muted">Se lo das como premio. No se equipa solo: el jugador lo elige en Ajustes · Personalizar.</p>
      <div className="flex flex-wrap gap-2">
        <input
          type="search"
          value={term}
          onChange={(e) => setTerm(e.target.value)}
          onKeyDown={(e) => {
            if (e.key === "Enter") {
              e.preventDefault();
              search();
            }
          }}
          placeholder="Correo, nombre o código del jugador"
          aria-label="Buscar un jugador"
          className={`${inputClass} min-w-0 flex-1`}
        />
        <button type="button" onClick={search} disabled={pending || term.trim().length < 2} className={secondaryButton}>
          Buscar
        </button>
      </div>
      {hits && hits.length > 0 && (
        <ul className="max-h-56 overflow-y-auto rounded border border-line">
          {hits.map((p) => (
            <li key={p.id} className="flex min-h-11 items-center justify-between gap-3 border-b border-line px-3 py-1.5 last:border-0">
              <span className="min-w-0 text-sm text-fg">
                <strong className="block truncate">{p.display_name || "Sin nombre"}</strong>
                <span className="block truncate text-xs text-muted">{p.email || p.player_code}</span>
              </span>
              <button type="button" onClick={() => give(p)} disabled={pending} className="min-h-9 shrink-0 rounded bg-accent px-3 text-xs font-semibold text-on-primary disabled:opacity-50">
                Dar
              </button>
            </li>
          ))}
        </ul>
      )}
      {message && (
        <p role="status" className={`text-sm font-semibold ${message.ok ? "text-fg" : "text-danger"}`}>
          {message.text}
        </p>
      )}
    </fieldset>
  );
}

// El formulario de un cosmético (nuevo o existente): controles a la izquierda y la vista previa a la derecha, fija al
// bajar (en celular, la vista previa va al final). El tipo no se puede cambiar al editar.
function CosmeticForm({ cosmetic, onDone, previewCard }: { cosmetic: AdminCosmetic | null; onDone: () => void; previewCard: PreviewCard | null }) {
  const router = useRouter();
  const [kind, setKind] = useState<CosmeticKind>(cosmetic?.kind ?? "skin");
  const [name, setName] = useState(cosmetic?.name ?? "");
  const [description, setDescription] = useState(cosmetic?.description ?? "");
  const [active, setActive] = useState(cosmetic?.active ?? false);
  const [price, setPrice] = useState(cosmetic?.item ? String(cosmetic.item.price) : "");
  const [stock, setStock] = useState(cosmetic?.item?.global_stock != null ? String(cosmetic.item.global_stock) : "");
  const [limit, setLimit] = useState(cosmetic?.item?.per_user_limit != null ? String(cosmetic.item.per_user_limit) : "");
  const [period, setPeriod] = useState<string>(cosmetic?.item?.per_user_period ?? "forever");
  const [cover, setCover] = useState<PickedFile>(EMPTY_PICKED);
  const [mat, setMat] = useState<PickedFile>(EMPTY_PICKED);
  const [back, setBack] = useState<PickedFile>(EMPTY_PICKED);
  const [tone, setTone] = useState<PreviewTone>("claro");
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [asking, setAsking] = useState(false);
  const [pending, startTransition] = useTransition();

  const coverUrl = currentUrl(cosmetic?.cover_url ?? null, cover);
  const matUrl = currentUrl(cosmetic?.mat_url ?? null, mat);
  const backUrl = currentUrl(cosmetic?.back_url ?? null, back);
  const fileError = [cover, mat, back].find((p) => p.error)?.error ?? null;
  // Una skin se queda con al menos uno de sus dos archivos: el último no se puede quitar.
  const skinFiles = (coverUrl ? 1 : 0) + (matUrl ? 1 : 0);
  const isExtra = (cosmetic?.extra_of?.length ?? 0) > 0;

  function onSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setError(null);
    setNotice(null);
    if (fileError) {
      setError(fileError);
      return;
    }
    const formData = new FormData();
    if (cosmetic) formData.set("id", cosmetic.id);
    formData.set("kind", kind);
    formData.set("name", name);
    formData.set("description", description);
    formData.set("price", price);
    formData.set("global_stock", stock);
    formData.set("per_user_limit", limit);
    formData.set("per_user_period", period);
    if (active) formData.set("active", "on");
    if (kind === "skin") {
      appendPicked(formData, "cover", cover);
      appendPicked(formData, "mat", mat);
    } else {
      appendPicked(formData, "back", back);
    }
    startTransition(async () => {
      const res = await saveCosmetic(formData);
      if (!res.ok) {
        setError(res.error);
        return;
      }
      setNotice("Guardado.");
      router.refresh();
      if (!cosmetic) onDone();
    });
  }

  function onDelete() {
    if (!cosmetic) return;
    setAsking(false);
    setError(null);
    startTransition(async () => {
      const res = await deleteCosmetic(cosmetic.id);
      if (!res.ok) {
        setError(res.error);
        return;
      }
      router.refresh();
      onDone();
    });
  }

  return (
    <form onSubmit={onSubmit} className="grid gap-6 rounded-lg border border-line bg-surface p-4 lg:grid-cols-[minmax(0,1fr)_400px]">
      <div className="flex flex-col gap-4">
        <Field label="Tipo">
          <select value={kind} onChange={(e) => setKind(e.target.value as CosmeticKind)} disabled={!!cosmetic} className={inputClass}>
            <option value="skin">Skin (cover y/o mat)</option>
            <option value="back">Dorso</option>
          </select>
        </Field>
        <Field label="Nombre" hint={`Hasta ${COSMETIC_LIMITS.name} letras.`}>
          <input value={name} onChange={(e) => setName(e.target.value)} maxLength={COSMETIC_LIMITS.name} className={inputClass} required />
        </Field>
        <Field label="Descripción (opcional)" hint={`Hasta ${COSMETIC_LIMITS.description} letras.`}>
          <textarea value={description} onChange={(e) => setDescription(e.target.value)} maxLength={COSMETIC_LIMITS.description} rows={2} className={inputClass} />
        </Field>

        {kind === "skin" ? (
          <>
            <CosmeticFileField kind="cover" existingUrl={cosmetic?.cover_url ?? null} value={cover} onChange={setCover} canRemove={skinFiles > 1 || !coverUrl} label="Cover (opcional)" />
            <CosmeticFileField kind="mat" existingUrl={cosmetic?.mat_url ?? null} value={mat} onChange={setMat} canRemove={skinFiles > 1 || !matUrl} label="Mat (opcional)" />
            <p className="text-xs text-muted">Una skin lleva al menos uno de los dos. Al elegirla, un jugador cambia el cover y el mat a la vez: una skin sin mat quita el mat anterior.</p>
          </>
        ) : (
          <CosmeticFileField kind="back" existingUrl={cosmetic?.back_url ?? null} value={back} onChange={setBack} canRemove={false} label="Dorso" />
        )}

        <label className="flex items-center gap-2 text-sm font-semibold text-fg">
          <input type="checkbox" checked={active} onChange={(e) => setActive(e.target.checked)} className="h-4 w-4" />
          Activo
          <span className="text-xs font-normal text-muted">Apagado, no se vende ni se aplica; quien lo tenía lo conserva y vuelve al encenderlo.</span>
        </label>

        {isExtra && (
          <p className="rounded border border-line bg-page px-3 py-2 text-sm text-muted">
            Es el extra sorpresa de «{cosmetic?.extra_of?.[0]?.title}»: lo reciben quienes compren esa legendaria. Cambiarlo allí se hace desde la subpestaña Legendaria.
          </p>
        )}
        <fieldset className="flex flex-col gap-3 rounded border border-line p-3">
          <legend className="px-1 text-sm font-semibold text-fg">En la tienda</legend>
          <Field label="Precio (monedas)" hint="Vacío = solo premio: no se vende, pero lo puedes dar a un jugador o elegirlo como extra de una legendaria.">
            <input inputMode="numeric" value={price} onChange={(e) => setPrice(e.target.value)} className={`${inputClass} max-w-40`} />
          </Field>
          {price.trim() !== "" && (
            <div className="grid gap-3 sm:grid-cols-3">
              <Field label="Stock general" hint="Vacío = sin tope.">
                <input inputMode="numeric" value={stock} onChange={(e) => setStock(e.target.value)} className={inputClass} />
              </Field>
              <Field label="Límite por jugador" hint="Vacío = 1 en total.">
                <input inputMode="numeric" value={limit} onChange={(e) => setLimit(e.target.value)} className={inputClass} />
              </Field>
              <Field label="Período del límite">
                <select value={period} onChange={(e) => setPeriod(e.target.value)} disabled={limit.trim() === ""} className={inputClass}>
                  {COSMETIC_PERIODS.map((p) => (
                    <option key={p} value={p}>
                      {PERIOD_LABELS[p as ShopPeriod]}
                    </option>
                  ))}
                </select>
              </Field>
            </div>
          )}
          {cosmetic?.item && cosmetic.item.purchases > 0 && (
            <p className="text-xs text-muted">Ya tiene {cosmetic.item.purchases} {cosmetic.item.purchases === 1 ? "compra" : "compras"}: si dejas el precio vacío, el artículo se apaga para conservar el historial.</p>
          )}
        </fieldset>

        {cosmetic && <GivePanel cosmetic={cosmetic} />}

        <div className="flex flex-col gap-2">
          <div className="flex flex-wrap gap-2">
            <button type="submit" disabled={pending || !!fileError} className={primaryButton}>
              {pending ? "Guardando…" : "Guardar"}
            </button>
            <button type="button" onClick={onDone} disabled={pending} className={secondaryButton}>
              {cosmetic ? "Cerrar" : "Cancelar"}
            </button>
            {cosmetic && (
              <button type="button" onClick={() => setAsking(true)} disabled={pending} className={dangerButton}>
                Borrar
              </button>
            )}
          </div>
          {notice && <p role="status" className="text-sm font-semibold text-fg">{notice}</p>}
          {error && <p role="alert" className="rounded border border-danger/40 bg-danger/10 px-3 py-2 text-sm font-semibold text-danger">{error}</p>}
        </div>
      </div>

      <StickyPreview>
        <div role="group" aria-label="Fondo de la vista previa" className="flex gap-2">
          {(["claro", "oscuro"] as const).map((t) => (
            <button
              key={t}
              type="button"
              onClick={() => setTone(t)}
              aria-pressed={tone === t}
              className={`min-h-9 flex-1 rounded-full border px-3 text-xs font-semibold ${tone === t ? "border-fg bg-fg text-on-primary-soft" : "border-line-strong bg-surface text-fg"}`}
            >
              {t === "claro" ? "En claro" : "En oscuro"}
            </button>
          ))}
        </div>
        {kind === "skin" ? (
          <div className="mx-auto w-full max-w-[340px]">
            <SkinPreview card={previewCard} coverUrl={coverUrl} matUrl={matUrl} tone={tone} />
          </div>
        ) : (
          <PreviewCardBox>
            <BackPreview backUrl={backUrl} fill />
          </PreviewCardBox>
        )}
        <p className="text-xs text-muted">
          {kind === "skin"
            ? "Una carta real (la carta de ejemplo del juego) con el cover encima; el mat va de fondo con un velo del 60 % para que el texto se lea."
            : "Así se ve el dorso de la carta."}
        </p>
      </StickyPreview>

      {asking && cosmetic && (
        <ConfirmDialog
          message={deleteConfirmText(cosmetic.name, cosmetic.owners, (cosmetic.item?.purchases ?? 0) > 0)}
          confirmLabel="Borrar"
          cancelLabel="Cancelar"
          onConfirm={onDelete}
          onCancel={() => setAsking(false)}
        />
      )}
    </form>
  );
}

function thumbOf(c: AdminCosmetic): string | null {
  return c.preview_url ?? c.back_url ?? c.cover_url ?? c.mat_url ?? null;
}

// «Skins y dorsos»: la lista (activos y apagados), el formulario de cada uno y el de uno nuevo, y el interruptor de
// emergencia que apaga todos los cosméticos.
export function CosmeticsSection({ data, previewCard }: { data: AdminCosmetics; previewCard: PreviewCard | null }) {
  const router = useRouter();
  const [openId, setOpenId] = useState<string | null>(null);
  const [creating, setCreating] = useState(false);
  const [switchError, setSwitchError] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();

  function toggleEnabled() {
    setSwitchError(null);
    startTransition(async () => {
      const res = await setCosmeticsEnabled(!data.enabled);
      if (!res.ok) setSwitchError(res.error);
      else router.refresh();
    });
  }

  return (
    <div className="flex flex-col gap-3">
      <div className="flex flex-wrap items-center justify-between gap-3 rounded-lg border border-line bg-surface px-4 py-3">
        <p className="text-sm text-fg">
          Cosméticos: <strong>{data.enabled ? "encendidos" : "APAGADOS"}</strong>
          <span className="block text-xs text-muted">Interruptor de emergencia: apagado, nada se aplica, no se equipa y la tienda no los vende. No borra nada.</span>
        </p>
        <button type="button" onClick={toggleEnabled} disabled={pending} className={data.enabled ? dangerButton : primaryButton}>
          {data.enabled ? "Apagar todos" : "Encender"}
        </button>
        {switchError && <p role="alert" className="w-full text-sm font-semibold text-danger">{switchError}</p>}
      </div>

      {data.cosmetics.length === 0 && (
        <p className="rounded-lg border border-line bg-surface px-4 py-6 text-center text-sm text-muted">Todavía no hay skins ni dorsos. Crea el primero.</p>
      )}
      <ul className="flex flex-col gap-2">
        {data.cosmetics.map((c) => {
          const isExtra = (c.extra_of?.length ?? 0) > 0;
          const thumb = thumbOf(c);
          return (
            <li key={c.id} className="flex flex-col gap-2">
              <button
                type="button"
                onClick={() => setOpenId(openId === c.id ? null : c.id)}
                aria-expanded={openId === c.id}
                className="flex min-h-14 flex-wrap items-center justify-between gap-x-4 gap-y-1 rounded-lg border border-line bg-surface px-4 py-2 text-left transition-colors hover:border-accent"
              >
                <span className="flex min-w-0 items-center gap-3">
                  <span className="flex h-12 w-10 shrink-0 items-center justify-center overflow-hidden rounded border border-line bg-marca-noche/10">
                    {thumb && (
                      // eslint-disable-next-line @next/next/no-img-element -- imagen del bucket cosmetics
                      <img src={thumb} alt="" className="h-full w-full object-contain" draggable={false} />
                    )}
                  </span>
                  <span className="flex min-w-0 flex-col">
                    <span className="truncate text-sm font-bold text-fg">{c.name}</span>
                    <span className="text-xs text-muted">
                      {KIND_LABEL[c.kind]} · {c.active ? "Activo" : "Apagado"}
                      {c.item ? "" : " · Solo premio"}
                      {isExtra ? ` · Extra de «${c.extra_of?.[0]?.title}»` : ""}
                    </span>
                  </span>
                </span>
                <span className="flex items-center gap-4 text-sm text-fg">
                  <span className="text-xs text-muted">{c.owners} {c.owners === 1 ? "jugador lo tiene" : "jugadores lo tienen"}</span>
                  {c.item && (
                    <span className="font-bold">
                      <CoinAmount amount={c.item.price} />
                    </span>
                  )}
                </span>
              </button>
              {openId === c.id && <CosmeticForm cosmetic={c} onDone={() => setOpenId(null)} previewCard={previewCard} />}
            </li>
          );
        })}
      </ul>

      {creating ? (
        <CosmeticForm cosmetic={null} onDone={() => setCreating(false)} previewCard={previewCard} />
      ) : (
        <button type="button" onClick={() => setCreating(true)} className="min-h-11 self-start rounded border border-line-strong bg-surface px-4 text-sm font-semibold text-fg transition-colors hover:border-accent hover:text-accent">
          Nuevo skin o dorso
        </button>
      )}
    </div>
  );
}
