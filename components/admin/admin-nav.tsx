"use client";

import { useEffect, useRef, useState } from "react";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { createClient } from "@/lib/supabase/client";

type NavItem = { href: string; label: string };
type NavGroup = { key: string; label: string; items: NavItem[] };

// Menú agrupado del admin. Las rutas son las de siempre; esto solo las ordena.
// Toda pantalla nueva del admin se agrega a un grupo de aquí; si no encaja en
// ninguno, se pregunta. Un grupo sin elementos no se muestra, así que lo que
// todavía no existe (Arcade 2.0) simplemente no está en la lista: se suma
// cuando se construya.
const HOME: NavItem = { href: "/admin", label: "Inicio" };

const GROUPS: NavGroup[] = [
  {
    key: "cartas",
    label: "Cartas",
    items: [
      { href: "/admin/cards", label: "Cartas" },
      { href: "/admin/sets", label: "Expansiones" },
      { href: "/admin/packs", label: "Tipos de sobre" },
    ],
  },
  {
    key: "codigos",
    label: "Códigos y regalos",
    items: [
      { href: "/admin/codes", label: "Códigos" },
      { href: "/admin/regalos", label: "Regalos" },
      { href: "/admin/sobres-automaticos", label: "Sobres automáticos" },
    ],
  },
  {
    key: "arcade",
    label: "Arcade",
    items: [
      { href: "/admin/monedas", label: "Monedas" },
      { href: "/admin/podcast", label: "Podcast" },
      { href: "/admin/retos", label: "Banners y pestañas" },
    ],
  },
  {
    key: "comunidad",
    label: "Comunidad",
    items: [
      { href: "/admin/usuarios", label: "Usuarios" },
      { href: "/admin/patreon", label: "Patreon" },
      { href: "/admin/medallas", label: "Medallas" },
      { href: "/admin/titulos", label: "Títulos de medallas" },
      { href: "/admin/feedback", label: "Feedback" },
      { href: "/admin/votos", label: "Votos" },
    ],
  },
  {
    key: "sitio",
    label: "Sitio",
    items: [
      { href: "/admin/portada", label: "Portada" },
      { href: "/admin/ajustes", label: "Ajustes" },
      { href: "/admin/premio-beta", label: "Premio de la beta" },
    ],
  },
];

const VISIBLE_GROUPS = GROUPS.filter((g) => g.items.length > 0);

function isActive(pathname: string, href: string) {
  if (href === "/admin") return pathname === "/admin";
  return pathname === href || pathname.startsWith(`${href}/`);
}

function activeGroupKey(pathname: string) {
  return (
    VISIBLE_GROUPS.find((g) => g.items.some((i) => isActive(pathname, i.href)))?.key ?? null
  );
}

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
  const activeKey = activeGroupKey(pathname);

  const [signingOut, setSigningOut] = useState(false);
  const [openGroup, setOpenGroup] = useState<string | null>(null); // escritorio
  const [mobileOpen, setMobileOpen] = useState(false);
  const [mobileGroup, setMobileGroup] = useState<string | null>(activeKey); // celular (acordeón)

  const navRef = useRef<HTMLElement>(null);
  const lastTrigger = useRef<HTMLElement | null>(null);

  // Al cambiar de pantalla se cierra todo y el celular abre el grupo activo.
  useEffect(() => {
    setOpenGroup(null);
    setMobileOpen(false);
    setMobileGroup(activeGroupKey(pathname));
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
      <div className="mx-auto hidden max-w-5xl items-center gap-x-1 px-4 py-2 min-[745px]:flex">
        <span className="mr-2 hidden text-sm font-bold uppercase tracking-wide text-marca-noche/60 min-[900px]:inline">
          Admin
        </span>

        <Link
          href={HOME.href}
          onClick={closeAll}
          aria-current={isActive(pathname, HOME.href) ? "page" : undefined}
          className={`${linkBase} flex min-h-10 items-center ${linkState(isActive(pathname, HOME.href))}`}
        >
          {HOME.label}
        </Link>

        {VISIBLE_GROUPS.map((group, index) => {
          const open = openGroup === group.key;
          // El último grupo abre hacia la izquierda para no salirse de la pantalla.
          const alignRight = index === VISIBLE_GROUPS.length - 1;
          const groupActive = activeKey === group.key;
          return (
            <div
              key={group.key}
              className="relative"
              onBlur={(e) => {
                // Al salir con el teclado del grupo, se cierra.
                if (open && !e.currentTarget.contains(e.relatedTarget as Node | null)) {
                  setOpenGroup(null);
                }
              }}
            >
              <button
                type="button"
                aria-expanded={open}
                aria-controls={`admin-menu-${group.key}`}
                onClick={(e) => {
                  lastTrigger.current = e.currentTarget;
                  setOpenGroup(open ? null : group.key);
                }}
                className={`${linkBase} flex min-h-10 items-center gap-1.5 ${linkState(groupActive)} ${open ? "bg-marca-noche/5" : ""}`}
              >
                {group.label}
                <Chevron open={open} />
              </button>
              {open && (
                <ul
                  id={`admin-menu-${group.key}`}
                  className={`absolute top-full z-30 mt-1 min-w-48 rounded-lg border border-marca-noche/10 bg-white p-1 shadow-lg ${alignRight ? "right-0" : "left-0"}`}
                >
                  {group.items.map((item) => {
                    const active = isActive(pathname, item.href);
                    return (
                      <li key={item.href}>
                        <Link
                          href={item.href}
                          onClick={closeAll}
                          aria-current={active ? "page" : undefined}
                          className={`${linkBase} flex min-h-10 items-center whitespace-nowrap ${linkState(active)}`}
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

        <button
          type="button"
          onClick={handleLogout}
          disabled={signingOut}
          className="ml-auto min-h-10 touch-manipulation whitespace-nowrap rounded-md px-3 text-sm font-medium text-marca-rojo hover:underline disabled:opacity-60"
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
              href={HOME.href}
              onClick={closeAll}
              aria-current={isActive(pathname, HOME.href) ? "page" : undefined}
              className={`${linkBase} flex min-h-11 items-center ${linkState(isActive(pathname, HOME.href))}`}
            >
              {HOME.label}
            </Link>

            {VISIBLE_GROUPS.map((group) => {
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
                        const active = isActive(pathname, item.href);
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
