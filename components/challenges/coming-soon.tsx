// Espacio de contenido de una subpestaña que todavía no tiene nada real.
// Decorativo y tranquilo: dos halos suaves y un destello; la animación solo corre
// si la persona no pidió reducir el movimiento.
export function ComingSoon({ name }: { name: string }) {
  return (
    <section
      aria-label={`${name}: muy pronto`}
      className="relative isolate flex flex-col items-center gap-4 overflow-hidden rounded-2xl border border-line bg-surface px-6 py-14 text-center sm:py-20"
    >
      <span
        aria-hidden="true"
        className="absolute -left-10 -top-12 -z-10 h-44 w-44 rounded-full bg-accent/10 blur-3xl motion-safe:animate-pulse"
      />
      <span
        aria-hidden="true"
        className="absolute -bottom-14 -right-8 -z-10 h-48 w-48 rounded-full bg-highlight/25 blur-3xl motion-safe:animate-pulse [animation-delay:600ms]"
      />

      <span
        aria-hidden="true"
        className="flex h-16 w-16 items-center justify-center rounded-full border border-accent/30 bg-accent/10 text-accent"
      >
        <svg viewBox="0 0 24 24" className="h-8 w-8" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round">
          <path d="M12 3v3M12 18v3M3 12h3M18 12h3M5.6 5.6l2.1 2.1M16.3 16.3l2.1 2.1M18.4 5.6l-2.1 2.1M7.7 16.3l-2.1 2.1" />
          <circle cx="12" cy="12" r="2.6" />
        </svg>
      </span>

      <div className="flex flex-col gap-2">
        <h2 className="text-3xl text-primary sm:text-4xl">Muy pronto</h2>
        <p className="mx-auto max-w-xs text-sm text-muted sm:max-w-sm sm:text-base">
          Estamos preparando esta sección. Vuelve en unos días y la encuentras aquí.
        </p>
      </div>
    </section>
  );
}
