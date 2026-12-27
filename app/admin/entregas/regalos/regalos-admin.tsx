"use client";

import { useEffect, useRef, useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { FormField, fieldInputClass } from "@/components/admin/form-field";
import { ErrorMessage, SecondaryButton } from "@/components/admin/submit-button";
import { PlayerSearch } from "@/components/admin/player-search";
import type { PlayerOption } from "@/lib/admin/search-players";
import { formatColombiaDateTime } from "@/lib/utils/colombia-time";
import { RARITY_LABELS } from "@/lib/supabase/types";
import { GiftCardsField, type GiftPickableCard } from "./gift-cards-field";
import { GiftPacksField } from "./gift-packs-field";
import { cancelGiftBatch, getGiftBatchDetail, reviewGift, sendGift } from "./actions";
import type {
  GiftBatchDetail,
  GiftBatchRow,
  GiftCardInput,
  GiftFormInput,
  GiftPackInput,
  GiftReview,
  GiftSendResult,
} from "./types";

const MESSAGE_MAX = 300;
// Tope de destinatarios por regalo, entre jugadores y correos (lo exige la base).
const RECIPIENTS_MAX = 2000;

type Tab = "nuevo" | "enviados";

export function RegalosAdmin({
  cards,
  packTypes,
  batches,
  batchesError,
  initialPlayer,
  player,
}: {
  cards: GiftPickableCard[];
  packTypes: { id: string; name: string }[];
  batches: GiftBatchRow[];
  batchesError: string | null;
  // El jugador con el que se llegó y el elegido arriba ahora.
  initialPlayer: PlayerOption | null;
  player: PlayerOption | null;
}) {
  const [tab, setTab] = useState<Tab>("nuevo");

  return (
    <div className="flex flex-col gap-4">
      <div role="tablist" aria-label="Regalos" className="flex gap-2">
        {(
          [
            ["nuevo", "Nuevo regalo"],
            ["enviados", "Enviados"],
          ] as const
        ).map(([key, label]) => (
          <button
            key={key}
            type="button"
            role="tab"
            aria-selected={tab === key}
            onClick={() => setTab(key)}
            className={`touch-manipulation rounded-full border px-4 py-1.5 text-sm font-semibold transition-colors ${
              tab === key
                ? "border-marca-violeta bg-marca-violeta text-white"
                : "border-marca-noche/20 hover:bg-marca-noche/5"
            }`}
          >
            {label}
          </button>
        ))}
      </div>

      {tab === "nuevo" ? (
        <NewGift cards={cards} packTypes={packTypes} initialPlayer={initialPlayer} player={player} />
      ) : (
        <SentGifts batches={batches} error={batchesError} />
      )}
    </div>
  );
}

// ---------------------------------------------------------------------------
// Pestaña "Nuevo regalo"
// ---------------------------------------------------------------------------
function NewGift({
  cards,
  packTypes,
  initialPlayer,
  player,
}: {
  cards: GiftPickableCard[];
  packTypes: { id: string; name: string }[];
  initialPlayer: PlayerOption | null;
  player: PlayerOption | null;
}) {
  const router = useRouter();
  const [pending, startTransition] = useTransition();
  const [error, setError] = useState<string | null>(null);

  // «Por jugador» y «Por correo» se pueden combinar; «Todos» excluye a las otras dos.
  const [to, setTo] = useState({ players: Boolean(initialPlayer), emails: !initialPlayer, all: false });
  const [emailsText, setEmailsText] = useState("");
  const [players, setPlayers] = useState<PlayerOption[]>(initialPlayer ? [initialPlayer] : []);
  const [playerTerm, setPlayerTerm] = useState("");
  const [giftCards, setGiftCards] = useState<GiftCardInput[]>([]);
  const [giftPacks, setGiftPacks] = useState<GiftPackInput[]>([]);
  const [packTypeId, setPackTypeId] = useState("");
  const [title, setTitle] = useState("");
  const [message, setMessage] = useState("");

  const [review, setReview] = useState<GiftReview | null>(null);
  const [reviewedSnapshot, setReviewedSnapshot] = useState<string | null>(null);
  const [confirmWord, setConfirmWord] = useState("");
  // Una vez que se pulsa "Enviar regalo" queda bloqueado hasta que termine
  // (y después de enviar no hay botón): evita envíos dobles.
  const [sending, setSending] = useState(false);
  // Guardia síncrona: dos toques en el mismo instante leerían `sending` viejo.
  const sendingRef = useRef(false);
  const [sent, setSent] = useState<GiftSendResult | null>(null);
  const [copied, setCopied] = useState(false);

  const input: GiftFormInput = {
    title,
    message,
    packTypeId: packTypeId || null,
    cards: giftCards,
    packs: giftPacks,
    audience: to.all ? "all" : "emails",
    emailsText: to.emails && !to.all ? emailsText : "",
    userIds: to.players && !to.all ? players.map((p) => p.id) : [],
  };
  const uniqueEmails = new Set(input.emailsText.toLowerCase().split(/[\s,;]+/).filter(Boolean)).size;
  const listed = input.userIds.length + uniqueEmails;
  const snapshot = JSON.stringify(input);
  // Si el admin cambia cualquier cosa después de revisar, hay que revisar de nuevo.
  const reviewIsCurrent = review !== null && reviewedSnapshot === snapshot;
  const needsAllWord = to.all && confirmWord.trim() !== "TODOS";

  const reset = () => {
    setTo({ players: false, emails: true, all: false });
    setEmailsText("");
    setPlayers([]);
    setPlayerTerm("");
    setGiftCards([]);
    setGiftPacks([]);
    setPackTypeId("");
    setTitle("");
    setMessage("");
    setReview(null);
    setReviewedSnapshot(null);
    setConfirmWord("");
    sendingRef.current = false;
    setSending(false);
    setSent(null);
    setError(null);
  };

  const handleReview = () => {
    setError(null);
    if (!title.trim()) return setError("Escribe el título interno del regalo.");
    if (giftCards.length === 0 && giftPacks.length === 0) {
      return setError("Elige al menos una carta o un sobre.");
    }
    if (!to.all && !to.players && !to.emails) return setError("Elige a quién enviar el regalo.");
    if (!to.all && listed === 0) {
      return setError(to.players && !to.emails ? "Elige al menos un jugador." : to.players ? "Elige un jugador o pega un correo." : "Pega al menos un correo.");
    }

    startTransition(async () => {
      try {
        const result = await reviewGift(input);
        if ("error" in result) {
          setReview(null);
          setError(result.error);
          return;
        }
        setReview(result);
        setReviewedSnapshot(snapshot);
        setConfirmWord("");
      } catch (err) {
        setReview(null);
        setError(err instanceof Error ? err.message : "Error inesperado.");
      }
    });
  };

  const handleSend = () => {
    if (sendingRef.current || !reviewIsCurrent || needsAllWord) return;
    sendingRef.current = true;
    setSending(true);
    setError(null);
    startTransition(async () => {
      try {
        const result = await sendGift(input, confirmWord);
        if ("error" in result) {
          sendingRef.current = false;
          setSending(false);
          setError(result.error);
          return;
        }
        setSent(result);
        router.refresh();
      } catch (err) {
        sendingRef.current = false;
        setSending(false);
        setError(err instanceof Error ? err.message : "Error inesperado.");
      }
    });
  };

  const copyNotFound = async () => {
    if (!review) return;
    try {
      await navigator.clipboard.writeText(review.not_found.join("\n"));
      setCopied(true);
      setTimeout(() => setCopied(false), 1500);
    } catch {
      // El navegador puede negar el portapapeles; no es crítico.
    }
  };

  if (sent) {
    return (
      <div className="flex flex-col gap-4 rounded-lg border border-marca-violeta/40 bg-marca-violeta/10 p-4">
        <p role="status" className="text-lg font-semibold text-marca-noche">
          Regalo enviado a {sent.recipients_count}{" "}
          {sent.recipients_count === 1 ? "jugador" : "jugadores"}.
        </p>
        {sent.not_found.length > 0 && (
          <div className="flex flex-col gap-1 text-sm">
            <p className="font-semibold text-marca-noche">
              {sent.not_found.length === 1
                ? "No se encontró este correo:"
                : `No se encontraron estos ${sent.not_found.length} correos:`}
            </p>
            <p className="break-all text-marca-noche/70">{sent.not_found.join(", ")}</p>
          </div>
        )}
        <div>
          <button
            type="button"
            onClick={reset}
            className="rounded border border-marca-noche/20 px-4 py-2 text-sm font-semibold hover:bg-marca-noche/5"
          >
            Hacer otro regalo
          </button>
        </div>
      </div>
    );
  }

  return (
    <div className="flex flex-col gap-6">
      <ErrorMessage message={error} />

      <fieldset className="flex flex-col gap-3 rounded-lg border border-marca-noche/10 p-4">
        <legend className="px-1 text-sm font-bold uppercase tracking-wide text-marca-noche/60">
          Destinatarios
        </legend>
        {player && !to.all && !(to.players && players.some((p) => p.id === player.id)) && (
          <div>
            <SecondaryButton
              onClick={() => {
                setTo((current) => ({ ...current, players: true }));
                setPlayers((current) => (current.some((p) => p.id === player.id) ? current : [...current, player]));
              }}
            >
              Agregar a {player.name || player.code} como destinatario
            </SecondaryButton>
          </div>
        )}
        <div className="flex flex-wrap gap-4 text-sm">
          {(
            [
              ["players", "Por jugador"],
              ["emails", "Por correo"],
              ["all", "Todos los jugadores"],
            ] as const
          ).map(([key, label]) => (
            <label key={key} className="flex cursor-pointer items-center gap-2 font-semibold">
              <input
                type="checkbox"
                checked={to[key]}
                onChange={(e) => {
                  const on = e.target.checked;
                  setTo((current) =>
                    key === "all" ? { players: false, emails: false, all: on } : { ...current, all: false, [key]: on },
                  );
                }}
              />
              {label}
            </label>
          ))}
        </div>

        {to.all ? (
          <p className="text-sm text-marca-noche/70">
            Lo recibirán todas las cuentas existentes, menos las baneadas. No se combina con jugadores ni correos.
          </p>
        ) : (
          <p className="text-xs text-marca-noche/60">
            Puedes combinar jugadores y correos: cada cuenta recibe un solo regalo. Tope: {RECIPIENTS_MAX} entre los dos.
          </p>
        )}

        {to.players && (
          <div className="flex flex-col gap-2">
            <PlayerSearch
              term={playerTerm}
              onTermChange={setPlayerTerm}
              onPick={(player) => {
                setPlayers((current) => (current.some((p) => p.id === player.id) ? current : [...current, player]));
                setPlayerTerm("");
              }}
              onError={setError}
              label="Buscar jugador"
              hint="Por nombre, código de jugador o correo."
              showBanned
              exclude={new Set(players.map((p) => p.id))}
            />
            {players.length > 0 && (
              <ul aria-label="Jugadores elegidos" className="flex flex-wrap gap-2">
                {players.map((p) => (
                  <li key={p.id} className="flex items-center gap-2 rounded-full border border-marca-violeta/40 bg-marca-violeta/10 py-1 pl-3 pr-1 text-sm">
                    <span className="font-semibold">{p.name ?? "Sin nombre"}</span>
                    <span className="text-xs text-marca-noche/60">{p.code}</span>
                    {p.banned && (
                      <span className="rounded bg-marca-rojo px-1.5 py-0.5 text-xs font-bold uppercase text-marca-claro">Suspendida</span>
                    )}
                    <button
                      type="button"
                      onClick={() => setPlayers((current) => current.filter((x) => x.id !== p.id))}
                      aria-label={`Quitar a ${p.name ?? p.code}`}
                      className="flex h-6 w-6 items-center justify-center rounded-full font-bold hover:bg-marca-violeta/20"
                    >
                      ×
                    </button>
                  </li>
                ))}
              </ul>
            )}
          </div>
        )}

        {to.emails && (
          <FormField label="Correos" hint="Uno o varios, separados por espacios, comas, punto y coma o saltos de línea.">
            <textarea
              value={emailsText}
              onChange={(e) => setEmailsText(e.target.value)}
              rows={4}
              placeholder="ana@correo.com, beto@correo.com"
              className={fieldInputClass}
            />
          </FormField>
        )}

        {listed > RECIPIENTS_MAX && (
          <p role="alert" className="rounded bg-marca-amarillo/30 px-3 py-2 text-sm font-semibold text-marca-noche">
            Llevas {listed} entre jugadores y correos; el tope es {RECIPIENTS_MAX} por regalo. Quita algunos o haz otro regalo.
          </p>
        )}
      </fieldset>

      <fieldset className="flex flex-col gap-3 rounded-lg border border-marca-noche/10 p-4">
        <legend className="px-1 text-sm font-bold uppercase tracking-wide text-marca-noche/60">
          Cartas fijas
        </legend>
        <GiftCardsField cards={cards} value={giftCards} onChange={setGiftCards} />
      </fieldset>

      <fieldset className="flex flex-col gap-3 rounded-lg border border-marca-noche/10 p-4">
        <legend className="px-1 text-sm font-bold uppercase tracking-wide text-marca-noche/60">
          Sobres que se sortean
        </legend>
        <GiftPacksField packTypes={packTypes} value={giftPacks} onChange={setGiftPacks} />
      </fieldset>

      <fieldset className="flex flex-col gap-4 rounded-lg border border-marca-noche/10 p-4">
        <legend className="px-1 text-sm font-bold uppercase tracking-wide text-marca-noche/60">
          Sobre y mensaje
        </legend>
        <FormField label="Aspecto del sobre" hint="Solo cambia cómo se ve el sobre cerrado; no sortea nada.">
          <select value={packTypeId} onChange={(e) => setPackTypeId(e.target.value)} className={fieldInputClass}>
            <option value="">Genérico</option>
            {packTypes.map((p) => (
              <option key={p.id} value={p.id}>
                {p.name}
              </option>
            ))}
          </select>
        </FormField>
        <FormField label="Título interno" hint="Solo lo ves tú.">
          <input
            type="text"
            value={title}
            onChange={(e) => setTitle(e.target.value)}
            placeholder="Compensación por la caída del 2 de diciembre"
            className={fieldInputClass}
          />
        </FormField>
        <FormField label="Mensaje para el jugador (opcional)" hint={`${message.length}/${MESSAGE_MAX}`}>
          <textarea
            value={message}
            onChange={(e) => setMessage(e.target.value.slice(0, MESSAGE_MAX))}
            maxLength={MESSAGE_MAX}
            rows={3}
            placeholder="Gracias por tu paciencia."
            className={fieldInputClass}
          />
        </FormField>
      </fieldset>

      <div>
        <button
          type="button"
          onClick={handleReview}
          disabled={pending || sending}
          className="rounded border border-marca-violeta px-4 py-2 text-sm font-semibold text-marca-violeta hover:bg-marca-violeta/10 disabled:cursor-not-allowed disabled:opacity-60"
        >
          {pending && !sending ? "Revisando…" : "Revisar"}
        </button>
      </div>

      {review && (
        <section
          aria-live="polite"
          className="flex flex-col gap-3 rounded-lg border border-marca-noche/10 bg-white p-4"
        >
          {!reviewIsCurrent && (
            <p className="rounded bg-marca-amarillo/30 px-3 py-2 text-sm font-semibold text-marca-noche">
              Cambiaste algo después de revisar. Vuelve a pulsar «Revisar».
            </p>
          )}
          <p className="text-lg font-semibold text-marca-noche">
            Lo recibirán {review.recipients_count}{" "}
            {review.recipients_count === 1 ? "jugador" : "jugadores"}.
          </p>

          {review.not_found.length > 0 && (
            <div className="flex flex-col gap-2 rounded border border-marca-rojo/40 bg-marca-rojo/10 p-3 text-sm">
              <p className="font-semibold text-marca-rojo">
                {review.not_found.length === 1
                  ? "No se encontró 1 correo:"
                  : `No se encontraron ${review.not_found.length} correos:`}
              </p>
              <p className="break-all text-marca-noche/80">{review.not_found.join(", ")}</p>
              <div>
                <button
                  type="button"
                  onClick={copyNotFound}
                  className="rounded border border-marca-rojo px-3 py-1 text-xs font-semibold text-marca-rojo hover:bg-marca-rojo/10"
                >
                  {copied ? "¡Copiado!" : "Copiar lista"}
                </button>
              </div>
            </div>
          )}

          {Boolean(review.missing_players) && (
            <p className="rounded bg-marca-amarillo/30 px-3 py-2 text-sm font-semibold text-marca-noche">
              {review.missing_players === 1
                ? "1 de los jugadores elegidos ya no tiene cuenta y no recibirá nada."
                : `${review.missing_players} de los jugadores elegidos ya no tienen cuenta y no recibirán nada.`}
            </p>
          )}

          {review.cards.length > 0 && (
            <div className="flex flex-col gap-1 text-sm">
              <p className="font-semibold text-marca-noche">
                Cartas fijas ({review.cards.length}, {review.total_copies}{" "}
                {review.total_copies === 1 ? "copia" : "copias"} por jugador):
              </p>
              <ul className="flex flex-col gap-1">
                {review.cards.map((c) => (
                  <li key={c.card_id} className="flex justify-between gap-2">
                    <span>
                      {c.name} <span className="text-marca-noche/60">×{c.quantity}</span>
                    </span>
                    <span className="text-xs text-marca-noche/60">{RARITY_LABELS[c.rarity]}</span>
                  </li>
                ))}
              </ul>
            </div>
          )}

          {review.packs.length > 0 && (
            <div className="flex flex-col gap-1 text-sm">
              <p className="font-semibold text-marca-noche">
                Sobres que se sortean ({review.total_packs}{" "}
                {review.total_packs === 1 ? "sobre" : "sobres"} por jugador):
              </p>
              <ul className="flex flex-col gap-1">
                {review.packs.map((p) => (
                  <li key={p.pack_type_id} className="flex justify-between gap-2">
                    <span>
                      {p.name} <span className="text-marca-noche/60">×{p.quantity}</span>
                    </span>
                    <span className="text-xs text-marca-noche/60">
                      {p.cards_count} {p.cards_count === 1 ? "carta" : "cartas"} cada uno
                    </span>
                  </li>
                ))}
              </ul>
              <p className="text-xs text-marca-noche/60">
                Las cartas de estos sobres se sortean cuando el jugador abre el regalo.
              </p>
            </div>
          )}

          {reviewIsCurrent && review.recipients_count > 0 && (
            <div className="flex flex-col gap-3 border-t border-marca-noche/10 pt-3">
              {to.all && (
                <FormField label="Para enviar a todos los jugadores, escribe TODOS">
                  <input
                    type="text"
                    value={confirmWord}
                    onChange={(e) => setConfirmWord(e.target.value)}
                    autoComplete="off"
                    className={fieldInputClass}
                  />
                </FormField>
              )}
              <div>
                <button
                  type="button"
                  onClick={handleSend}
                  disabled={sending || needsAllWord}
                  className="rounded bg-marca-rojo px-4 py-2 text-sm font-semibold text-marca-claro transition-opacity hover:opacity-90 disabled:cursor-not-allowed disabled:opacity-60"
                >
                  {sending ? "Enviando…" : "Enviar regalo"}
                </button>
              </div>
            </div>
          )}
        </section>
      )}
    </div>
  );
}

// ---------------------------------------------------------------------------
// Pestaña "Enviados"
// ---------------------------------------------------------------------------
function SentGifts({ batches, error }: { batches: GiftBatchRow[]; error: string | null }) {
  const [openId, setOpenId] = useState<string | null>(null);

  if (error) {
    return (
      <ErrorMessage message={`No se pudieron cargar los regalos enviados: ${error}`} />
    );
  }
  if (batches.length === 0) {
    return <p className="py-8 text-center text-sm text-marca-noche/50">Todavía no has enviado regalos.</p>;
  }

  return (
    <ul className="flex flex-col gap-3">
      {batches.map((batch) => (
        <li key={batch.id} className="rounded-lg border border-marca-noche/10 bg-white p-4">
          <button
            type="button"
            onClick={() => setOpenId(openId === batch.id ? null : batch.id)}
            aria-expanded={openId === batch.id}
            className="flex w-full flex-col gap-1 text-left"
          >
            <span className="flex flex-wrap items-baseline justify-between gap-2">
              <span className="font-semibold text-marca-noche">{batch.title}</span>
              <span className="text-xs text-marca-noche/50">{formatColombiaDateTime(batch.created_at)}</span>
            </span>
            <span className="text-sm text-marca-noche/70">
              Abiertos {batch.opened} de {batch.recipients_count}
              {batch.cancelled > 0 && ` · ${batch.cancelled} anulados`}
              {batch.audience === "all" && " · a todos los jugadores"}
            </span>
            <span className="text-xs text-marca-noche/60">
              {[
                ...batch.packs.map((p) => `${p.quantity === 1 ? "Sobre" : "Sobres"} ${p.name} ×${p.quantity}`),
                ...batch.cards.map((c) => `${c.name} ×${c.quantity}`),
              ].join(", ")}
            </span>
          </button>
          {openId === batch.id && <BatchDetail batch={batch} />}
        </li>
      ))}
    </ul>
  );
}

function BatchDetail({ batch }: { batch: GiftBatchRow }) {
  const router = useRouter();
  const [pending, startTransition] = useTransition();
  const [detail, setDetail] = useState<GiftBatchDetail | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [confirming, setConfirming] = useState(false);
  const [done, setDone] = useState<number | null>(null);

  // Carga los pendientes al abrir el detalle.
  useEffect(() => {
    let cancelled = false;
    getGiftBatchDetail(batch.id).then(
      (d) => {
        if (!cancelled) setDetail(d);
      },
      (err: unknown) => {
        if (!cancelled) setError(err instanceof Error ? err.message : "Error inesperado.");
      },
    );
    return () => {
      cancelled = true;
    };
  }, [batch.id]);

  const handleCancel = () => {
    setError(null);
    startTransition(async () => {
      try {
        const n = await cancelGiftBatch(batch.id);
        setDone(n);
        setConfirming(false);
        setDetail(await getGiftBatchDetail(batch.id));
        router.refresh();
      } catch (err) {
        setError(err instanceof Error ? err.message : "Error inesperado.");
      }
    });
  };

  return (
    <div className="mt-3 flex flex-col gap-3 border-t border-marca-noche/10 pt-3 text-sm">
      <ErrorMessage message={error} />
      {batch.message && <p className="italic text-marca-noche/70">“{batch.message}”</p>}

      {done !== null && (
        <p role="status" className="font-semibold text-marca-violeta">
          Se anularon {done} {done === 1 ? "regalo" : "regalos"} sin abrir.
        </p>
      )}

      <p className="font-semibold text-marca-noche">
        Sin abrir: {batch.pending}
      </p>

      {!detail && !error && <p className="text-marca-noche/50">Cargando…</p>}
      {detail && detail.pending_players.length > 0 && (
        <ul className="flex max-h-64 flex-col gap-1 overflow-auto rounded border border-marca-noche/10 p-2">
          {detail.pending_players.map((p) => (
            <li key={p.user_id} className="flex flex-wrap justify-between gap-x-3">
              <span className="font-semibold text-marca-noche">{p.display_name ?? "Jugador"}</span>
              <span className="break-all text-xs text-marca-noche/60">
                {p.email ?? "sin correo"}
                {p.player_code && ` · ${p.player_code}`}
              </span>
            </li>
          ))}
        </ul>
      )}
      {detail?.truncated && (
        <p className="text-xs text-marca-noche/50">Se muestran los primeros 200 que no lo han abierto.</p>
      )}

      {batch.pending > 0 && !confirming && (
        <div>
          <button
            type="button"
            onClick={() => setConfirming(true)}
            className="rounded border border-marca-rojo px-3 py-1.5 text-sm font-semibold text-marca-rojo hover:bg-marca-rojo/10"
          >
            Anular los no abiertos
          </button>
        </div>
      )}
      {confirming && (
        <div className="flex flex-col gap-2 rounded border border-marca-rojo/40 bg-marca-rojo/10 p-3">
          <p className="font-semibold text-marca-rojo">
            ¿Seguro? Se anularán {batch.pending} {batch.pending === 1 ? "regalo" : "regalos"} que nadie ha abierto.
            Los ya abiertos no se tocan.
          </p>
          <div className="flex gap-2">
            <button
              type="button"
              onClick={handleCancel}
              disabled={pending}
              className="rounded bg-marca-rojo px-3 py-1.5 text-sm font-semibold text-marca-claro disabled:opacity-60"
            >
              {pending ? "Anulando…" : "Sí, anular"}
            </button>
            <button
              type="button"
              onClick={() => setConfirming(false)}
              disabled={pending}
              className="rounded border border-marca-noche/20 px-3 py-1.5 text-sm font-semibold"
            >
              Cancelar
            </button>
          </div>
        </div>
      )}
    </div>
  );
}
