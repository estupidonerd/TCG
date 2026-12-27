"use client";

import Link from "next/link";
import { ADMIN } from "@/lib/admin/routes";
import { useEffect, useRef } from "react";
import type { AdminUser } from "@/lib/admin/list-users";
import { providerLabel } from "@/lib/auth/providers";
import { formatColombiaDateTime } from "@/lib/utils/colombia-time";
import { DeleteAccountSection } from "./delete-account-section";
import { UserMedalsSection } from "./user-medals-section";

function Row({ label, children }: { label: string; children: React.ReactNode }) {
  return (
    <div className="flex flex-col gap-0.5 border-b border-marca-noche/10 py-2.5 last:border-b-0 sm:flex-row sm:gap-4">
      <dt className="shrink-0 text-xs font-bold uppercase tracking-wide text-marca-noche/60 sm:w-40 sm:pt-0.5">
        {label}
      </dt>
      <dd className="min-w-0 break-words text-sm text-marca-noche">{children}</dd>
    </div>
  );
}

// Panel de detalle (datos de solo lectura, medallas y borrado de la cuenta). En celular ocupa casi toda la pantalla desde
// abajo; en escritorio, una ventana centrada. Se cierra con el botón, con Esc o
// tocando fuera.
export function UserDetailPanel({
  user,
  bannedLabel,
  onClose,
  onDeleted,
}: {
  user: AdminUser;
  bannedLabel: string | null;
  onClose: () => void;
  onDeleted: (userId: string) => void;
}) {
  const closeRef = useRef<HTMLButtonElement>(null);

  useEffect(() => {
    closeRef.current?.focus();
    const onKey = (event: KeyboardEvent) => {
      if (event.key === "Escape") onClose();
    };
    document.addEventListener("keydown", onKey);
    const previousOverflow = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    return () => {
      document.removeEventListener("keydown", onKey);
      document.body.style.overflow = previousOverflow;
    };
  }, [onClose]);

  const name = user.display_name || user.player_code || "Sin nombre";

  return (
    <div
      className="fixed inset-0 z-50 flex items-end justify-center bg-marca-noche/60 sm:items-center sm:p-6"
      onClick={onClose}
    >
      <div
        role="dialog"
        aria-modal="true"
        aria-labelledby="detalle-usuario"
        onClick={(event) => event.stopPropagation()}
        className="flex max-h-[92svh] w-full max-w-xl flex-col overflow-hidden rounded-t-2xl bg-white shadow-xl sm:rounded-2xl"
      >
        <div className="flex items-start justify-between gap-3 border-b border-marca-noche/10 px-4 py-3 sm:px-5">
          <div className="min-w-0">
            <h2 id="detalle-usuario" className="truncate text-xl">
              {name}
            </h2>
            <p className="flex flex-wrap items-center gap-2 pt-1">
              {user.is_admin && (
                <span className="rounded-full bg-marca-violeta/10 px-2 py-0.5 text-[10px] font-bold uppercase text-marca-violeta">
                  Admin
                </span>
              )}
              {bannedLabel && (
                <span className="rounded-full border border-marca-rojo/40 bg-marca-rojo/10 px-2 py-0.5 text-[10px] font-bold uppercase text-marca-rojo">
                  {bannedLabel}
                </span>
              )}
            </p>
          </div>
          {user.player_code && (
            <Link
              href={`${ADMIN.regalos}?jugador=${encodeURIComponent(user.player_code)}`}
              className="ml-auto flex min-h-11 shrink-0 items-center rounded-full bg-marca-rojo px-4 text-sm font-semibold text-marca-claro hover:opacity-90"
            >
              Dar algo
            </Link>
          )}
          <button
            ref={closeRef}
            type="button"
            onClick={onClose}
            className="touch-manipulation rounded-full border border-marca-noche/20 px-4 py-2 text-sm font-semibold text-marca-noche hover:border-marca-violeta hover:text-marca-violeta"
          >
            Cerrar
          </button>
        </div>

        <div className="overflow-y-auto">
        <dl className="px-4 py-2 sm:px-5">
          <Row label="Correo">
            {user.email ? (
              <span className="select-all">{user.email}</span>
            ) : (
              <span className="text-marca-noche/70">Este método de acceso no compartió un correo</span>
            )}
          </Row>
          <Row label={user.providers.length > 1 ? "Métodos de acceso" : "Método de acceso"}>
            {user.providers.length ? (
              <span className="flex flex-wrap gap-2">
                {user.providers.map((provider) => (
                  <span
                    key={provider}
                    className="rounded-full bg-marca-violeta/10 px-3 py-1 text-xs font-bold text-marca-violeta"
                  >
                    {providerLabel(provider)}
                  </span>
                ))}
              </span>
            ) : (
              <span className="text-marca-noche/70">No disponible</span>
            )}
          </Row>
          <Row label="Cuenta creada">{formatColombiaDateTime(user.created_at)} (hora de Colombia)</Row>
          <Row label="Último acceso">
            {user.last_sign_in_at ? (
              `${formatColombiaDateTime(user.last_sign_in_at)} (hora de Colombia)`
            ) : (
              <span className="text-marca-noche/70">Nunca</span>
            )}
          </Row>
          <Row label="Cartas">
            {user.distinct_cards} {user.distinct_cards === 1 ? "distinta" : "distintas"} · {user.total_copies}{" "}
            {user.total_copies === 1 ? "copia" : "copias"} en total
          </Row>
          <Row label="Código de jugador">
            <span className="font-mono">{user.player_code ?? "—"}</span>
          </Row>
          <Row label="Id de la cuenta">
            <span className="select-all font-mono text-xs">{user.id}</span>
          </Row>
        </dl>
        <UserMedalsSection userId={user.id} />
        <DeleteAccountSection user={user} onDeleted={onDeleted} />
        </div>
      </div>
    </div>
  );
}
