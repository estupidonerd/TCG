import Link from "next/link";
import { PATHS } from "@/lib/nav/routes";
import type { CosmeticBrief } from "@/lib/cosmetics/types";

const KIND_LABEL = { skin: "Skin", back: "Dorso" } as const;

// «Además recibiste: …» con la vista previa de cada extra sorpresa de una legendaria. Va dentro de la animación de la
// compra (fondo azul casi negro), así que usa los colores propios de la apertura.
export function ExtrasReceived({ extras }: { extras: CosmeticBrief[] }) {
  if (extras.length === 0) return null;
  return (
    <section
      aria-label="Además recibiste"
      className="flex w-full max-w-sm flex-col items-center gap-3 rounded-2xl border border-marca-claro/20 bg-marca-claro/5 p-4 text-marca-claro"
    >
      <p className="text-sm font-bold uppercase tracking-widest text-marca-amarillo">Además recibiste</p>
      <ul className="flex flex-wrap items-start justify-center gap-4">
        {extras.map((extra) => (
          <li key={extra.id} className="flex w-28 flex-col items-center gap-1.5 text-center">
            <span className="flex aspect-square w-full items-center justify-center overflow-hidden rounded-xl bg-marca-claro/10">
              {extra.preview_url ? (
                // eslint-disable-next-line @next/next/no-img-element -- imagen del bucket cosmetics
                <img src={extra.preview_url} alt="" className="h-full w-full object-contain" draggable={false} />
              ) : (
                <span className="text-xs text-marca-claro/60">Sin imagen</span>
              )}
            </span>
            <span className="text-xs font-semibold uppercase tracking-wide text-marca-claro/60">{KIND_LABEL[extra.kind]}</span>
            <span className="text-sm font-bold">{extra.name}</span>
          </li>
        ))}
      </ul>
      <p className="text-center text-xs text-marca-claro/70">
        Puedes elegirlos en{" "}
        <Link href={PATHS.estilos} className="font-semibold text-marca-claro underline">
          Taller · Estilos
        </Link>
        .
      </p>
    </section>
  );
}
