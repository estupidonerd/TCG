"use client";

import { useLayoutEffect, useRef, useState, type ReactNode } from "react";
import Link from "next/link";
import { usePathname } from "next/navigation";

// alsoActiveOn: prefijos de otras rutas donde esta opción también cuenta como
// activa (por ejemplo "/mazos/" para crear y editar un mazo).
// dot: algo que va pegado al texto (por ejemplo, un puntico rojo de novedades).
export type SubNavItem = { href: string; label: string; alsoActiveOn?: string[]; dot?: ReactNode };

export function isSubNavItemActive(item: SubNavItem, pathname: string): boolean {
  return pathname === item.href || (item.alsoActiveOn ?? []).some((prefix) => pathname.startsWith(prefix));
}

// Conector corto: tramo vertical, tramo horizontal, espacio hasta la primera
// opción, y cuánto queda separado de la letra de la que cuelga.
const CONNECTOR_HEIGHT = 11;
const CONNECTOR_WIDTH = 13;
const CONNECTOR_GAP = 5;
const CONNECTOR_OFFSET = 2;

// x: dónde baja la línea; shift: cuánto sube el submenú (margen negativo) para
// que la esquina quede a la altura del centro de su texto y la línea arranque
// pegada debajo de la letra.
type Connector = { x: number; shift: number };

// Centro horizontal de la segunda letra del texto de un enlace (para que el
// conector baje justo debajo de ella). Si no se puede medir, un poco a la
// derecha del borde del enlace.
function secondLetterCenter(link: HTMLElement): number {
  const walker = document.createTreeWalker(link, NodeFilter.SHOW_TEXT);
  const text = walker.nextNode() as Text | null;
  if (text && text.length >= 2) {
    const range = document.createRange();
    range.setStart(text, 1);
    range.setEnd(text, 2);
    const rect = range.getBoundingClientRect();
    if (rect.width > 0) return rect.left + rect.width / 2;
  }
  return link.getBoundingClientRect().left + 10;
}

// Menú de segundo renglón, justo debajo del menú principal. Reutilizable para
// cualquier sección con subpestañas (Colección, y después Arcade): todo su
// estilo y el conector viven aquí, no en cada página.
//
// - Opciones en texto un poco más pequeño que el menú principal y de peso
//   normal; las inactivas en gris secundario, la activa en el rojo de los
//   títulos con subrayado de 2 px del mismo rojo. Cada opción es una URL propia
//   y queda marcada en esa ruta (y en las de alsoActiveOn).
// - Conector en forma de L (línea fina gris): baja desde debajo de la segunda
//   letra del enlace padre del menú principal (el que tenga
//   data-nav-href = parentHref) y gira a la derecha hasta la primera opción.
//   Es corto y de medidas fijas (11 px de bajada, 13 px hacia la derecha) con
//   la esquina a la altura del centro del texto del submenú: para eso el
//   submenú sube lo justo (margen negativo) y no queda espacio de más entre
//   los dos renglones. Se mide en el navegador, así que sigue al padre esté
//   donde esté. Si el menú
//   principal se parte en dos renglones y queda otro enlace debajo del padre
//   (pasa en celulares angostos), el conector cruzaría ese enlace: ahí no se
//   dibuja y las opciones arrancan al borde, alineadas con el menú.
// - Si las opciones no caben, se deslizan horizontalmente.
export function SubNav({
  items,
  label,
  parentHref,
}: {
  items: SubNavItem[];
  label: string;
  parentHref?: string;
}) {
  const pathname = usePathname();
  const wrapperRef = useRef<HTMLDivElement>(null);
  const [connector, setConnector] = useState<Connector | null>(null);

  useLayoutEffect(() => {
    const wrapper = wrapperRef.current;
    if (!wrapper || !parentHref) return;

    const measure = () => {
      const link = document.querySelector<HTMLElement>(`[data-nav-href="${parentHref}"]`);
      if (!link) {
        setConnector(null);
        return;
      }
      const linkRect = link.getBoundingClientRect();
      const x = secondLetterCenter(link);
      // ¿Hay otro enlace del menú principal debajo del padre, justo donde
      // bajaría la línea? Entonces no se dibuja.
      const siblings = Array.from(link.parentElement?.children ?? []).filter((el) => el !== link);
      const blocked = siblings.some((el) => {
        const r = el.getBoundingClientRect();
        return r.top > linkRect.top + 2 && r.left <= x + CONNECTOR_WIDTH && r.right >= x;
      });
      if (blocked) {
        setConnector(null);
        return;
      }
      const wrapperRect = wrapper.getBoundingClientRect();
      // Posición natural = la medida menos el margen que tiene aplicado AHORA
      // en pantalla (no el último calculado: puede no haberse pintado aún).
      const appliedMargin = Number.parseFloat(getComputedStyle(wrapper).marginTop) || 0;
      const naturalCenter = wrapperRect.top - appliedMargin + wrapperRect.height / 2;
      const desiredCenter = linkRect.bottom + CONNECTOR_OFFSET + CONNECTOR_HEIGHT;
      // Solo sube (nunca baja el submenú).
      const shift = Math.max(0, naturalCenter - desiredCenter);
      const next = { x: Math.round((x - wrapperRect.left) * 2) / 2, shift: Math.round(shift) };
      setConnector((prev) => (prev && prev.x === next.x && prev.shift === next.shift ? prev : next));
    };

    measure();
    window.addEventListener("resize", measure);
    // Con la fuente de marca ya cargada, las letras cambian de ancho.
    document.fonts?.ready.then(measure).catch(() => {});
    // El encabezado termina de acomodarse después (por ejemplo, cuando aparece
    // el avatar): se vuelve a medir cada vez que cambia de tamaño.
    const observer = typeof ResizeObserver !== "undefined" ? new ResizeObserver(measure) : null;
    if (observer && wrapper.parentElement) observer.observe(wrapper.parentElement);
    return () => {
      window.removeEventListener("resize", measure);
      observer?.disconnect();
    };
  }, [parentHref, pathname]);

  return (
    <div ref={wrapperRef} className="relative" style={{ marginTop: connector ? -connector.shift : 0 }}>
      {connector && (
        <span
          aria-hidden="true"
          className="pointer-events-none absolute border-b border-l border-fg/25"
          style={{
            left: connector.x - 0.5,
            top: `calc(50% - ${CONNECTOR_HEIGHT}px)`,
            height: CONNECTOR_HEIGHT,
            width: CONNECTOR_WIDTH,
          }}
        />
      )}
      <nav
        aria-label={label}
        className="flex gap-x-4 overflow-x-auto whitespace-nowrap text-[13px] font-normal [scrollbar-width:none] sm:text-sm [&::-webkit-scrollbar]:hidden"
        style={{ paddingLeft: connector ? connector.x + CONNECTOR_WIDTH + CONNECTOR_GAP : 0 }}
      >
        {items.map((item) => {
          const active = isSubNavItemActive(item, pathname);
          return (
            <Link
              key={item.href}
              href={item.href}
              aria-current={active ? "page" : undefined}
              className={`inline-flex min-h-7 shrink-0 touch-manipulation items-center ${
                active
                  ? "text-primary underline decoration-primary decoration-2 underline-offset-4"
                  : "text-muted hover:text-fg"
              }`}
            >
              {item.label}
              {item.dot}
            </Link>
          );
        })}
      </nav>
    </div>
  );
}
