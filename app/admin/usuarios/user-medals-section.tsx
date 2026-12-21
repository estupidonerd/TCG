"use client";

import { useCallback, useEffect, useState, useTransition } from "react";
import { fieldInputClass } from "@/components/admin/form-field";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { formatColombiaDay } from "@/lib/utils/colombia-time";
import { getUserMedals, giveMedalToUser, revokeMedalFromUser, type UserMedalsInfo } from "./actions";

// Las medallas de un jugador, dentro de su panel: las que tiene (las manuales se pueden quitar) y un selector con las
// manuales activas que todavía no tiene, con una nota opcional. Si la medalla lleva carta de recompensa, se entrega en
// el mismo momento. Quitar una medalla no quita la carta que dio.
export function UserMedalsSection({ userId }: { userId: string }) {
  const [info, setInfo] = useState<UserMedalsInfo | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [medalId, setMedalId] = useState("");
  const [note, setNote] = useState("");
  const [message, setMessage] = useState<{ ok: boolean; text: string } | null>(null);
  const [revoking, setRevoking] = useState<{ id: string; name: string } | null>(null);
  const [pending, startTransition] = useTransition();

  const load = useCallback(async () => {
    const result = await getUserMedals(userId);
    if (result.ok) {
      setInfo(result.info);
      setLoadError(null);
    } else {
      setLoadError(result.error);
    }
  }, [userId]);

  useEffect(() => {
    void load();
  }, [load]);

  const give = () => {
    if (!medalId) {
      setMessage({ ok: false, text: "Elige una medalla." });
      return;
    }
    const chosen = info?.givable.find((m) => m.id === medalId);
    setMessage(null);
    startTransition(async () => {
      const result = await giveMedalToUser(userId, medalId, note);
      if (result.ok) {
        setMessage({ ok: true, text: chosen?.has_reward_card ? "Medalla otorgada, con su carta de recompensa." : "Medalla otorgada." });
        setMedalId("");
        setNote("");
        await load();
      } else {
        setMessage({ ok: false, text: result.error });
      }
    });
  };

  const revoke = (id: string) => {
    setRevoking(null);
    setMessage(null);
    startTransition(async () => {
      const result = await revokeMedalFromUser(userId, id);
      if (result.ok) {
        setMessage({ ok: true, text: "Medalla quitada. La carta que dio se queda en su colección." });
        await load();
      } else {
        setMessage({ ok: false, text: result.error });
      }
    });
  };

  return (
    <section aria-labelledby="medallas-usuario" className="flex flex-col gap-3 border-t border-marca-noche/10 px-4 py-4 sm:px-5">
      <h3 id="medallas-usuario" className="text-sm font-bold uppercase tracking-wide text-marca-noche/60">
        Medallas
      </h3>

      {loadError && <p className="text-sm text-marca-rojo">{loadError}</p>}
      {!info && !loadError && <p className="text-sm text-marca-noche/60">Cargando…</p>}

      {info && (
        <>
          {info.medals.length === 0 ? (
            <p className="text-sm text-marca-noche/70">Este jugador todavía no tiene medallas.</p>
          ) : (
            <ul className="flex flex-col gap-2">
              {info.medals.map((m) => (
                <li key={m.medal_id} className="flex items-center gap-3 rounded border border-marca-noche/15 p-2">
                  <div className="flex h-10 w-10 shrink-0 items-center justify-center">
                    {m.icon_url ? (
                      // eslint-disable-next-line @next/next/no-img-element -- ícono que sube el admin, sin recorte
                      <img src={m.icon_url} alt="" className="h-full w-full object-contain" />
                    ) : (
                      <span className="text-[10px] text-marca-noche/40">Sin ícono</span>
                    )}
                  </div>
                  <div className="min-w-0 flex-1">
                    <p className="truncate text-sm font-semibold text-marca-noche">
                      {m.name}
                      {!m.is_active && <span className="ml-2 rounded bg-marca-rojo px-1.5 py-0.5 text-[10px] font-bold uppercase text-marca-claro">Desactivada</span>}
                    </p>
                    <p className="text-xs text-marca-noche/60">
                      {m.is_automatic ? "Automática" : "Manual"} · {formatColombiaDay(m.awarded_at)}
                      {m.note ? ` · Nota: ${m.note}` : ""}
                    </p>
                  </div>
                  {!m.is_automatic && (
                    <button
                      type="button"
                      onClick={() => setRevoking({ id: m.medal_id, name: m.name })}
                      disabled={pending}
                      className="shrink-0 rounded border border-marca-rojo/40 px-3 py-1.5 text-xs font-semibold text-marca-rojo hover:bg-marca-rojo/10 disabled:opacity-60"
                    >
                      Quitar
                    </button>
                  )}
                </li>
              ))}
            </ul>
          )}

          <div className="flex flex-col gap-2 rounded border border-marca-noche/15 bg-marca-noche/5 p-3">
            <p className="text-sm font-semibold text-marca-noche">Otorgar una medalla manual</p>
            {info.givable.length === 0 ? (
              <p className="text-xs text-marca-noche/60">No hay medallas manuales activas para otorgar a este jugador.</p>
            ) : (
              <>
                <select value={medalId} onChange={(e) => setMedalId(e.target.value)} className={fieldInputClass} aria-label="Medalla a otorgar">
                  <option value="">Elige una medalla…</option>
                  {info.givable.map((m) => (
                    <option key={m.id} value={m.id}>
                      {m.name}
                      {m.has_reward_card ? " (con carta)" : ""}
                    </option>
                  ))}
                </select>
                <input
                  type="text"
                  value={note}
                  onChange={(e) => setNote(e.target.value)}
                  maxLength={300}
                  placeholder="Nota opcional (un enlace o un comentario)"
                  aria-label="Nota opcional"
                  className={fieldInputClass}
                />
                <button
                  type="button"
                  onClick={give}
                  disabled={pending}
                  className="self-start rounded bg-marca-rojo px-4 py-2 text-sm font-semibold text-marca-claro hover:opacity-90 disabled:opacity-60"
                >
                  {pending ? "Guardando…" : "Otorgar medalla"}
                </button>
              </>
            )}
          </div>
        </>
      )}

      {message && (
        <p role="status" className={`text-sm ${message.ok ? "text-marca-violeta" : "text-marca-rojo"}`}>
          {message.text}
        </p>
      )}

      {revoking && (
        <ConfirmDialog
          message={`¿Quitarle la medalla «${revoking.name}» a este jugador? La carta que dio, si tenía, se queda en su colección.`}
          confirmLabel="Quitar medalla"
          destructive
          onConfirm={() => revoke(revoking.id)}
          onCancel={() => setRevoking(null)}
        />
      )}
    </section>
  );
}
