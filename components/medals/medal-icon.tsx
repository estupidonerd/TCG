// El ícono de una medalla se muestra TAL CUAL es: cuadrado o con el aspect ratio propio del PNG que se suba, con
// object-contain. Sin recorte circular y sin bordes redondeados que lo deformen (regla de las medallas, 1.3).
export function MedalIcon({ src, className = "h-6 w-6" }: { src: string; className?: string }) {
  return (
    // eslint-disable-next-line @next/next/no-img-element -- ícono que sube el admin, de tamaño y forma libres
    <img src={src} alt="" aria-hidden="true" draggable={false} className={`shrink-0 object-contain ${className}`} />
  );
}

// El ícono genérico en gris (medalla de cinta y disco) para quien todavía no tiene ninguna, o cuando la medalla no tiene
// ícono o la consulta falla. Es un ícono nuestro, no el de ninguna medalla: nunca nombra ni cuenta las no ganadas.
export function GenericMedalIcon({ className = "h-6 w-6", tone = "text-fg/30" }: { className?: string; tone?: string }) {
  return (
    <svg viewBox="0 0 24 24" aria-hidden="true" className={`shrink-0 ${tone} ${className}`} fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
      <path d="M8 3l4 6 4-6" />
      <circle cx="12" cy="15" r="5.5" />
      <path d="M12 12.6v4.8M9.6 15h4.8" />
    </svg>
  );
}

// Un ícono de medalla o, si no hay, el genérico.
export function MedalIconOrGeneric({ src, className, tone }: { src: string | null | undefined; className?: string; tone?: string }) {
  return src ? <MedalIcon src={src} className={className} /> : <GenericMedalIcon className={className} tone={tone} />;
}
