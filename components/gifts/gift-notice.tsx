"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { useUser } from "@/components/providers/user-provider";
import { useGiftStatus } from "@/components/providers/gift-status-provider";
import { usePackOpening } from "@/components/providers/pack-opening-provider";

const SEEN_KEY = "tcg_gift_notice_seen";

// Aviso discreto, una sola vez por sesión del navegador, cuando el jugador
// entra y tiene regalos sin abrir. No molesta en /regalos (ahí ya los ve) ni
// mientras se abre un sobre.
export function GiftNotice() {
  const { user } = useUser();
  const { pendingCount } = useGiftStatus();
  const { isOpeningPack } = usePackOpening();
  const pathname = usePathname();
  const [dismissed, setDismissed] = useState(true);

  useEffect(() => {
    try {
      setDismissed(sessionStorage.getItem(SEEN_KEY) === "1");
    } catch {
      setDismissed(false);
    }
  }, []);

  const hide = () => {
    setDismissed(true);
    try {
      sessionStorage.setItem(SEEN_KEY, "1");
    } catch {
      // Sin sessionStorage (modo privado) el aviso puede repetirse: no es grave.
    }
  };

  if (
    !user ||
    pendingCount === 0 ||
    dismissed ||
    isOpeningPack ||
    pathname.startsWith("/regalos") ||
    pathname.startsWith("/admin") ||
    pathname === "/baneado"
  ) {
    return null;
  }

  return (
    <div
      role="status"
      data-gift-notice=""
      className="flex items-center justify-center gap-3 bg-accent/10 px-4 py-2 text-sm text-fg print:hidden"
    >
      <span>
        Tienes {pendingCount} {pendingCount === 1 ? "regalo sin abrir" : "regalos sin abrir"}.
      </span>
      <Link href="/regalos" onClick={hide} className="font-semibold text-accent underline">
        Ver regalos
      </Link>
      <button
        type="button"
        onClick={hide}
        aria-label="Cerrar aviso"
        className="relative touch-manipulation px-2 text-muted after:absolute after:-inset-3 hover:text-fg"
      >
        ✕
      </button>
    </div>
  );
}
