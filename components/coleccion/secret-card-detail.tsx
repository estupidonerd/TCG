import Link from "next/link";

// La ficha de una carta VARIANTE que el jugador todavía no tiene. Es la misma para todas: no
// recibe ningún dato de la carta (ni nombre, ni arte, ni género, ni rareza) y todo lo que
// habría sido información va «censurado» con barras grises; solo se ven los títulos de cada
// bloque. Se revela cuando consigue una copia (por ejemplo, si otro jugador se la ofrece).
function Censored({ className = "" }: { className?: string }) {
  return <span aria-hidden="true" className={`block rounded bg-line-strong ${className}`} />;
}

export function SecretCardDetail() {
  return (
    <main className="mat-clear min-h-svh bg-page text-fg">
      <div className="mx-auto flex max-w-5xl flex-col lg:h-svh lg:flex-row lg:items-stretch">
        <div className="flex flex-col gap-3 p-4 sm:p-6 lg:w-1/2 lg:shrink-0 lg:p-8">
          <Link href="/coleccion" className="text-sm font-medium text-muted hover:text-fg">
            ← Volver a la colección
          </Link>

          <div className="flex flex-1 flex-col items-center justify-start gap-4 py-2">
            <div
              role="img"
              aria-label="Carta secreta: todavía no la tienes"
              className="relative flex aspect-[5/7] w-full max-w-sm flex-col items-center justify-center gap-3 rounded-2xl border-4 border-[#6b7280] bg-gray-400"
            >
              <span className="text-6xl text-white" aria-hidden="true">
                ?
              </span>
              <span className="rounded-full bg-gray-500 px-3 py-1 text-xs font-bold uppercase tracking-wide text-white">
                <span aria-hidden="true">✦</span> Carta secreta
              </span>
            </div>
          </div>
        </div>

        <div className="flex flex-1 flex-col gap-4 p-4 pb-10 sm:p-6 lg:w-1/2 lg:overflow-y-auto lg:p-8">
          <h1 className="text-3xl sm:text-4xl">
            <span aria-hidden="true">✦</span> Carta secreta
          </h1>

          <p className="rounded-xl border border-line bg-surface px-4 py-3 text-sm text-fg/80">
            Todavía no tienes esta carta. Se revela cuando consigas una copia, por ejemplo si otro
            jugador te la ofrece en un intercambio.
          </p>

          <div className="flex flex-wrap items-center gap-2" aria-hidden="true">
            <Censored className="h-6 w-24 rounded-full" />
            <Censored className="h-6 w-20 rounded-full" />
            <Censored className="h-6 w-16 rounded-full" />
          </div>

          <div className="grid grid-cols-2 gap-3">
            {["Puntaje", "Poder"].map((label) => (
              <div key={label} className="flex items-center gap-3 rounded-xl border border-line bg-surface px-4 py-3">
                <div className="flex flex-col gap-2">
                  <p className="text-xs font-semibold uppercase tracking-wide text-muted">{label}</p>
                  <Censored className="h-7 w-12" />
                </div>
              </div>
            ))}
          </div>

          {["Habilidad de Rasgo", "Habilidad de Género"].map((label) => (
            <div key={label} className="rounded-xl border border-line bg-surface p-4">
              <p className="text-xs font-semibold uppercase tracking-wide text-muted">{label}</p>
              <div className="mt-3 flex flex-col gap-2">
                <Censored className="h-4 w-2/5" />
                <Censored className="h-3 w-full" />
                <Censored className="h-3 w-4/5" />
              </div>
            </div>
          ))}

          <span className="sr-only">La información de esta carta está oculta.</span>
        </div>
      </div>
    </main>
  );
}
