"use client";

import { useEffect, useRef, useState } from "react";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { createClient } from "@/lib/supabase/client";
import { ADMIN_HOME, ADMIN_MENUS, adminMenuOf, isAdminActive } from "@/lib/admin/routes";
import { useScrollFade } from "./use-scroll-fade";

// El menú sale de lib/admin/routes.ts: toda pantalla nueva se agrega allí, a un grupo; si no encaja, se pregunta.
const MENU_WIDTH = 200;

function Chevron({ open }: { open: boolean }) {
  return (
    <svg
      aria-hidden="true"
      viewBox="0 0 12 12"
      className={`h-3 w-3 shrink-0 transition-transform motion-reduce:transition-none ${open ? "rotate-180" : ""}`}
    >
      <path d="M2 4l4 4 4-4" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" />
    </svg>
  );
}

// De 744 px (iPad pequeño) hacia abajo se usa el menú de celular; de 745 hacia
// arriba, la barra de escritorio.
export function AdminNav() {
  const pathname = usePathname();
  const activeKey = adminMenuOf(pathname)?.key ?? null;

  const [signingOut, setSigningOut] = useState(false);
  const [openGroup, setOpenGroup] = useState<string | null>(null); // escritorio
  const [mobileOpen, setMobileOpen] = useState(false);
  const [mobileGroup, setMobileGroup] = useState<string | null>(activeKey); // celular (acordeón)

  // Escritorio: dónde cae el desplegable y si el renglón de menús tiene algo sin ver.
  const [menuLeft, setMenuLeft] = useState(0);
  const navRef = useRef<HTMLElement>(null);
  const barRef = useRef<HTMLDivElement>(null);
  const rowRef = useRef<HTMLDivElement>(null);
  const fade = useScrollFade(rowRef);
  const lastTrigger = useRef<HTMLElement | null>(null);

  // Al cambiar de pantalla se cierra todo y el celular abre el grupo activo.
  useEffect(() => {
    setOpenGroup(null);
    setMobileOpen(false);
    setMobileGroup(adminMenuOf(pathname)?.key ?? null);
  }, [pathname]);

  // El grupo en el que se está, a la vista aunque el renglón se deslice.
  useEffect(() => {
    const row = rowRef.current;
    const active = row?.querySelector<HTMLElement>('[data-active="true"]');
    if (!row || !active) return;
    const box = row.getBoundingClientRect();
    const item = active.getBoundingClientRect();
    if (item.right > box.right - 40) row.scrollLeft += item.right - box.right + 40;
    else if (item.left < box.left) row.scrollLeft -= box.left - item.left + 40;
  }, [pathname]);

  // Clic o toque fuera, y Escape.
  useEffect(() => {
    if (openGroup === null && !mobileOpen) return;

    const onPointerDown = (e: PointerEvent) => {
      if (navRef.current && !navRef.current.contains(e.target as Node)) {
        setOpenGroup(null);
        setMobileOpen(false);
      }
    };
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key !== "Escape") return;
      setOpenGroup(null);
      setMobileOpen(false);
      lastTrigger.current?.focus();
    };
    document.addEventListener("pointerdown", onPointerDown);
    document.addEventListener("keydown", onKeyDown);
    return () => {
      document.removeEventListener("pointerdown", onPointerDown);
      document.removeEventListener("keydown", onKeyDown);
    };
  }, [openGroup, mobileOpen]);

  const handleLogout = async () => {
    setSigningOut(true);
    const supabase = createClient();
    await supabase.auth.signOut();
    window.location.href = "/login";
  };

  const logoutLabel = signingOut ? "Cerrando…" : "Cerrar sesión";
  const closeAll = () => {
    setOpenGroup(null);
    setMobileOpen(false);
  };

  const linkBase =
    "touch-manipulation whitespace-nowrap rounded-md px-3 text-sm font-medium transition-colors motion-reduce:transition-none";
  const linkState = (active: boolean) =>
    active
      ? "bg-marca-violeta/10 font-bold text-marca-violeta"
      : "text-marca-noche hover:bg-marca-noche/5 hover:text-marca-violeta";

  return (
    <nav ref={navRef} aria-label="Menú del admin" className="relative border-b border-marca-noche/10 bg-white">
      {/* ---------- Escritorio (745 px o más) ---------- */}
      <div ref={barRef} className="relative mx-auto hidden max-w-5xl items-center gap-x-1 px-4 py-1.5 min-[745px]:flex">
        <span className="mr-2 hidden text-sm font-bold uppercase tracking-wide text-marca-noche/60 min-[900px]:inline">
          Admin
        </span>

        {/* Los menús van en un renglón que se desliza si no caben. El desplegable cuelga de la barra, no del renglón,
            para que no quede recortado; los degradados comparten celda con el renglón. */}
        <div className="grid min-w-0 flex-1 grid-cols-[minmax(0,1fr)]">
          <div
            ref={rowRef}
            onScroll={() => setOpenGroup(null)}
            className="flex min-w-0 gap-x-0.5 overflow-x-auto py-1 [grid-area:1/1] [scrollbar-width:none] [&::-webkit-scrollbar]:hidden"
          >
            <Link
              href={ADMIN_HOME.href}
              onClick={closeAll}
              aria-current={isAdminActive(ADMIN_HOME.href, pathname) ? "page" : undefined}
              className={`${linkBase} flex min-h-10 shrink-0 items-center max-[899px]:px-2 ${linkState(isAdminActive(ADMIN_HOME.href, pathname))}`}
            >
              {ADMIN_HOME.label}
            </Link>

            {ADMIN_MENUS.map((group) => {
              const open = openGroup === group.key;
              const groupActive = activeKey === group.key;
              return (
                <div
                  key={group.key}
                  className="shrink-0"
                  onBlur={(e) => {
                    // Al salir con el teclado del grupo, se cierra.
                    if (open && !e.currentTarget.contains(e.relatedTarget as Node | null)) {
                      setOpenGroup(null);
                    }
                  }}
                >
                  <button
                    type="button"
                    data-active={groupActive}
                    aria-expanded={open}
                    aria-controls={`admin-menu-${group.key}`}
                    onClick={(e) => {
                      lastTrigger.current = e.currentTarget;
                      const bar = barRef.current;
                      if (bar) {
                        const left = e.currentTarget.getBoundingClientRect().left - bar.getBoundingClientRect().left;
                        setMenuLeft(Math.max(8, Math.min(left, bar.clientWidth - MENU_WIDTH)));
                      }
                      setOpenGroup(open ? null : group.key);
                    }}
                    className={`${linkBase} flex min-h-10 items-center gap-1 max-[899px]:px-2 ${linkState(groupActive)} ${open ? "bg-marca-noche/5" : ""}`}
                  >
                    {group.label}
                    <Chevron open={open} />
                  </button>
                  {open && (
                    <ul
                      id={`admin-menu-${group.key}`}
                      style={{ left: menuLeft }}
                      className="absolute z-30 mt-1 min-w-48 rounded-lg border border-marca-noche/10 bg-white p-1 shadow-lg"
                    >
                      {group.items.map((item) => {
                        const active = isAdminActive(item.href, pathname);
                        return (
                          <li key={item.href}>
                            <Link
                              href={item.href}
                              onClick={closeAll}
                              aria-current={active ? "page" : undefined}
                              className={`${linkBase} flex min-h-10 items-center ${linkState(active)}`}
                            >
                              {item.label}
                            </Link>
                          </li>
                        );
                      })}
                    </ul>
                  )}
                </div>
              );
            })}
          </div>
          {(fade === "left" || fade === "both") && (
            <span aria-hidden="true" className="pointer-events-none z-10 w-10 justify-self-start bg-gradient-to-r from-white to-transparent [grid-area:1/1]" />
          )}
          {(fade === "right" || fade === "both") && (
            <span aria-hidden="true" className="pointer-events-none z-10 w-10 justify-self-end bg-gradient-to-l from-white to-transparent [grid-area:1/1]" />
          )}
        </div>

        <button
          type="button"
          onClick={handleLogout}
          disabled={signingOut}
          className="min-h-10 shrink-0 touch-manipulation whitespace-nowrap rounded-md px-3 text-sm font-medium text-marca-rojo hover:underline disabled:opacity-60 max-[899px]:px-2"
        >
          {logoutLabel}
        </button>
      </div>

      {/* ---------- Celular y iPad pequeño (744 px o menos) ---------- */}
      <div className="min-[745px]:hidden">
        <div className="flex items-center gap-2 px-3 py-2">
          <button
            type="button"
            aria-expanded={mobileOpen}
            aria-controls="admin-menu-movil"
            onClick={(e) => {
              lastTrigger.current = e.currentTarget;
              setMobileOpen((v) => !v);
            }}
            className="flex min-h-11 touch-manipulation items-center gap-2 rounded-md px-3 text-sm font-bold uppercase tracking-wide text-marca-noche hover:bg-marca-noche/5"
          >
            <svg aria-hidden="true" viewBox="0 0 20 20" className="h-5 w-5">
              <path
                d={mobileOpen ? "M5 5l10 10M15 5L5 15" : "M3 6h14M3 10h14M3 14h14"}
                fill="none"
                stroke="currentColor"
                strokeWidth="2"
                strokeLinecap="round"
              />
            </svg>
            Admin
          </button>
          <button
            type="button"
            onClick={handleLogout}
            disabled={signingOut}
            className="ml-auto min-h-11 touch-manipulation rounded-md px-3 text-sm font-medium text-marca-rojo hover:underline disabled:opacity-60"
          >
            {logoutLabel}
          </button>
        </div>

        {mobileOpen && (
          <div id="admin-menu-movil" className="border-t border-marca-noche/10 px-3 pb-3 pt-2">
            <Link
              href={ADMIN_HOME.href}
              onClick={closeAll}
              aria-current={isAdminActive(ADMIN_HOME.href, pathname) ? "page" : undefined}
              className={`${linkBase} flex min-h-11 items-center ${linkState(isAdminActive(ADMIN_HOME.href, pathname))}`}
            >
              {ADMIN_HOME.label}
            </Link>

            {ADMIN_MENUS.map((group) => {
              const open = mobileGroup === group.key;
              const groupActive = activeKey === group.key;
              return (
                <div key={group.key}>
                  <button
                    type="button"
                    aria-expanded={open}
                    aria-controls={`admin-menu-movil-${group.key}`}
                    onClick={() => setMobileGroup(open ? null : group.key)}
                    className={`${linkBase} flex min-h-11 w-full items-center justify-between text-left ${
                      groupActive ? "font-bold text-marca-violeta" : "text-marca-noche hover:bg-marca-noche/5"
                    }`}
                  >
                    {group.label}
                    <Chevron open={open} />
                  </button>
                  {open && (
                    <ul
                      id={`admin-menu-movil-${group.key}`}
                      className="mb-1 ml-3 border-l border-marca-noche/10 pl-2"
                    >
                      {group.items.map((item) => {
                        const active = isAdminActive(item.href, pathname);
                        return (
                          <li key={item.href}>
                            <Link
                              href={item.href}
                              onClick={closeAll}
                              aria-current={active ? "page" : undefined}
                              className={`${linkBase} flex min-h-11 items-center ${linkState(active)}`}
                            >
                              {item.label}
                            </Link>
                          </li>
                        );
                      })}
                    </ul>
                  )}
                </div>
              );
            })}
          </div>
        )}
      </div>
    </nav>
  );
}
