import type { ReactNode } from "react";

// Columna de la vista previa de una carta en el admin. En pantalla ancha (lg) queda fija mientras se baja por los
// controles; por debajo de lg va como último elemento, sin fijar.
export function StickyPreview({ children, className = "" }: { children: ReactNode; className?: string }) {
  return <div className={`flex flex-col gap-2 lg:sticky lg:top-6 lg:self-start ${className}`}>{children}</div>;
}

// Espacio que la columna fija gasta además de la carta: margen superior (1,5 rem), pestañas o selector con su texto,
// espacios entre ellos y margen inferior. Medido en el navegador: con la carta fija, la columna ocupa el alto de la carta
// más unos 66 px (editor de carta) o 73 px (plantilla); 7,5 rem (120 px) deja unos 25 px de aire debajo en los dos.
// En pantalla ancha la columna de la carta mide 400 px (lg:grid-cols-[minmax(0,1fr)_400px] en cada pantalla).

// La carta (5:7). Con la columna fija su ancho es el menor entre el ancho de la columna y el alto disponible dividido
// entre 1,4, de modo que siempre cabe en la ventana, aunque sea baja.
export function PreviewCardBox({ children }: { children: ReactNode }) {
  return (
    <div
      className="relative mx-auto aspect-[5/7] w-full max-w-[400px] overflow-hidden rounded-xl border-2 border-marca-noche/10 bg-marca-noche/5 shadow-sm lg:w-[min(100%,calc((100svh_-_7.5rem)/1.4))]"
    >
      {children}
    </div>
  );
}
