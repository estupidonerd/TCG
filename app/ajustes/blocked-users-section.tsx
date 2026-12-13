"use client";

import { useRef, useState } from "react";
import { createClient } from "@/lib/supabase/client";
import { useUser } from "@/components/providers/user-provider";
import { Avatar } from "@/components/ui/avatar";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { EmptyState } from "@/components/ui/empty-state";
import { profileLabel } from "@/lib/utils/profile-label";
import { removeBlocked, restoreBlocked } from "@/lib/settings/blocked";
import type { PublicProfile } from "@/lib/supabase/types";

type BlockedEntry = { blockedId: string; profile: PublicProfile | null };

// Desbloquear es un delete directo por RLS (blocked_users_delete_own): a diferencia de
// bloquear, no tiene efectos secundarios que necesiten una función security definer. NO
// restaura los intercambios que se cancelaron al bloquear, y la otra persona no recibe
// ningún aviso (ni al bloquear ni al desbloquear).
export function BlockedUsersSection({ initialBlockedUsers }: { initialBlockedUsers: BlockedEntry[] }) {
  const { user } = useUser();
  const [blocked, setBlocked] = useState(initialBlockedUsers);
  const [confirming, setConfirming] = useState<BlockedEntry | null>(null);
  const [removingId, setRemovingId] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const busyRef = useRef(false);

  const labelOf = (entry: BlockedEntry) => (entry.profile ? profileLabel(entry.profile) : "este jugador");

  const handleUnblock = async (entry: BlockedEntry) => {
    setConfirming(null);
    if (!user || busyRef.current) return;
    busyRef.current = true;
    setError(null);
    setRemovingId(entry.blockedId);
    const index = blocked.findIndex((b) => b.blockedId === entry.blockedId);
    // Sale de la lista al instante; si el borrado falla, vuelve a su sitio con un aviso.
    setBlocked((prev) => removeBlocked(prev, entry.blockedId));
    const supabase = createClient();
    const { error: deleteError } = await supabase
      .from("blocked_users")
      .delete()
      .eq("blocker_id", user.id)
      .eq("blocked_id", entry.blockedId)
      .select("blocked_id");
    busyRef.current = false;
    setRemovingId(null);
    if (deleteError) {
      setBlocked((prev) => restoreBlocked(prev, entry, index));
      setError(`No se pudo desbloquear a ${labelOf(entry)}. Revisa tu conexión e intenta de nuevo.`);
    }
  };

  return (
    <section aria-labelledby="usuarios-bloqueados" className="flex flex-col gap-3 rounded-xl border border-line bg-surface p-4">
      <div className="flex flex-col gap-1">
        <h2 id="usuarios-bloqueados" className="text-lg font-bold text-fg">
          Usuarios bloqueados
        </h2>
        <p className="text-sm text-muted">
          Quien bloqueas no puede proponerte intercambios. No recibe ningún aviso, ni al bloquearlo ni al desbloquearlo.
        </p>
      </div>

      {error && (
        <p role="alert" className="rounded-lg border border-danger/40 bg-danger/10 px-3 py-2 text-sm font-semibold text-danger">
          {error}
        </p>
      )}

      {blocked.length === 0 ? (
        <EmptyState icon="🛡️" message="No tienes a nadie bloqueado." compact />
      ) : (
        <ul className="flex flex-col gap-2" aria-live="polite">
          {blocked.map((entry) => (
            <li key={entry.blockedId} className="flex items-center gap-3 rounded-lg border border-line px-3 py-2.5">
              <Avatar url={entry.profile?.avatar_url} name={labelOf(entry)} size={40} />
              <span className="min-w-0 flex-1 truncate text-sm font-semibold text-fg">
                {entry.profile ? profileLabel(entry.profile) : "Jugador"}
              </span>
              <button
                type="button"
                onClick={() => setConfirming(entry)}
                disabled={removingId !== null}
                aria-label={`Desbloquear a ${labelOf(entry)}`}
                className="min-h-11 shrink-0 touch-manipulation rounded-full border border-line-strong px-4 text-xs font-semibold text-muted transition-colors hover:border-accent hover:text-accent disabled:opacity-50"
              >
                Desbloquear
              </button>
            </li>
          ))}
        </ul>
      )}

      {confirming && (
        <ConfirmDialog
          message={`¿Desbloquear a ${labelOf(confirming)}? Podrá volver a proponerte intercambios. Los intercambios que se cancelaron cuando lo bloqueaste no se restauran.`}
          confirmLabel="Desbloquear"
          onConfirm={() => void handleUnblock(confirming)}
          onCancel={() => setConfirming(null)}
        />
      )}
    </section>
  );
}
