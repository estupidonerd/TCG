"use client";

import Image from "next/image";
import { useState, useTransition, type FormEvent, type ReactNode } from "react";
import { useRouter } from "next/navigation";
import { CoinAmount } from "@/components/coins/coin-amount";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { isoToColombiaLocal } from "@/lib/shop/admin";
import {
  CLOSE_REMINDER,
  GROUP_LABELS,
  HIDDEN_PRIZE_ANNOUNCE_NOTE,
  NO_CARDS_NO_PRIZE_TEXT,
  PHASE_LABELS,
  SEASON_LIMITS,
  formatDateTime,
  previewNotes,
  type SeasonPhase,
} from "@/lib/seasons/admin";
import type { AdminSeason, LeaderboardRow, WinnersPreview } from "@/lib/seasons/types";
import {
  announceSeason,
  closeSeason,
  createSeason,
  removePrize,
  savePrize,
  saveChestImage,
  setExclusion,
  setSeasonEnd,
  setSeasonOptions,
  updateSeason,
  type SeasonActionResult,
} from "./actions";

const inputClass =
  "w-full rounded border border-line-strong bg-surface px-3 py-2 text-sm text-fg focus:border-accent focus:outline-none";
const primaryButton =
  "min-h-11 rounded bg-primary px-4 py-2 text-sm font-semibold text-on-primary-soft transition-opacity hover:opacity-90 disabled:cursor-not-allowed disabled:opacity-50";
const secondaryButton =
  "min-h-11 rounded border border-line-strong bg-surface px-4 py-2 text-sm font-semibold text-fg transition-colors hover:border-accent hover:text-accent disabled:cursor-not-allowed disabled:opacity-50";
const fileClass =
  "text-sm text-fg file:mr-2 file:min-h-10 file:cursor-pointer file:rounded file:border-0 file:bg-accent file:px-3 file:py-1.5 file:text-sm file:font-semibold file:text-on-primary";

function Field({ label, hint, children }: { label: string; hint?: string; children: ReactNode }) {
  return (
    <label className="flex flex-col gap-1">
      <span className="text-sm font-semibold text-fg">{label}</span>
      {children}
      {hint && <span className="text-xs text-muted">{hint}</span>}
    </label>
  );
}

// Una imagen (con vista previa y «Quitar imagen»): `name` es el campo del archivo; `remove_<name>` el de quitar.
function ImageField({ label, name, current, hint }: { label: string; name: string; current: string | null; hint?: string }) {
  const [preview, setPreview] = useState<string | null>(null);
  return (
    <div className="flex flex-col gap-1.5">
      <Field label={label} hint={hint ?? "WebP, JPG o PNG de hasta 1 MB."}>
        <input
          type="file"
          name={name}
          accept="image/webp,image/jpeg,image/png"
          onChange={(e) => {
            const f = e.target.files?.[0];
            setPreview(f ? URL.createObjectURL(f) : null);
          }}
          className={fileClass}
        />
      </Field>
      {(preview || current) && (
        <div className="flex flex-wrap items-center gap-3">
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img src={preview ?? current ?? ""} alt="" className="h-16 w-auto rounded border border-line object-contain" />
          {current && (
            <label className="flex items-center gap-2 text-sm text-fg">
              <input type="checkbox" name={`remove_${name}`} className="h-4 w-4" /> Quitar imagen
            </label>
          )}
        </div>
      )}
    </div>
  );
}

// Corre una acción del servidor sin dejar pulsar dos veces mientras procesa.
function useRunner(onDone?: () => void) {
  const router = useRouter();
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();
  function run(action: () => Promise<SeasonActionResult>) {
    if (pending) return;
    setError(null);
    setNotice(null);
    startTransition(async () => {
      const res = await action();
      if (!res.ok) {
        setError(res.error);
        return;
      }
      setNotice(res.message ?? "Guardado.");
      router.refresh();
      onDone?.();
    });
  }
  const message = (
    <>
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
    </>
  );
  return { run, pending, message };
}

function formAction(action: (fd: FormData) => Promise<SeasonActionResult>, run: (a: () => Promise<SeasonActionResult>) => void) {
  return (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    const fd = new FormData(event.currentTarget);
    run(() => action(fd));
  };
}

// ---------------------------------------------------------------------------------------------
// Crear una temporada
// ---------------------------------------------------------------------------------------------
export function CreateSeasonForm() {
  const { run, pending, message } = useRunner();
  const [withEnd, setWithEnd] = useState(false);
  return (
    <form onSubmit={formAction(createSeason, run)} className="flex flex-col gap-4 rounded-lg border border-line bg-surface p-4">
      <Field label="Nombre" hint={`Hasta ${SEASON_LIMITS.name} letras.`}>
        <input name="name" required maxLength={SEASON_LIMITS.name} className={inputClass} />
      </Field>
      <ImageField label="Portada (opcional)" name="cover" current={null} />
      <Field label="Inicio (hora de Colombia)" hint="Vacío = ahora mismo.">
        <input type="datetime-local" name="starts_at" className={inputClass} />
      </Field>
      <label className="flex items-center gap-2 text-sm font-semibold text-fg">
        <input type="checkbox" checked={withEnd} onChange={(e) => setWithEnd(e.target.checked)} className="h-4 w-4" />
        Ya tiene fecha de fin
      </label>
      {withEnd ? (
        <div className="flex flex-col gap-4 rounded border border-line p-3">
          <Field label="Fecha de fin (hora de Colombia)">
            <input type="datetime-local" name="ends_at" required className={inputClass} />
          </Field>
          <Field label="Nombre de la temporada siguiente (obligatorio)" hint="Empieza justo cuando termina esta y queda abierta.">
            <input name="next_name" required maxLength={SEASON_LIMITS.name} className={inputClass} />
          </Field>
          <ImageField label="Portada de la siguiente (opcional)" name="next_cover" current={null} />
        </div>
      ) : (
        <p className="text-xs text-muted">Sin fecha de fin, la temporada queda abierta (modo «ritmo»). Podrás ponerle fecha de fin después.</p>
      )}
      {message}
      <button type="submit" disabled={pending} className={`${primaryButton} self-start`}>
        {pending ? "Creando…" : "Crear temporada"}
      </button>
    </form>
  );
}

// ---------------------------------------------------------------------------------------------
// El editor de una temporada: nombre y portada, premio y fecha de fin
// ---------------------------------------------------------------------------------------------
function NameCoverForm({ season }: { season: AdminSeason }) {
  const { run, pending, message } = useRunner();
  return (
    <form onSubmit={formAction(updateSeason, run)} className="flex flex-col gap-3">
      <input type="hidden" name="season_id" value={season.id} />
      <Field label="Nombre">
        <input name="name" defaultValue={season.name} required maxLength={SEASON_LIMITS.name} className={inputClass} />
      </Field>
      <ImageField label="Portada (opcional)" name="cover" current={season.cover_url} />
      {message}
      <button type="submit" disabled={pending} className={`${primaryButton} self-start`}>
        {pending ? "Guardando…" : "Guardar nombre y portada"}
      </button>
    </form>
  );
}

// Los dos interruptores de la temporada, a la vista (sin desplegar nada).
function OptionsForm({ season, locked }: { season: AdminSeason; locked: boolean }) {
  const { run, pending, message } = useRunner();
  const [grant, setGrant] = useState(season.grant_cards);
  const [show, setShow] = useState(season.prize_visible);
  const [asking, setAsking] = useState(false);
  const configured = season.prize_set_at !== null;
  const changed = grant !== season.grant_cards || show !== season.prize_visible;
  const save = () => run(() => setSeasonOptions(season.id, grant, show));

  return (
    <form
      onSubmit={(event) => {
        event.preventDefault();
        if (pending) return;
        // Mostrar el premio no tiene vuelta atrás: se confirma.
        if (show && !season.prize_visible) setAsking(true);
        else save();
      }}
      className="flex flex-col gap-2 rounded border border-line bg-page p-3"
    >
      <label className="flex items-start gap-2 text-sm text-fg">
        <input type="checkbox" checked={grant} disabled={locked} onChange={(e) => setGrant(e.target.checked)} className="mt-0.5 h-4 w-4" />
        <span className="flex flex-col">
          <span className="font-semibold">Entregar cartas al top 10</span>
          <span className="text-xs text-muted">
            Al anunciar: 1.º legendaria; 2.º a 5.º épica, variante o secreta; 6.º a 10.º rara. Se puede cambiar hasta anunciar.
          </span>
        </span>
      </label>
      <label className="flex items-start gap-2 text-sm text-fg">
        <input
          type="checkbox"
          checked={show}
          disabled={locked || season.prize_visible || !configured}
          onChange={(e) => setShow(e.target.checked)}
          className="mt-0.5 h-4 w-4"
        />
        <span className="flex flex-col">
          <span className="font-semibold">Mostrar el premio a los jugadores</span>
          <span className="text-xs text-muted">
            {season.prize_visible
              ? "Ya lo ven. No se puede volver a ocultar."
              : configured
                ? "Aparece en negro para que lo revelen, con el punto rojo. Una vez visible no se puede volver a ocultar."
                : "Primero configura el premio."}
          </span>
        </span>
      </label>
      {!grant && !configured && (
        <p role="note" className="rounded border border-highlight bg-highlight/10 px-3 py-2 text-sm text-fg">
          {NO_CARDS_NO_PRIZE_TEXT}
        </p>
      )}
      {message}
      {!locked && (
        <button type="submit" disabled={pending || !changed} className={`${secondaryButton} self-start`}>
          {pending ? "Guardando…" : "Guardar opciones"}
        </button>
      )}
      {asking && (
        <ConfirmDialog
          message="Los jugadores van a ver que hay premio y lo podrán revelar. No se puede volver a ocultar. ¿Mostrarlo?"
          confirmLabel="Mostrar el premio"
          onConfirm={() => {
            setAsking(false);
            save();
          }}
          onCancel={() => setAsking(false)}
        />
      )}
    </form>
  );
}

function PrizeForm({ season, locked }: { season: AdminSeason; locked: boolean }) {
  const { run, pending, message } = useRunner();
  const [removing, setRemoving] = useState(false);
  const configured = season.prize_set_at !== null;
  const visible = season.prize_visible;
  return (
    <form onSubmit={formAction(savePrize, run)} className="flex flex-col gap-3">
      <input type="hidden" name="season_id" value={season.id} />
      {visible ? (
        <p role="note" className="rounded border border-highlight bg-highlight/10 px-3 py-2 text-sm text-fg">
          <strong>Los jugadores ya lo ven.</strong> Si cambias el texto o la imagen, les vuelve a aparecer como nuevo (con el
          punto rojo). La cantidad de ganadores solo puede subir y el premio no se puede quitar ni ocultar.
        </p>
      ) : (
        <p className="text-xs text-muted">
          Es un premio aparte de las cartas y lo entregas tú. Mientras esté oculto es un borrador: puedes cambiarlo o quitarlo.
          Los jugadores lo ven cuando enciendas «Mostrar el premio a los jugadores», o al anunciar los ganadores.
        </p>
      )}
      <ImageField label="Imagen del premio" name="prize_image" current={season.prize_image_url} />
      <Field label="Texto del premio" hint={`Hasta ${SEASON_LIMITS.prizeText} letras.`}>
        <textarea name="prize_text" defaultValue={season.prize_text ?? ""} rows={3} maxLength={SEASON_LIMITS.prizeText} required className={inputClass} />
      </Field>
      <Field label="Cantidad de ganadores" hint={visible ? `Solo puede subir (ahora es ${season.winners_count}).` : "1 o más."}>
        <input
          name="winners_count"
          inputMode="numeric"
          defaultValue={season.winners_count === null ? "" : String(season.winners_count)}
          required
          className={`${inputClass} max-w-32`}
        />
      </Field>
      {message}
      <button type="submit" disabled={pending || locked} className={`${primaryButton} self-start`}>
        {pending ? "Guardando…" : configured ? "Guardar cambios del premio" : "Configurar el premio"}
      </button>
      {configured && !visible && !locked && (
        <button type="button" disabled={pending} onClick={() => setRemoving(true)} className={`${secondaryButton} self-start`}>
          Quitar el premio
        </button>
      )}
      {removing && (
        <ConfirmDialog
          message="Se borran el texto, la imagen y la cantidad de ganadores de este premio. ¿Quitarlo?"
          confirmLabel="Quitar el premio"
          destructive
          onConfirm={() => {
            setRemoving(false);
            run(() => removePrize(season.id));
          }}
          onCancel={() => setRemoving(false)}
        />
      )}
      {locked && <p className="text-xs text-muted">La temporada ya se anunció: el premio no se puede cambiar.</p>}
    </form>
  );
}

function EndForm({ season, hasNext }: { season: AdminSeason; hasNext: boolean }) {
  const { run, pending, message } = useRunner();
  return (
    <form onSubmit={formAction(setSeasonEnd, run)} className="flex flex-col gap-3">
      <input type="hidden" name="season_id" value={season.id} />
      <Field
        label="Fecha de fin (hora de Colombia)"
        hint={season.ends_at ? "Sirve también para moverla o adelantarla mientras no haya pasado." : "Al ponerla, se crea la temporada siguiente."}
      >
        <input type="datetime-local" name="ends_at" defaultValue={isoToColombiaLocal(season.ends_at)} required className={inputClass} />
      </Field>
      {hasNext ? (
        <p className="text-xs text-muted">La temporada siguiente ya existe: solo se mueve su inicio para que empiece justo cuando termina esta.</p>
      ) : (
        <>
          <Field label="Nombre de la temporada siguiente (obligatorio)" hint="Empieza justo cuando termina esta y queda abierta.">
            <input name="next_name" required maxLength={SEASON_LIMITS.name} className={inputClass} />
          </Field>
          <ImageField label="Portada de la siguiente (opcional)" name="next_cover" current={null} />
        </>
      )}
      {message}
      <button type="submit" disabled={pending} className={`${primaryButton} self-start`}>
        {pending ? "Guardando…" : season.ends_at ? "Mover la fecha de fin" : "Poner fecha de fin"}
      </button>
    </form>
  );
}

function Detail({ title, children, open = false }: { title: string; children: ReactNode; open?: boolean }) {
  return (
    <details open={open} className="rounded border border-line bg-page">
      <summary className="flex min-h-11 cursor-pointer items-center px-3 text-sm font-semibold text-fg">{title}</summary>
      <div className="border-t border-line p-3">{children}</div>
    </details>
  );
}

// ---------------------------------------------------------------------------------------------
// El flujo de cierre: cerrar, vista previa de ganadores, anuncio y publicar
// ---------------------------------------------------------------------------------------------
function CloseFlow({ season, phase, preview }: { season: AdminSeason; phase: SeasonPhase; preview: WinnersPreview | null }) {
  const { run, pending, message } = useRunner();
  // Los avisos de cerrar y de anunciar usan el diálogo de la marca (ConfirmDialog), no el del navegador.
  const [confirming, setConfirming] = useState<{ kind: "close" } | { kind: "announce"; data: FormData } | null>(null);
  if (phase === "anunciada") {
    return (
      <p className="text-sm text-fg">
        Anunciada el {formatDateTime(season.announced_at)}.{season.announcement_text ? ` «${season.announcement_text}»` : ""}
      </p>
    );
  }
  if (phase !== "terminada" && phase !== "cerrada") return null;

  return (
    <div className="flex flex-col gap-4">
      {phase === "terminada" && (
        <div className="flex flex-col gap-2">
          <p className="text-sm text-fg">La temporada ya terminó. Ciérrala para guardar el puesto y la franja finales de cada jugador.</p>
          <button
            type="button"
            disabled={pending}
            onClick={() => setConfirming({ kind: "close" })}
            className={`${primaryButton} self-start`}
          >
            {pending ? "Cerrando…" : "Cerrar temporada"}
          </button>
        </div>
      )}

      {preview && (
        <div className="flex flex-col gap-2">
          <h4 className="text-base font-semibold text-fg">Vista previa de los ganadores</h4>
          <p className="text-xs text-muted">{[...previewNotes(preview), "Se saltan los excluidos y los baneados."].join(" ")}</p>
          {preview.winners.length === 0 ? (
            <p className="text-sm text-muted">Nadie jugó esta temporada: no hay ganadores.</p>
          ) : (
            <div className="overflow-x-auto rounded border border-line bg-surface">
              <table className="w-full text-left text-sm">
                <caption className="sr-only">Ganadores de la temporada</caption>
                <thead className="border-b border-line text-xs uppercase text-muted">
                  <tr>
                    <th scope="col" className="px-3 py-2">Puesto</th>
                    <th scope="col" className="px-3 py-2">Jugador</th>
                    <th scope="col" className="px-3 py-2">Correo</th>
                    <th scope="col" className="px-3 py-2 text-right">Total</th>
                    {preview.grant_cards && <th scope="col" className="px-3 py-2">Carta</th>}
                    {preview.prize_winners > 0 && <th scope="col" className="px-3 py-2">Premio</th>}
                  </tr>
                </thead>
                <tbody>
                  {preview.winners.map((w) => (
                    <tr key={w.user_id} className="border-b border-line last:border-0">
                      <td className="px-3 py-2 font-bold tabular-nums">{w.position}</td>
                      <td className="px-3 py-2">{w.display_name}</td>
                      <td className="whitespace-nowrap px-3 py-2 text-muted">{w.email}</td>
                      <td className="px-3 py-2 text-right tabular-nums"><CoinAmount amount={w.total} /></td>
                      {preview.grant_cards && <td className="px-3 py-2">{w.group ? GROUP_LABELS[w.group] : "No"}</td>}
                      {preview.prize_winners > 0 && <td className="px-3 py-2">{w.custom_prize ? "Sí" : "No"}</td>}
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </div>
      )}

      {phase === "cerrada" && (
        <form
          onSubmit={(event) => {
            event.preventDefault();
            if (pending) return;
            setConfirming({ kind: "announce", data: new FormData(event.currentTarget) });
          }}
          className="flex flex-col gap-3 rounded border border-highlight bg-highlight/10 p-3"
        >
          <input type="hidden" name="season_id" value={season.id} />
          <p className="text-sm font-semibold text-fg">{CLOSE_REMINDER}</p>
          <Field label="Texto del anuncio" hint={`Hasta ${SEASON_LIMITS.announcement} letras. Lo ven los jugadores durante unos días.`}>
            <textarea name="announcement_text" rows={4} maxLength={SEASON_LIMITS.announcement} className={inputClass} />
          </Field>
          <label className="flex items-center gap-2 text-sm text-fg">
            <input type="checkbox" name="show_banner" className="h-4 w-4" /> Poner el banner especial de la temporada
          </label>
          {message}
          <button type="submit" disabled={pending} className={`${primaryButton} self-start`}>
            {pending ? "Anunciando…" : "Anunciar"}
          </button>
        </form>
      )}
      {phase === "terminada" && message}

      {confirming?.kind === "close" && (
        <ConfirmDialog
          message="Al cerrar la temporada se guardan los puestos y las franjas finales. ¿Cerrarla ahora?"
          confirmLabel="Cerrar temporada"
          onConfirm={() => {
            setConfirming(null);
            run(() => closeSeason(season.id));
          }}
          onCancel={() => setConfirming(null)}
        />
      )}
      {confirming?.kind === "announce" && (
        <ConfirmDialog
          message={`Al anunciar se guardan los ganadores y ${
            season.grant_cards ? "se entregan las cartas al top 10" : "no se entrega ninguna carta"
          }.${
            season.prize_set_at && !season.prize_visible ? ` ${HIDDEN_PRIZE_ANNOUNCE_NOTE}` : ""
          } No se puede deshacer. ¿Anunciar ahora?`}
          confirmLabel="Anunciar"
          destructive
          onConfirm={() => {
            const data = confirming.data;
            setConfirming(null);
            run(() => announceSeason(data));
          }}
          onCancel={() => setConfirming(null)}
        />
      )}
    </div>
  );
}

// Una temporada de la lista, con todo lo que se puede hacer con ella.
export function SeasonCard({
  season,
  phase,
  hasNext,
  preview,
}: {
  season: AdminSeason;
  phase: SeasonPhase;
  hasNext: boolean;
  preview: WinnersPreview | null;
}) {
  const canSetEnd = phase === "programada" || phase === "en_curso_abierta" || phase === "en_curso";
  return (
    <li className="flex flex-col gap-3 rounded-lg border border-line bg-surface p-4">
      <div className="flex flex-wrap items-start gap-3">
        {season.cover_url && (
          <div className="relative h-14 w-14 shrink-0 overflow-hidden rounded border border-line">
            <Image src={season.cover_url} alt="" fill sizes="56px" className="object-cover" draggable={false} />
          </div>
        )}
        <div className="min-w-0 flex-1 basis-48">
          <h3 className="break-words text-base font-bold text-fg">{season.name}</h3>
          <p className="text-xs text-muted">
            Del {formatDateTime(season.starts_at)} {season.ends_at ? `al ${formatDateTime(season.ends_at)}` : "(sin fecha de fin)"}
          </p>
          <p className="text-xs text-muted">Cartas al top 10: {season.grant_cards ? "sí" : "no"}.</p>
          <p className="text-xs text-muted">
            Premio personalizado:{" "}
            {season.prize_set_at
              ? `${season.winners_count} ${season.winners_count === 1 ? "ganador" : "ganadores"} · ${season.prize_visible ? "visible" : "oculto"} · ${season.prize_text}`
              : "no tiene"}
          </p>
        </div>
        <span className="rounded-full border border-line-strong px-2.5 py-0.5 text-xs font-bold text-fg">{PHASE_LABELS[phase]}</span>
      </div>

      {(phase === "terminada" || phase === "cerrada" || phase === "anunciada") && (
        <CloseFlow season={season} phase={phase} preview={preview} />
      )}

      <OptionsForm key={`${season.grant_cards}-${season.prize_visible}`} season={season} locked={phase === "anunciada"} />

      <Detail title="Nombre y portada">
        <NameCoverForm season={season} />
      </Detail>
      <Detail title={season.prize_set_at ? "Premio personalizado (configurado)" : "Premio personalizado"}>
        <PrizeForm season={season} locked={phase === "anunciada"} />
      </Detail>
      {canSetEnd && (
        <Detail title={season.ends_at ? "Mover la fecha de fin" : "Poner fecha de fin"}>
          <EndForm season={season} hasNext={hasNext} />
        </Detail>
      )}
    </li>
  );
}

// ---------------------------------------------------------------------------------------------
// El cofre genérico
// ---------------------------------------------------------------------------------------------
export function ChestForm({ current }: { current: string | null }) {
  const { run, pending, message } = useRunner();
  return (
    <form onSubmit={formAction(saveChestImage, run)} className="flex flex-col gap-3 rounded-lg border border-line bg-surface p-4">
      <ImageField label="Imagen del cofre" name="chest" current={current} hint="Se ve mientras una temporada no muestra un premio personalizado. Sin imagen, se usa un emoji. WebP, JPG o PNG de hasta 1 MB." />
      {message}
      <button type="submit" disabled={pending} className={`${primaryButton} self-start`}>
        {pending ? "Guardando…" : "Guardar el cofre"}
      </button>
    </form>
  );
}

// ---------------------------------------------------------------------------------------------
// La lista privada del ranking, con excluir o incluir (con motivo)
// ---------------------------------------------------------------------------------------------
function ExclusionCell({ seasonId, row, closed }: { seasonId: string; row: LeaderboardRow; closed: boolean }) {
  const { run, pending, message } = useRunner();
  const [reason, setReason] = useState("");
  if (closed) return <span className="text-xs text-muted">Cerrada</span>;
  return (
    <div className="flex min-w-48 flex-col gap-1">
      {!row.excluded && (
        <input
          value={reason}
          onChange={(e) => setReason(e.target.value)}
          placeholder="Motivo"
          aria-label={`Motivo para excluir a ${row.display_name ?? "este jugador"}`}
          maxLength={300}
          className={`${inputClass} py-1.5`}
        />
      )}
      <button
        type="button"
        disabled={pending}
        onClick={() => run(() => setExclusion(seasonId, row.user_id, !row.excluded, reason))}
        className={`${secondaryButton} min-h-9 px-3 py-1 text-xs`}
      >
        {pending ? "Guardando…" : row.excluded ? "Incluir de nuevo" : "Excluir"}
      </button>
      {message}
    </div>
  );
}

export function Leaderboard({ seasonId, rows, closed }: { seasonId: string; rows: LeaderboardRow[]; closed: boolean }) {
  return (
    <div className="overflow-x-auto rounded-lg border border-line bg-surface">
      <table className="w-full text-left text-sm">
        <caption className="sr-only">Ranking privado de la temporada</caption>
        <thead className="border-b border-line text-xs uppercase text-muted">
          <tr>
            <th scope="col" className="px-3 py-2">Pos.</th>
            <th scope="col" className="px-3 py-2">Jugador</th>
            <th scope="col" className="px-3 py-2">Correo</th>
            <th scope="col" className="px-3 py-2 text-right">Total</th>
            <th scope="col" className="px-3 py-2">Último</th>
            <th scope="col" className="px-3 py-2">Estado</th>
            <th scope="col" className="px-3 py-2">Acción</th>
          </tr>
        </thead>
        <tbody>
          {rows.length === 0 ? (
            <tr>
              <td colSpan={7} className="px-3 py-4 text-center text-muted">Nadie en esta lista.</td>
            </tr>
          ) : (
            rows.map((row) => (
              <tr key={row.user_id} className="border-b border-line align-top last:border-0">
                <td className="px-3 py-2 font-bold tabular-nums">{row.position ?? "—"}</td>
                <td className="px-3 py-2">{row.display_name}</td>
                <td className="whitespace-nowrap px-3 py-2 text-muted">{row.email}</td>
                <td className="px-3 py-2 text-right tabular-nums"><CoinAmount amount={row.total} /></td>
                <td className="px-3 py-2 text-xs text-muted">{formatDateTime(row.last_earned_at)}</td>
                <td className="px-3 py-2 text-xs">
                  {row.excluded ? (
                    <span className="font-semibold text-danger">Excluido{row.excluded_reason ? `: ${row.excluded_reason}` : ""}</span>
                  ) : row.banned ? (
                    <span className="font-semibold text-danger">Baneado</span>
                  ) : (
                    <span className="text-muted">Cuenta</span>
                  )}
                </td>
                <td className="px-3 py-2"><ExclusionCell seasonId={seasonId} row={row} closed={closed} /></td>
              </tr>
            ))
          )}
        </tbody>
      </table>
    </div>
  );
}
