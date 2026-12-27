"use client";

import { useState } from "react";
import type { AdminUser } from "@/lib/admin/list-users";
import { deletePlayerAccount } from "./actions";

// Sección "Eliminar cuenta" del detalle de un usuario. No se muestra para
// cuentas de administrador (y el servidor también lo rechaza).
export function DeleteAccountSection({
  user,
  onDeleted,
}: {
  user: AdminUser;
  onDeleted: (userId: string) => void;
}) {
  const [open, setOpen] = useState(false);
  const [confirmText, setConfirmText] = useState("");
  const [pending, setPending] = useState(false);
  const [error, setError] = useState<string | null>(null);

  if (user.is_admin) return null;

  // Qué hay que escribir: el correo exacto; sin correo, el código de jugador;
  // sin perfil (quedó a medio borrar), el id. El servidor vuelve a comprobarlo.
  const target = user.email || user.player_code || user.id;
  const targetLabel = user.email
    ? "el correo exacto de la cuenta"
    : user.player_code
      ? "el código de jugador (esta cuenta no tiene correo)"
      : "el id de la cuenta";
  const matches = confirmText.trim().toLowerCase() === target.trim().toLowerCase();

  const handleDelete = async () => {
    if (!matches || pending) return;
    setPending(true);
    setError(null);
    try {
      const result = await deletePlayerAccount(user.id, confirmText);
      if (result.error) {
        setError(result.error);
        setPending(false);
        return;
      }
      onDeleted(user.id);
    } catch {
      setError("No se pudo eliminar la cuenta. Vuelve a intentarlo.");
      setPending(false);
    }
  };

  return (
    <div className="flex flex-col gap-3 border-t border-marca-noche/10 px-4 py-4 sm:px-5">
      {!user.player_code && (
        <p className="rounded border border-marca-amarillo bg-marca-amarillo/20 px-3 py-2 text-sm text-marca-noche">
          Esta cuenta quedó a medio borrar: sus datos ya se borraron, pero sigue existiendo para
          iniciar sesión. Elimínala de nuevo para terminar.
        </p>
      )}

      {!open ? (
        <button
          type="button"
          onClick={() => setOpen(true)}
          className="self-start rounded border border-marca-rojo px-3 py-1.5 text-sm font-semibold text-marca-rojo hover:bg-marca-rojo/10"
        >
          Eliminar cuenta
        </button>
      ) : (
        <div className="flex flex-col gap-2 rounded border border-marca-rojo/40 bg-marca-rojo/10 p-3">
          <p className="text-sm font-semibold text-marca-rojo">
            Se borrarán sus cartas, mazos, intercambios y todo su progreso. No se puede deshacer.
          </p>
          <label className="flex flex-col gap-1 text-sm text-marca-noche">
            Para confirmar, escribe {targetLabel}:
            <input
              type="text"
              value={confirmText}
              onChange={(event) => setConfirmText(event.target.value)}
              autoComplete="off"
              spellCheck={false}
              className="rounded border border-marca-noche/20 bg-white px-3 py-2 text-sm focus:border-marca-rojo focus:outline-none"
            />
          </label>
          {error && (
            <p role="alert" className="text-sm font-semibold text-marca-rojo">
              {error}
            </p>
          )}
          <div className="flex flex-wrap gap-2">
            <button
              type="button"
              onClick={handleDelete}
              disabled={!matches || pending}
              className="rounded bg-marca-rojo px-3 py-1.5 text-sm font-semibold text-marca-claro disabled:cursor-not-allowed disabled:opacity-50"
            >
              {pending ? "Eliminando…" : "Eliminar cuenta para siempre"}
            </button>
            <button
              type="button"
              onClick={() => {
                setOpen(false);
                setConfirmText("");
                setError(null);
              }}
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
