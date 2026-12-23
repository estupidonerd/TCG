"use client";

import { useState } from "react";
import Link from "next/link";
import { deleteAccount } from "./actions";

export function DeleteAccountView() {
  const [confirmText, setConfirmText] = useState("");
  const [pending, setPending] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const isConfirmed = confirmText.trim().toLowerCase() === "borrar";

  const handleDelete = async () => {
    setPending(true);
    setError(null);
    try {
      const result = await deleteAccount(confirmText);
      // Si todo sale bien, la acción redirige a la portada y esto no vuelve.
      if (result?.error) {
        setPending(false);
        setError(result.error);
      }
    } catch {
      setPending(false);
      setError("No pudimos eliminar tu cuenta. Vuelve a intentarlo.");
    }
  };

  return (
    <div className="flex flex-col gap-4 rounded-2xl border border-primary/30 bg-surface p-6">
      <h1 className="text-2xl text-primary">Eliminar mi cuenta</h1>

      <p className="text-base font-semibold text-fg">
        Se borrarán tus cartas, mazos, intercambios y todo tu progreso. No se puede deshacer.
      </p>

      <p className="text-sm text-fg/70">
        Los intercambios que ya hiciste con otros jugadores quedan en su historial, pero sin tu
        nombre.
      </p>

      <div className="flex flex-col gap-2">
        <label htmlFor="confirm-delete" className="text-sm font-semibold text-fg">
          Escribe <span className="text-primary">borrar</span> para confirmar
        </label>
        <input
          id="confirm-delete"
          type="text"
          value={confirmText}
          onChange={(event) => setConfirmText(event.target.value)}
          placeholder="borrar"
          autoComplete="off"
          className="rounded-lg border border-line-strong px-4 py-3 text-sm focus:border-primary focus:outline-none"
        />
      </div>

      {error && (
        <p className="rounded border border-danger/40 bg-danger/10 px-3 py-2 text-sm text-danger">
          {error}
        </p>
      )}

      <p className="text-sm text-fg/70">
        Tus datos salen del juego al instante, pero pueden quedar en copias de seguridad. Si quieres que también se borren de
        ahí, escríbenos al correo de privacidad (está en la política).
      </p>

      <div className="flex flex-col gap-2 sm:flex-row">
        <Link
          href="/ajustes"
          className="flex-1 touch-manipulation rounded-xl border border-line-strong px-4 py-3 text-center text-sm font-semibold text-fg"
        >
          Cancelar
        </Link>
        <button
          type="button"
          onClick={handleDelete}
          disabled={!isConfirmed || pending}
          className="flex-1 touch-manipulation rounded-xl bg-primary px-4 py-3 text-sm font-bold text-on-primary transition-opacity hover:opacity-90 disabled:cursor-not-allowed disabled:opacity-40"
        >
          {pending ? "Eliminando…" : "Eliminar mi cuenta"}
        </button>
      </div>
    </div>
  );
}
