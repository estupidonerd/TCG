import type { ReactNode } from "react";
import type { ShopLink } from "@/lib/shop/link";

// Ícono de enlace externo (una flecha que sale de un cuadro). Decorativo: el aviso para lectores de
// pantalla va en el texto.
function ExternalIcon() {
  return (
    <svg
      viewBox="0 0 24 24"
      width="20"
      height="20"
      fill="none"
      stroke="currentColor"
      strokeWidth="2.2"
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
      className="shrink-0"
    >
      <path d="M14 4h6v6" />
      <path d="M20 4 10.5 13.5" />
      <path d="M19 14v4a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2h4" />
    </svg>
  );
}

// Morado (accent) y rojo (primary) al pasar el mouse. Compacto: va en la misma fila que el título de la
// Tienda, alineado a la derecha.
const BUTTON_CLASS =
  "inline-flex min-h-11 max-w-full touch-manipulation items-center justify-center gap-2 rounded-xl border-2 border-accent bg-surface px-4 py-1.5 text-sm font-bold text-accent transition-colors hover:border-primary hover:text-primary focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary sm:px-5 sm:text-base";

// Un botón de enlace externo. Con `preview` se dibuja igual pero sin ser un enlace (para la vista previa
// del admin). Abre en una pestaña nueva, sin pasar quién lo abrió (noopener noreferrer).
export function ShopLinkButton({ link, preview = false }: { link: ShopLink; preview?: boolean }) {
  if (preview) {
    return (
      <span className={BUTTON_CLASS} aria-hidden="true">
        <span className="min-w-0 truncate">{link.label}</span>
        <ExternalIcon />
      </span>
    );
  }
  return (
    <a href={link.url} target="_blank" rel="noopener noreferrer" className={BUTTON_CLASS}>
      <span className="min-w-0 truncate">{link.label}</span>
      <ExternalIcon />
      <span className="sr-only"> (se abre en una pestaña nueva)</span>
    </a>
  );
}

// La zona de botones de la Tienda: en la fila del título, alineada a la derecha. Los botones se apilan: los enlaces
// externos y debajo lo que se pase como children («Soy Patreon»). Sin botones no dibuja nada: no deja espacio vacío.
export function ShopLinks({ links, children }: { links: ShopLink[]; children?: ReactNode }) {
  if (links.length === 0 && !children) return null;
  return (
    <div className="flex flex-col items-end gap-2">
      {links.map((link) => (
        <ShopLinkButton key={link.url} link={link} />
      ))}
      {children}
    </div>
  );
}
