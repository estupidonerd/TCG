import Link from "next/link";

// El botón «Nuevo intercambio»: cuadrado, con borde, fondo claro y las flechas ⇄ en rojo (el estilo de los
// botones nuevos del juego). Al pasar el mouse el borde y las flechas pasan a morado. Solo lleva el ícono:
// el nombre va en aria-label y en el título (el mensaje que sale al dejar el mouse encima).
export function NewTradeButton({ href = "/intercambios/nuevo" }: { href?: string }) {
  return (
    <Link
      href={href}
      aria-label="Nuevo intercambio"
      title="Nuevo intercambio"
      className="inline-flex h-12 w-12 shrink-0 touch-manipulation items-center justify-center rounded-xl border-2 border-primary bg-surface text-primary transition-colors hover:border-accent hover:text-accent focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent"
    >
      <svg
        viewBox="0 0 24 24"
        width="26"
        height="26"
        fill="none"
        stroke="currentColor"
        strokeWidth="2.2"
        strokeLinecap="round"
        strokeLinejoin="round"
        aria-hidden="true"
      >
        <path d="M4 8h15" />
        <path d="m15 4 4 4-4 4" />
        <path d="M20 16H5" />
        <path d="m9 12-4 4 4 4" />
      </svg>
    </Link>
  );
}
