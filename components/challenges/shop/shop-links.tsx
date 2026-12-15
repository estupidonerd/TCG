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

const BUTTON_CLASS =
  "inline-flex min-h-12 w-full touch-manipulation items-center justify-center gap-2 rounded-xl border-2 border-fg bg-surface px-5 py-2 text-base font-bold text-fg transition-colors hover:border-accent hover:text-accent focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent sm:w-auto sm:min-w-56";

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

// La zona de botones externos de la Tienda, debajo del banner y encima de los artículos. Los botones se
// apilan (uno debajo del otro); hoy solo hay uno y la próxima parte suma otro en esta misma zona. Sin
// botones no dibuja nada: no deja ningún espacio vacío.
export function ShopLinks({ links }: { links: ShopLink[] }) {
  if (links.length === 0) return null;
  return (
    <div className="flex flex-col items-stretch gap-3 sm:items-start">
      {links.map((link) => (
        <ShopLinkButton key={link.url} link={link} />
      ))}
    </div>
  );
}
