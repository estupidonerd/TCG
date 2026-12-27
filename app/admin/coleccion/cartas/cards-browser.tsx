"use client";

import { ADMIN } from "@/lib/admin/routes";
import { VariantMark } from "@/components/cards/variant-mark";
import { SecretMark } from "@/components/cards/secret-mark";
import { useCallback, useEffect, useMemo, useState } from "react";
import Link from "next/link";
import Image from "next/image";
import { useRouter } from "next/navigation";
import { fieldInputClass } from "@/components/admin/form-field";
import { EmptyState } from "@/components/ui/empty-state";
import { RARITIES, RARITY_LABELS, type Rarity } from "@/lib/supabase/types";
import { bulkUpdateCards } from "./actions";
import type { BulkCardChanges } from "./bulk-types";

export type BrowserCard = {
  id: string;
  name: string;
  set_id: string;
  rarity: Rarity;
  image_front_url: string | null;
  is_active: boolean;
  // true si es una carta variante (se marca con ❖).
  isVariant?: boolean;
  // true si es una carta secreta marcada a mano que no es variante (se marca con ✦ rojo).
  isSecret?: boolean;
};

type Option = { id: string; name: string };

// La selección vive en sessionStorage: los filtros del listado recargan la
// página, y así la selección se mantiene sin importar qué filtro esté activo.
const STORAGE_KEY = "tcg_admin_cards_seleccion";
const CONFIRM_ABOVE = 5;

function loadSelection(): Set<string> {
  try {
    const raw = sessionStorage.getItem(STORAGE_KEY);
    const ids = raw ? (JSON.parse(raw) as unknown) : [];
    return new Set(Array.isArray(ids) ? ids.filter((x): x is string => typeof x === "string") : []);
  } catch {
    return new Set();
  }
}

function saveSelection(selected: Set<string>) {
  try {
    sessionStorage.setItem(STORAGE_KEY, JSON.stringify(Array.from(selected)));
  } catch {
    // Sin sessionStorage (modo privado) la selección solo dura mientras no recargues.
  }
}

export function CardsBrowser({
  cards,
  sets,
  traits,
  genres,
  onlySelected,
}: {
  cards: BrowserCard[];
  sets: Option[];
  traits: Option[];
  genres: Option[];
  onlySelected: boolean;
}) {
  const [selected, setSelected] = useState<Set<string>>(() => new Set());
  const [loaded, setLoaded] = useState(false);

  useEffect(() => {
    setSelected(loadSelection());
    setLoaded(true);
  }, []);

  const update = useCallback((next: Set<string>) => {
    setSelected(next);
    saveSelection(next);
  }, []);

  const setNames = useMemo(() => new Map(sets.map((s) => [s.id, s.name])), [sets]);
  const visible = onlySelected ? cards.filter((c) => selected.has(c.id)) : cards;
  const allVisibleSelected = visible.length > 0 && visible.every((c) => selected.has(c.id));

  const toggle = (id: string) => {
    const next = new Set(selected);
    if (next.has(id)) next.delete(id);
    else next.add(id);
    update(next);
  };

  const selectVisible = () => {
    const next = new Set(selected);
    for (const c of visible) next.add(c.id);
    update(next);
  };

  const count = selected.size;
  const countLabel = `${count} ${count === 1 ? "carta seleccionada" : "cartas seleccionadas"}`;

  return (
    // pb: deja espacio para la barra fija de abajo.
    <div className="flex flex-col gap-4 pb-28">
      {onlySelected && (
        <p className="rounded bg-marca-violeta/10 px-3 py-2 text-sm font-semibold text-marca-violeta">
          Mostrando solo las cartas seleccionadas (sin filtros).
        </p>
      )}

      {count > 0 && (
        <BulkEditPanel ids={Array.from(selected)} sets={sets} traits={traits} genres={genres} />
      )}

      <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-3">
        {visible.map((card) => {
          const isSelected = selected.has(card.id);
          return (
            <div
              key={card.id}
              className={`relative flex items-center gap-2 rounded-lg border bg-white p-3 transition-colors ${
                isSelected ? "border-marca-violeta" : "border-marca-noche/10"
              }`}
            >
              <label className="flex shrink-0 cursor-pointer items-center p-1">
                <input
                  type="checkbox"
                  checked={isSelected}
                  onChange={() => toggle(card.id)}
                  aria-label={`Seleccionar ${card.name}`}
                  className="h-5 w-5 accent-marca-violeta"
                />
              </label>
              <Link
                href={`${ADMIN.cartas}/${card.id}`}
                className="flex min-w-0 flex-1 gap-3 hover:text-marca-violeta"
              >
                <div className="relative h-16 w-16 shrink-0 overflow-hidden rounded bg-marca-noche/10">
                  {card.image_front_url && (
                    <Image src={card.image_front_url} alt="" fill sizes="64px" className="object-cover" />
                  )}
                </div>
                <div className="flex min-w-0 flex-col justify-center">
                  <span className="truncate font-semibold text-marca-noche">{card.name}</span>
                  <span className="text-xs text-marca-noche/60">
                    {setNames.get(card.set_id) ?? "—"} · {RARITY_LABELS[card.rarity]}
                    {!card.is_active && " · inactiva"}
                  </span>
                </div>
              </Link>
              {card.isVariant && <VariantMark size="md" className="pointer-events-none absolute right-2.5 top-1" />}
              {card.isSecret && !card.isVariant && (
                <SecretMark size="md" className="pointer-events-none absolute right-2.5 top-1" />
              )}
            </div>
          );
        })}
        {visible.length === 0 && loaded && (
          <div className="col-span-full">
            <EmptyState
              icon="🃏"
              message={onlySelected ? "No tienes cartas seleccionadas." : "No hay cartas con esos filtros."}
              compact
            />
          </div>
        )}
      </div>

      {/* Contador fijo: siempre a la vista, con cualquier filtro. */}
      <div className="fixed inset-x-0 bottom-0 z-30 border-t border-marca-noche/10 bg-white/95 px-4 py-3 backdrop-blur-sm [padding-bottom:max(0.75rem,env(safe-area-inset-bottom))]">
        <div className="mx-auto flex max-w-5xl flex-wrap items-center gap-x-4 gap-y-2">
          <span role="status" className="text-sm font-bold text-marca-noche">
            {countLabel}
          </span>
          <div className="ml-auto flex flex-wrap gap-2">
            {!allVisibleSelected && visible.length > 0 && (
              <button
                type="button"
                onClick={selectVisible}
                className="rounded border border-marca-noche/20 px-3 py-1.5 text-sm font-semibold text-marca-noche hover:bg-marca-noche/5"
              >
                Seleccionar las {visible.length} visibles
              </button>
            )}
            {onlySelected ? (
              <Link
                href={ADMIN.cartas}
                className="rounded border border-marca-violeta px-3 py-1.5 text-sm font-semibold text-marca-violeta hover:bg-marca-violeta/10"
              >
                Ver todas
              </Link>
            ) : (
              count > 0 && (
                <Link
                  href={`${ADMIN.cartas}?sel=1`}
                  className="rounded border border-marca-violeta px-3 py-1.5 text-sm font-semibold text-marca-violeta hover:bg-marca-violeta/10"
                >
                  Ver solo las seleccionadas
                </Link>
              )
            )}
            {count > 0 && (
              <button
                type="button"
                onClick={() => update(new Set())}
                className="rounded border border-marca-rojo px-3 py-1.5 text-sm font-semibold text-marca-rojo hover:bg-marca-rojo/10"
              >
                Limpiar selección
              </button>
            )}
          </div>
        </div>
      </div>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Panel de edición en masa: solo se aplican los campos marcados.
// ---------------------------------------------------------------------------
type FieldKey = "set_id" | "rarity" | "genre_id" | "trait_id" | "is_active" | "is_secret";

const FIELD_LABEL: Record<FieldKey, string> = {
  set_id: "Expansión",
  rarity: "Rareza",
  genre_id: "Género",
  trait_id: "Rasgo",
  is_active: "Activa / Inactiva",
  is_secret: "Secreta",
};

// Ayuda del campo «Secreta» (la misma del editor de una carta).
const SECRET_HELP = "Oculta hasta que un jugador la consiga. No cuenta en los totales ni se puede pedir en intercambios.";

function BulkEditPanel({
  ids,
  sets,
  traits,
  genres,
}: {
  ids: string[];
  sets: Option[];
  traits: Option[];
  genres: Option[];
}) {
  const router = useRouter();
  const [enabled, setEnabled] = useState<Record<FieldKey, boolean>>({
    set_id: false,
    rarity: false,
    genre_id: false,
    trait_id: false,
    is_active: false,
    is_secret: false,
  });
  const [values, setValues] = useState({
    set_id: "",
    rarity: "" as Rarity | "",
    genre_id: "",
    trait_id: "",
    is_active: "" as "activa" | "inactiva" | "",
    is_secret: "" as "si" | "no" | "",
  });
  const [confirming, setConfirming] = useState(false);
  const [pending, setPending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [done, setDone] = useState<string | null>(null);

  const marked = (Object.keys(enabled) as FieldKey[]).filter((k) => enabled[k]);
  const missingValue = marked.find((k) => values[k] === "");

  const changes: BulkCardChanges = {};
  if (enabled.set_id && values.set_id) changes.set_id = values.set_id;
  if (enabled.rarity && values.rarity) changes.rarity = values.rarity;
  if (enabled.is_active && values.is_active) changes.is_active = values.is_active === "activa";
  if (enabled.genre_id && values.genre_id) changes.genre_id = values.genre_id;
  if (enabled.trait_id && values.trait_id) changes.trait_id = values.trait_id;
  if (enabled.is_secret && values.is_secret) changes.is_secret = values.is_secret === "si";

  const summary = marked
    .map((k) => {
      const v = values[k];
      const label =
        k === "set_id"
          ? sets.find((s) => s.id === v)?.name
          : k === "genre_id"
            ? genres.find((g) => g.id === v)?.name
            : k === "trait_id"
              ? traits.find((t) => t.id === v)?.name
              : k === "rarity"
                ? RARITY_LABELS[v as Rarity]
                : k === "is_secret"
                  ? v === "si"
                    ? "Secreta"
                    : "No secreta"
                  : v === "activa"
                    ? "Activa"
                    : "Inactiva";
      return `${FIELD_LABEL[k]}: ${label ?? "—"}`;
    })
    .join(" · ");

  const cardsLabel = `${ids.length} ${ids.length === 1 ? "carta" : "cartas"}`;

  const run = async () => {
    setPending(true);
    setError(null);
    setDone(null);
    try {
      const result = await bulkUpdateCards(ids, changes);
      if (result.error !== undefined) {
        setError(result.error);
      } else {
        setDone(`Listo: se actualizaron ${result.updated} ${result.updated === 1 ? "carta" : "cartas"}.`);
        setConfirming(false);
        router.refresh();
      }
    } catch {
      setError("No se pudo aplicar el cambio. Intenta de nuevo.");
    } finally {
      setPending(false);
    }
  };

  const handleApply = () => {
    if (marked.length === 0 || missingValue) return;
    if (ids.length > CONFIRM_ABOVE) setConfirming(true);
    else void run();
  };

  return (
    <section
      aria-labelledby="edicion-masa"
      className="flex flex-col gap-3 rounded-lg border border-marca-violeta/40 bg-white p-4"
    >
      <h2 id="edicion-masa" className="text-lg">
        Editar {cardsLabel} a la vez
      </h2>
      <p className="text-xs text-marca-noche/60">
        Marca los campos que quieres cambiar. Los que no marques quedan como están en cada carta.
        Poder y el texto de capítulo se editan solo carta por carta.
      </p>

      {/* Tres por fila desde el ancho de un iPad mini (744 px); en pantallas
          más estrechas se acomodan hacia abajo. */}
      <div className="grid gap-3 min-[640px]:grid-cols-2 min-[744px]:grid-cols-3">
        {(Object.keys(FIELD_LABEL) as FieldKey[]).map((key) => (
          <div key={key} className="flex min-w-0 flex-col gap-2 rounded border border-marca-noche/10 p-3">
            <label className="flex cursor-pointer items-center gap-2 text-sm font-semibold text-marca-noche">
              <input
                type="checkbox"
                checked={enabled[key]}
                onChange={(e) => {
                  setEnabled((prev) => ({ ...prev, [key]: e.target.checked }));
                  setConfirming(false);
                  setDone(null);
                }}
                className="h-4 w-4 accent-marca-violeta"
              />
              {FIELD_LABEL[key]}
            </label>
            {enabled[key] && (
              <select
                value={values[key]}
                onChange={(e) => {
                  setValues((prev) => ({ ...prev, [key]: e.target.value }));
                  setConfirming(false);
                  setDone(null);
                }}
                aria-label={`Nuevo valor de ${FIELD_LABEL[key]}`}
                className={fieldInputClass}
              >
                <option value="">Elige…</option>
                {key === "set_id" &&
                  sets.map((s) => (
                    <option key={s.id} value={s.id}>
                      {s.name}
                    </option>
                  ))}
                {key === "genre_id" &&
                  genres.map((g) => (
                    <option key={g.id} value={g.id}>
                      {g.name}
                    </option>
                  ))}
                {key === "trait_id" &&
                  traits.map((t) => (
                    <option key={t.id} value={t.id}>
                      {t.name}
                    </option>
                  ))}
                {key === "rarity" &&
                  RARITIES.map((r) => (
                    <option key={r} value={r}>
                      {RARITY_LABELS[r]}
                    </option>
                  ))}
                {key === "is_active" && (
                  <>
                    <option value="activa">Activa</option>
                    <option value="inactiva">Inactiva</option>
                  </>
                )}
                {key === "is_secret" && (
                  <>
                    <option value="si">Secreta</option>
                    <option value="no">No secreta</option>
                  </>
                )}
              </select>
            )}
            {key === "is_secret" && <p className="text-xs text-marca-noche/60">{SECRET_HELP}</p>}
          </div>
        ))}
      </div>

      {error && (
        <p role="alert" className="rounded border border-marca-rojo/40 bg-marca-rojo/10 px-3 py-2 text-sm text-marca-rojo">
          {error}
        </p>
      )}
      {done && (
        <p role="status" className="rounded bg-marca-violeta/10 px-3 py-2 text-sm font-semibold text-marca-violeta">
          {done}
        </p>
      )}

      {confirming ? (
        <div className="flex flex-col gap-2 rounded border border-marca-rojo/40 bg-marca-rojo/10 p-3">
          <p className="text-sm font-semibold text-marca-rojo">
            Vas a cambiar {cardsLabel}. {summary}. ¿Seguro?
          </p>
          <div className="flex flex-wrap gap-2">
            <button
              type="button"
              onClick={() => void run()}
              disabled={pending}
              className="rounded bg-marca-rojo px-4 py-2 text-sm font-semibold text-marca-claro disabled:opacity-60"
            >
              {pending ? "Aplicando…" : "Sí, aplicar"}
            </button>
            <button
              type="button"
              onClick={() => setConfirming(false)}
              disabled={pending}
              className="rounded border border-marca-noche/20 px-4 py-2 text-sm font-semibold"
            >
              Cancelar
            </button>
          </div>
        </div>
      ) : (
        <div className="flex flex-wrap items-center gap-3">
          <button
            type="button"
            onClick={handleApply}
            disabled={pending || marked.length === 0 || Boolean(missingValue)}
            className="rounded bg-marca-rojo px-4 py-2 text-sm font-semibold text-marca-claro transition-opacity hover:opacity-90 disabled:cursor-not-allowed disabled:opacity-50"
          >
            {pending ? "Aplicando…" : "Aplicar"}
          </button>
          {marked.length === 0 ? (
            <span className="text-xs text-marca-noche/60">Marca al menos un campo.</span>
          ) : missingValue ? (
            <span className="text-xs text-marca-noche/60">
              Elige el valor de {FIELD_LABEL[missingValue]}.
            </span>
          ) : (
            <span className="text-xs text-marca-noche/60">{summary}</span>
          )}
        </div>
      )}
    </section>
  );
}
