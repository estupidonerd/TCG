"use client";

import { useEffect, useRef, useState } from "react";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { useUser } from "@/components/providers/user-provider";
import { useNav } from "@/components/nav/nav-provider";
import { CountBadge } from "@/components/nav/notice-dot";
import { createClient } from "@/lib/supabase/client";
import { PATHS } from "@/lib/nav/routes";
import { ThemeSwitch } from "@/components/theme/theme-switch";

export function UserMenu() {
  const { user, profile, loading } = useUser();
  const { notices } = useNav();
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
  // El avatar avisa de lo que hay dentro del menú: el Buzón.
  const dot = notices.avatar;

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

  const photo = avatarUrl ? (
    // eslint-disable-next-line @next/next/no-img-element -- avatar remoto (Google), sin necesidad de optimización de next/image
    <img src={avatarUrl} alt="" referrerPolicy="no-referrer" className="h-full w-full object-cover" />
  ) : (
    <span aria-hidden="true">{initial}</span>
  );

  const entry =
    "mt-3 flex min-h-11 w-full touch-manipulation items-center justify-center rounded border border-line bg-surface px-3 py-2 text-center text-sm font-semibold text-fg transition-colors hover:bg-fg/5";

  return (
    <div ref={menuRef} className="relative">
      {dot && (
        // Fuera del botón (que tiene overflow-hidden) para que no se recorte. Su texto va en el nombre del botón.
        <span
          aria-hidden="true"
          data-avatar-dot=""
          className="pointer-events-none absolute right-0 top-0 z-10 h-3 w-3 rounded-full border-2 border-page bg-primary"
        />
      )}
      <button
        type="button"
        onClick={() => setOpen((value) => !value)}
        aria-expanded={open}
        aria-haspopup="menu"
        aria-label={dot ? `Menú de usuario. ${dot}` : "Menú de usuario"}
        className="flex h-11 w-11 items-center justify-center overflow-hidden rounded-full border-2 border-fg bg-accent-solid text-sm font-bold text-on-primary shadow-sm transition-colors hover:border-accent"
      >
        {photo}
      </button>

      {open && (
        <div
          role="menu"
          className="absolute right-0 top-full z-50 mt-2 max-h-[calc(100dvh-5rem)] w-64 max-w-[calc(100vw-2rem)] overflow-y-auto rounded-lg border border-line bg-page p-4 text-left shadow-lg"
        >
          <div className="flex items-center gap-3">
            <span className="flex h-12 w-12 shrink-0 items-center justify-center overflow-hidden rounded-full bg-accent-solid text-base font-bold text-on-primary">
              {photo}
            </span>
            <p className="min-w-0 truncate text-sm font-semibold text-fg">{displayName}</p>
          </div>

          {profile?.player_code && (
            <button
              type="button"
              onClick={handleCopy}
              className="mt-3 flex min-h-11 w-full touch-manipulation items-center justify-between gap-2 rounded border border-line bg-surface px-3 py-2 text-left transition-colors hover:bg-fg/5"
            >
              <span className="font-mono text-sm tracking-wider text-fg">{profile.player_code}</span>
              <span className="shrink-0 text-xs font-medium text-accent">{copied ? "¡Copiado!" : "Copiar"}</span>
            </button>
          )}

          <Link href={PATHS.buzon} onClick={() => setOpen(false)} className={entry}>
            Buzón
            {notices.avatar && <CountBadge count={notices.counts.buzon} label={notices.avatar} />}
          </Link>
          <Link href={PATHS.canjear} onClick={() => setOpen(false)} className={entry}>
            Canjear
          </Link>
          <Link href={PATHS.ajustes} onClick={() => setOpen(false)} className={entry}>
            Ajustes
          </Link>

          <div className="mt-3 flex flex-col gap-1">
            <span className="text-xs font-semibold text-muted">Tema</span>
            <ThemeSwitch compact />
          </div>

          <button
            type="button"
            onClick={handleLogout}
            disabled={signingOut}
            className="mt-3 min-h-11 w-full touch-manipulation rounded border border-primary px-3 py-2 text-sm font-semibold text-primary transition-colors hover:bg-primary hover:text-on-primary disabled:cursor-not-allowed disabled:opacity-60"
          >
            {signingOut ? "Cerrando sesión…" : "Cerrar sesión"}
          </button>
        </div>
      )}
    </div>
  );
}
