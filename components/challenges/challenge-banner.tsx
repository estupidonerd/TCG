import type { ReactNode } from "react";
import { BANNER_DEFAULT_TEXT_COLOR } from "@/lib/challenges/types";

// Banner de una subpestaña de /retos. Mide siempre lo mismo (16:7) y todo su
// texto escala con el ancho del propio banner (unidades cqw), así que se ve
// igual de proporcionado en un celular, en una pantalla grande y dentro de las
// vistas previas del admin.
//
// Con imagen: ocupa el ancho completo, el título va en Titillium Web 900 en
// mayúsculas abajo a la izquierda, sobre un degradado del azul de la marca que
// lo mantiene legible (la imagen no lleva texto dibujado). Sin imagen: un
// encabezado simple con el título, sin hueco vacío.
//
// `heading` es lo que se anuncia como título de la página cuando el banner no
// tiene título escrito (el nombre de la subpestaña).
export function ChallengeBanner({
  title,
  subtitle,
  imageUrl,
  heading,
  titleColor = BANNER_DEFAULT_TEXT_COLOR,
  subtitleColor = BANNER_DEFAULT_TEXT_COLOR,
  asDiv = false,
}: {
  title: string | null;
  subtitle: string | null;
  imageUrl: string | null;
  heading: string;
  // Colores del texto sobre la imagen (#rrggbb). Van en línea a propósito: el estilo
  // global de los h1 (rojo) le gana a cualquier clase de Tailwind. Sin imagen no se
  // usan: el encabezado simple va sobre el fondo claro de la página.
  titleColor?: string;
  subtitleColor?: string;
  // En las vistas previas del admin no puede haber un segundo <h1>.
  asDiv?: boolean;
}) {
  const shownTitle = title?.trim() || null;
  const shownSubtitle = subtitle?.trim() || null;
  const Title = (asDiv ? "div" : "h1") as "h1";

  if (!imageUrl) {
    return (
      <header className="flex flex-col gap-1 border-b border-line pb-4">
        <Title className="text-[clamp(1.5rem,6cqw,2.25rem)] font-black uppercase leading-tight text-fg">
          {shownTitle ?? heading}
        </Title>
        {shownSubtitle && <p className="text-sm font-light text-muted sm:text-base">{shownSubtitle}</p>}
      </header>
    );
  }

  const overlay: ReactNode = shownTitle ? (
    <div className="absolute inset-x-0 bottom-0 flex flex-col gap-[0.8cqw] p-[4cqw]">
      <Title
        style={{ color: titleColor }}
        className="max-w-[85%] text-[clamp(1.25rem,6.2cqw,3rem)] font-black uppercase leading-[1.05]"
      >
        {shownTitle}
      </Title>
      {shownSubtitle && (
        <p
          style={{ color: subtitleColor }}
          className="max-w-[85%] text-[clamp(0.75rem,2.4cqw,1.2rem)] font-light leading-snug"
        >
          {shownSubtitle}
        </p>
      )}
    </div>
  ) : null;

  return (
    <header className="w-full [container-type:inline-size]">
      <div className="relative aspect-[16/7] w-full overflow-hidden rounded-2xl bg-fg">
        {/* eslint-disable-next-line @next/next/no-img-element -- imagen pública de Storage, tamaño fijo por proporción */}
        <img
          src={imageUrl}
          alt=""
          className="absolute inset-0 h-full w-full object-cover"
          fetchPriority="high"
          decoding="async"
        />
        {shownTitle && (
          <div aria-hidden="true" className="absolute inset-0 bg-gradient-to-t from-fg/85 via-fg/30 to-transparent" />
        )}
        {overlay}
      </div>
      {/* Sin título escrito, el título de la página sigue existiendo para quien usa lector de pantalla. */}
      {!shownTitle && !asDiv && <h1 className="sr-only">{heading}</h1>}
    </header>
  );
}
