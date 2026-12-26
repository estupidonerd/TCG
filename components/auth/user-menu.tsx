"use client";

import { useEffect, useRef, useState } from "react";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { useUser } from "@/components/providers/user-provider";
import { useVoteStatus } from "@/components/providers/vote-status-provider";
import { useGiftStatus } from "@/components/providers/gift-status-provider";
import { createClient } from "@/lib/supabase/client";
import { ThemeSwitch } from "@/components/theme/theme-switch";

export function UserMenu() {
  const { user, profile, loading } = useUser();
  const { isOpen: voteOpen, hasVoted } = useVoteStatus();
  const { pendingCount: giftCount } = useGiftStatus();
  const pathname = usePathname();
  const [open, setOpen] = useState(false);
  const [copied, setCopied] = useState(false);
  const [signingOut, setSigningOut] = useState(false);
  const menuRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    function handleClickOutside(event: MouseEvent) {
      if (menuRef.current && !menuRef.current.contains(event.target as Node)) {
        setOpen(false);
      }
    }
    function handleEscape(event: KeyboardEvent) {
      if (event.key === "Escape") setOpen(false);
    }
    document.addEventListener("mousedown", handleClickOutside);
    document.addEventListener("keydown", handleEscape);
    return () => {
      document.removeEventListener("mousedown", handleClickOutside);
      document.removeEventListener("keydown", handleEscape);
    };
  }, []);

  // Nada que mostrar mientras se resuelve la sesión, ni si no hay usuario.
  // En /admin se oculta también: se superponía con AdminNav, y ese panel
  // ya tiene su propio acceso a cerrar sesión.
  if (loading || !user || pathname.startsWith("/admin")) return null;

  const metadata = user.user_metadata as Record<string, unknown> | undefined;
  const displayName =
    profile?.display_name ||
    (metadata?.full_name as string | undefined) ||
    (metadata?.name as string | undefined) ||
    user.email ||
    "Jugador";

  const avatarUrl =
    profile?.avatar_url ||
    (metadata?.avatar_url as string | undefined) ||
    (metadata?.picture as string | undefined) ||
    null;

  const initial = displayName.charAt(0).toUpperCase();
  const voteDot = (voteOpen && !hasVoted) || giftCount > 0;

  const handleCopy = async () => {
    if (!profile?.player_code) return;
    try {
      await navigator.clipboard.writeText(profile.player_code);
      setCopied(true);
      setTimeout(() => setCopied(false), 1500);
    } catch {
      // Clipboard puede fallar por permisos del navegador; no es crítico.
    }
  };

  const handleLogout = async () => {
    setSigningOut(true);
    const supabase = createClient();
    await supabase.auth.signOut();
    window.location.href = "/login";
  };

  return (
    <div ref={menuRef} className="relative">
      {voteDot && (
        // Fuera del botón (que tiene overflow-hidden) para que no se recorte.
        <span
          aria-hidden="true"
          className="pointer-events-none absolute right-0 top-0 z-10 h-3 w-3 rounded-full border-2 border-page bg-primary"
        />
      )}
      <button
        type="button"
        onClick={() => setOpen((value) => !value)}
        aria-expanded={open}
        aria-haspopup="menu"
        aria-label="Menú de usuario"
        className="flex h-11 w-11 items-center justify-center overflow-hidden rounded-full border-2 border-fg bg-accent-solid text-sm font-bold text-on-primary shadow-sm transition-colors hover:border-accent"
      >
        {avatarUrl ? (
          // eslint-disable-next-line @next/next/no-img-element -- avatar remoto (Google), sin necesidad de optimización de next/image
          <img
            src={avatarUrl}
            alt=""
            referrerPolicy="no-referrer"
            className="h-full w-full object-cover"
          />
        ) : (
          <span aria-hidden="true">{initial}</span>
        )}
      </button>

      {open && (
        <div
          role="menu"
          className="absolute right-0 top-full z-50 mt-2 w-64 max-w-[calc(100vw-2rem)] rounded-lg border border-line bg-page p-4 text-left shadow-lg"
        >
          <p className="truncate text-sm font-semibold text-fg">
            {displayName}
          </p>

          {profile?.player_code && (
            <button
              type="button"
              onClick={handleCopy}
              className="mt-3 flex w-full items-center justify-between gap-2 rounded border border-line bg-surface px-3 py-2 text-left transition-colors hover:bg-fg/5"
            >
              <span className="font-mono text-sm tracking-wider text-fg">
                {profile.player_code}
              </span>
              <span className="shrink-0 text-xs font-medium text-accent">
                {copied ? "¡Copiado!" : "Copiar"}
              </span>
            </button>
          )}

          <Link
            href="/ajustes"
            onClick={() => setOpen(false)}
            className="mt-3 block w-full rounded border border-line bg-surface px-3 py-2 text-center text-sm font-semibold text-fg transition-colors hover:bg-fg/5"
          >
            Ajustes
          </Link>

          <Link
            href="/regalos"
            onClick={() => setOpen(false)}
            className="mt-3 flex w-full items-center justify-center gap-2 rounded border border-line bg-surface px-3 py-2 text-center text-sm font-semibold text-fg transition-colors hover:bg-fg/5"
          >
            Regalos
            {giftCount > 0 && (
              <span
                className="inline-flex h-5 min-w-5 items-center justify-center rounded-full bg-primary px-1.5 text-[10px] font-bold text-on-primary"
                aria-label={`${giftCount} ${giftCount === 1 ? "regalo sin abrir" : "regalos sin abrir"}`}
              >
                {giftCount}
              </span>
            )}
          </Link>

          <Link
            href="/ayuda"
            onClick={() => setOpen(false)}
            className="mt-3 block w-full rounded border border-line bg-surface px-3 py-2 text-center text-sm font-semibold text-fg transition-colors hover:bg-fg/5"
          >
            Ayuda
          </Link>

          {voteOpen && (
            <Link
              href="/proximas"
              onClick={() => setOpen(false)}
              className="mt-3 flex w-full items-center justify-center gap-2 rounded border border-line bg-surface px-3 py-2 text-center text-sm font-semibold text-fg transition-colors hover:bg-fg/5"
            >
              Próximas actualizaciones
              {!hasVoted && (
                <span
                  role="img"
                  aria-label="Pendiente de responder"
                  className="h-2 w-2 shrink-0 rounded-full bg-primary"
                />
              )}
            </Link>
          )}

          <div className="mt-3 flex flex-col gap-1">
            <span className="text-xs font-semibold text-muted">Tema</span>
            <ThemeSwitch compact />
          </div>

          <button
            type="button"
            onClick={handleLogout}
            disabled={signingOut}
            className="mt-3 w-full rounded border border-primary px-3 py-2 text-sm font-semibold text-primary transition-colors hover:bg-primary hover:text-on-primary disabled:cursor-not-allowed disabled:opacity-60"
          >
            {signingOut ? "Cerrando sesión…" : "Cerrar sesión"}
          </button>
        </div>
      )}
    </div>
  );
}
