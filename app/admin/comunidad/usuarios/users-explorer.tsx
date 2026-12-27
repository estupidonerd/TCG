"use client";

import { ADMIN } from "@/lib/admin/routes";
import { useCallback, useState } from "react";
import Link from "next/link";
import type { AdminUser } from "@/lib/admin/list-users";
import { providerLabel } from "@/lib/auth/providers";
import { formatColombiaDay } from "@/lib/utils/colombia-time";
import { EmptyState } from "@/components/ui/empty-state";
import { banPlayer, unbanPlayer } from "./actions";
import { UserDetailPanel } from "./user-detail-panel";

function formatBannedUntil(bannedUntil: string): string {
  return new Date(`${bannedUntil}T00:00:00Z`).toLocaleDateString("es-CO", {
    day: "numeric",
    month: "short",
    year: "numeric",
    timeZone: "UTC",
  });
}

function pageHref(query: string, page: number): string {
  const params = new URLSearchParams();
  if (query) params.set("q", query);
  if (page > 1) params.set("pagina", String(page));
  const text = params.toString();
  return text ? `${ADMIN.usuarios}?${text}` : ADMIN.usuarios;
}

const pagerClass =
  "touch-manipulation rounded-full border border-marca-noche/20 px-4 py-2 text-sm font-semibold text-marca-noche hover:border-marca-violeta hover:text-marca-violeta";

export function UsersExplorer({
  users: initialUsers,
  total,
  page,
  pageSize,
  query,
}: {
  users: AdminUser[];
  total: number;
  page: number;
  pageSize: number;
  query: string;
}) {
  const [users, setUsers] = useState(initialUsers);
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [banningId, setBanningId] = useState<string | null>(null);
  const [daysInput, setDaysInput] = useState("7");
  const [pendingId, setPendingId] = useState<string | null>(null);
  const [errorById, setErrorById] = useState<Record<string, string>>({});

  const closePanel = useCallback(() => setSelectedId(null), []);
  const selected = users.find((user) => user.id === selectedId) ?? null;

  const handleBan = async (userId: string) => {
    const days = Number(daysInput);
    if (!Number.isInteger(days) || days < 1) {
      setErrorById((prev) => ({ ...prev, [userId]: "Ingresa un número de días válido." }));
      return;
    }
    setPendingId(userId);
    setErrorById((prev) => ({ ...prev, [userId]: "" }));
    try {
      const bannedUntil = await banPlayer(userId, days);
      setUsers((prev) =>
        prev.map((u) => (u.id === userId ? { ...u, banned_until: bannedUntil, is_banned: true } : u)),
      );
      setBanningId(null);
    } catch (err) {
      setErrorById((prev) => ({
        ...prev,
        [userId]: err instanceof Error ? err.message : "No se pudo banear.",
      }));
    } finally {
      setPendingId(null);
    }
  };

  const handleUnban = async (userId: string) => {
    setPendingId(userId);
    setErrorById((prev) => ({ ...prev, [userId]: "" }));
    try {
      await unbanPlayer(userId);
      setUsers((prev) =>
        prev.map((u) => (u.id === userId ? { ...u, banned_until: null, is_banned: false } : u)),
      );
    } catch (err) {
      setErrorById((prev) => ({
        ...prev,
        [userId]: err instanceof Error ? err.message : "No se pudo quitar el baneo.",
      }));
    } finally {
      setPendingId(null);
    }
  };

  const totalPages = Math.max(1, Math.ceil(total / pageSize));
  const from = total === 0 ? 0 : (page - 1) * pageSize + 1;
  const to = Math.min(total, (page - 1) * pageSize + users.length);

  return (
    <div className="flex flex-col gap-4">
      {/* Búsqueda en el servidor: un formulario normal (GET), así funciona también sin JavaScript. */}
      <form action={ADMIN.usuarios} method="get" role="search" className="flex flex-col gap-2 sm:flex-row">
        <label className="min-w-0 flex-1">
          <span className="sr-only">Buscar usuarios</span>
          <input
            type="search"
            name="q"
            defaultValue={query}
            placeholder="Correo, nombre, código de jugador o id…"
            autoComplete="off"
            className="w-full rounded border border-marca-noche/20 bg-white px-4 py-2.5 text-sm focus:border-marca-violeta focus:outline-none"
          />
        </label>
        <div className="flex gap-2">
          <button
            type="submit"
            className="touch-manipulation rounded bg-marca-rojo px-5 py-2.5 text-sm font-semibold text-marca-claro transition-opacity hover:opacity-90"
          >
            Buscar
          </button>
          {query && (
            <Link href={ADMIN.usuarios} className={`${pagerClass} flex items-center whitespace-nowrap`}>
              Limpiar filtros
            </Link>
          )}
        </div>
      </form>

      <p className="text-xs text-marca-noche/60">
        {total === 0
          ? query
            ? "Ningún usuario coincide con la búsqueda."
            : "Todavía no hay usuarios."
          : `Mostrando ${from}-${to} de ${total} usuario${total === 1 ? "" : "s"}${
              query ? ` para «${query}»` : ""
            }. Busca por parte del correo, parte del nombre, código de jugador o id completo.`}
      </p>

      <ul className="flex flex-col gap-2">
        {users.map((user) => {
          const label = user.display_name || user.player_code || "Sin nombre";
          const banned = user.is_banned;
          const bannedLabel =
            banned && user.banned_until ? `Baneado hasta ${formatBannedUntil(user.banned_until)}` : null;

          return (
            <li
              key={user.id}
              className="flex flex-col gap-3 rounded-lg border border-marca-noche/10 bg-white p-3 sm:p-4"
            >
              <div className="flex items-start gap-3">
                <div
                  aria-hidden="true"
                  className="flex h-10 w-10 shrink-0 items-center justify-center rounded-full bg-marca-violeta text-sm font-bold text-white"
                >
                  {label.charAt(0).toUpperCase()}
                </div>
                <button
                  type="button"
                  onClick={() => setSelectedId(user.id)}
                  aria-label={`Ver detalle de ${label}`}
                  className="min-w-0 flex-1 touch-manipulation text-left"
                >
                  <p className="flex flex-wrap items-center gap-x-2 gap-y-1 text-sm font-semibold text-marca-noche">
                    <span className="truncate">{label}</span>
                    {user.is_admin && (
                      <span className="shrink-0 rounded-full bg-marca-violeta/10 px-2 py-0.5 text-[10px] font-bold uppercase text-marca-violeta">
                        Admin
                      </span>
                    )}
                    {bannedLabel && (
                      <span className="shrink-0 rounded-full border border-marca-rojo/40 bg-marca-rojo/10 px-2 py-0.5 text-[10px] font-bold uppercase text-marca-rojo">
                        {bannedLabel}
                      </span>
                    )}
                  </p>
                  <p className="break-all text-xs text-marca-noche/80">
                    {user.email || (
                      <span className="text-marca-noche/50">Sin correo (el método de acceso no lo compartió)</span>
                    )}
                  </p>
                  <p className="mt-1 flex flex-wrap items-center gap-x-3 gap-y-1 text-xs text-marca-noche/60">
                    <span className="flex flex-wrap gap-1">
                      {user.providers.length ? (
                        user.providers.map((provider) => (
                          <span
                            key={provider}
                            className="rounded-full bg-marca-violeta/10 px-2 py-0.5 font-bold text-marca-violeta"
                          >
                            {providerLabel(provider)}
                          </span>
                        ))
                      ) : (
                        <span>Método desconocido</span>
                      )}
                    </span>
                    <span>Creada {formatColombiaDay(user.created_at)}</span>
                    <span>
                      {user.distinct_cards} {user.distinct_cards === 1 ? "carta distinta" : "cartas distintas"} ·{" "}
                      {user.total_copies} {user.total_copies === 1 ? "copia" : "copias"}
                    </span>
                  </p>
                </button>
              </div>

              <div className="flex flex-wrap items-center gap-2 border-t border-marca-noche/5 pt-3">
                <button
                  type="button"
                  onClick={() => setSelectedId(user.id)}
                  className="touch-manipulation rounded-full border border-marca-noche/20 px-3 py-1.5 text-xs font-semibold text-marca-noche hover:border-marca-violeta hover:text-marca-violeta"
                >
                  Ver detalle
                </button>

                {banned ? (
                  <button
                    type="button"
                    onClick={() => handleUnban(user.id)}
                    disabled={pendingId === user.id}
                    className="touch-manipulation rounded-full border border-marca-noche/20 px-3 py-1.5 text-xs font-semibold text-marca-noche hover:border-marca-violeta hover:text-marca-violeta disabled:cursor-not-allowed disabled:opacity-50"
                  >
                    {pendingId === user.id ? "Quitando…" : "Quitar baneo"}
                  </button>
                ) : banningId === user.id ? (
                  <div className="flex items-center gap-1.5">
                    <input
                      type="number"
                      min={1}
                      value={daysInput}
                      onChange={(event) => setDaysInput(event.target.value)}
                      aria-label="Días de baneo"
                      className="w-16 rounded border border-marca-noche/20 px-2 py-1.5 text-xs focus:border-marca-violeta focus:outline-none"
                    />
                    <span className="text-xs text-marca-noche/50">días</span>
                    <button
                      type="button"
                      onClick={() => handleBan(user.id)}
                      disabled={pendingId === user.id}
                      className="touch-manipulation rounded-full bg-marca-rojo px-3 py-1.5 text-xs font-bold text-white disabled:cursor-not-allowed disabled:opacity-50"
                    >
                      {pendingId === user.id ? "…" : "Confirmar"}
                    </button>
                    <button
                      type="button"
                      onClick={() => setBanningId(null)}
                      className="touch-manipulation text-xs font-semibold text-marca-noche/50"
                    >
                      Cancelar
                    </button>
                  </div>
                ) : (
                  <button
                    type="button"
                    onClick={() => {
                      setBanningId(user.id);
                      setDaysInput("7");
                    }}
                    className="touch-manipulation rounded-full border border-marca-rojo/40 px-3 py-1.5 text-xs font-semibold text-marca-rojo transition-colors hover:bg-marca-rojo hover:text-white"
                  >
                    Banear
                  </button>
                )}

                {errorById[user.id] && (
                  <p className="w-full text-xs font-semibold text-marca-rojo">{errorById[user.id]}</p>
                )}
              </div>
            </li>
          );
        })}
      </ul>

      {users.length === 0 && (
        <EmptyState icon="🔍" message="No hay jugadores que coincidan con la búsqueda." compact />
      )}

      {totalPages > 1 && (
        <nav aria-label="Páginas de usuarios" className="flex items-center justify-between gap-3">
          {page > 1 ? (
            <Link href={pageHref(query, page - 1)} className={pagerClass}>
              ← Anterior
            </Link>
          ) : (
            <span />
          )}
          <span className="text-xs text-marca-noche/60">
            Página {page} de {totalPages}
          </span>
          {page < totalPages ? (
            <Link href={pageHref(query, page + 1)} className={pagerClass}>
              Siguiente →
            </Link>
          ) : (
            <span />
          )}
        </nav>
      )}

      {selected && (
        <UserDetailPanel
          user={selected}
          bannedLabel={
            selected.is_banned && selected.banned_until
              ? `Baneado hasta ${formatBannedUntil(selected.banned_until)}`
              : null
          }
          onDeleted={(id) => {
            setUsers((prev) => prev.filter((u) => u.id !== id));
            setSelectedId(null);
          }}
          onClose={closePanel}
        />
      )}
    </div>
  );
}
