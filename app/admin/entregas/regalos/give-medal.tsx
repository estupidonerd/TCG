"use client";

import { useCallback, useEffect, useState, useTransition, type FormEvent } from "react";
import Link from "next/link";
import { fieldInputClass } from "@/components/admin/form-field";
import { ErrorMessage, SubmitButton } from "@/components/admin/submit-button";
import { getUserMedals, giveMedalToUser, type UserMedalsInfo } from "@/app/admin/comunidad/usuarios/actions";
import { ADMIN } from "@/lib/admin/routes";

// Dar una medalla manual al jugador elegido. Si lleva carta de recompensa, se entrega en el mismo momento. Quitarlas se
// hace en Usuarios.
export function GiveMedal({ userId, name }: { userId: string; name: string }) {
  const [info, setInfo] = useState<UserMedalsInfo | null>(null);
  const [medalId, setMedalId] = useState("");
  const [note, setNote] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();

  const load = useCallback(async () => {
    const result = await getUserMedals(userId);
    if (result.ok) setInfo(result.info);
    else setError(result.error);
  }, [userId]);

  useEffect(() => {
    void load();
  }, [load]);

  const give = (event: FormEvent) => {
    event.preventDefault();
    setError(null);
    setNotice(null);
    if (!medalId) return setError("Elige una medalla.");
    const chosen = info?.givable.find((m) => m.id === medalId);
    startTransition(async () => {
      const result = await giveMedalToUser(userId, medalId, note);
      if (!result.ok) return setError(result.error);
      setNotice(chosen?.has_reward_card ? "Medalla otorgada, con su carta de recompensa." : "Medalla otorgada.");
      setMedalId("");
      setNote("");
      await load();
    });
  };

  return (
    <div className="flex max-w-lg flex-col gap-3">
      <ErrorMessage message={error} />
      {notice && (
        <p role="status" className="text-sm font-semibold text-marca-violeta">
          {notice}
        </p>
      )}
      {!info ? (
        !error && <p className="text-sm text-muted">Cargando…</p>
      ) : info.givable.length === 0 ? (
        <p className="text-sm text-muted">No hay medallas manuales activas para darle a este jugador.</p>
      ) : (
        <form onSubmit={give} className="flex flex-col gap-3">
          <select value={medalId} onChange={(e) => setMedalId(e.target.value)} className={fieldInputClass} aria-label="Medalla">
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
          <div>
            <SubmitButton pending={pending}>Dar medalla a {name}</SubmitButton>
          </div>
        </form>
      )}
      <p className="text-xs text-muted">
        Para quitar una medalla, ve a{" "}
        <Link href={ADMIN.usuarios} className="font-semibold text-marca-violeta underline underline-offset-4">
          Comunidad &gt; Usuarios
        </Link>
        .
      </p>
    </div>
  );
}
