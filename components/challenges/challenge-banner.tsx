import type { ReactNode } from "react";
import { BANNER_DEFAULT_TEXT_COLOR, BANNER_OVERLAP_PERCENT } from "@/lib/challenges/types";

// Banner de una subpestaña de /retos, con el contenido de la subpestaña debajo (o
// encima de la imagen, según la regla de abajo).
//
// El banner va SIEMPRE de lado a lado de la pantalla y con el alto de la imagen:
// una imagen de 1920 px de ancho se ve tal cual; una más angosta se agranda
// (proporcionalmente) hasta llegar al ancho. Todo el texto escala con el ancho del
// propio banner (unidades cqw), así que se ve proporcionado en un celular, en una
// pantalla grande y dentro de las vistas previas del admin.
//
// Dónde empieza el contenido:
//  - contentBelow = false (lo normal): en la línea 16:7 (el 43,75 % del ancho) o,
//    si la imagen es más baja que eso, donde la imagen termina. Si la imagen es más
//    alta, el contenido queda ENCIMA de ella.
//  - contentBelow = true: donde la imagen termina, sea cual sea su proporción.
//
// Cómo (sin JavaScript): una cuadrícula de dos renglones. El primero mide
// fit-content(línea 16:7): lo que mida la imagen, pero sin pasar de la línea. La
// imagen se sale hacia abajo por detrás del contenido (que va en el segundo
// renglón), y la página sigue contando su alto completo. El título va al fondo del
// primer renglón: justo encima de donde empieza el contenido.
//
// Con imagen, el título va en Titillium Web 900 en mayúsculas abajo a la izquierda,
// sobre un degradado del azul de la marca que lo mantiene legible (la imagen no
// lleva texto dibujado). Sin imagen: un encabezado simple, sin hueco vacío.
//
// `heading` es lo que se anuncia como título de la página cuando el banner no tiene
// título escrito (el nombre de la subpestaña).
export function ChallengeBanner({
  title,
  subtitle,
  imageUrl,
  heading,
  titleColor = BANNER_DEFAULT_TEXT_COLOR,
  subtitleColor = BANNER_DEFAULT_TEXT_COLOR,
  contentBelow = false,
  minRatio,
  asDiv = false,
  children,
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
  contentBelow?: boolean;
  // Solo para las vistas previas del admin: alto de la imagen entre su ancho. Reserva
  // ese alto para que la parte de la imagen que se sale por detrás del contenido no
  // se salga del marco de la vista previa.
  minRatio?: number;
  // En las vistas previas del admin no puede haber un segundo <h1>.
  asDiv?: boolean;
  // El contenido de la subpestaña.
  children?: ReactNode;
}) {
  const shownTitle = title?.trim() || null;
  const shownSubtitle = subtitle?.trim() || null;
  const Title = (asDiv ? "div" : "h1") as "h1";

  if (!imageUrl) {
    return (
      <div className="[container-type:inline-size]">
        <header className="mx-auto flex w-full max-w-5xl flex-col gap-1 px-4 pt-6 sm:px-6">
          <Title className="border-b border-line pb-3 text-[clamp(1.5rem,6cqw,2.25rem)] font-black uppercase leading-tight text-fg">
            {shownTitle ?? heading}
          </Title>
          {shownSubtitle && <p className="text-sm font-light text-muted sm:text-base">{shownSubtitle}</p>}
        </header>
        {children}
      </div>
    );
  }

  return (
    <div className="w-full [container-type:inline-size]">
      <div
        className="grid grid-cols-1"
        style={{
          gridTemplateRows: contentBelow ? "auto auto" : `fit-content(${BANNER_OVERLAP_PERCENT}cqw) auto`,
          minHeight: minRatio ? `${(minRatio * 100).toFixed(3)}cqw` : undefined,
        }}
      >
        {/* Renglón 1: la imagen y el título. min-h-0 deja que el renglón sea más bajo que la imagen. */}
        <div className="relative col-start-1 row-start-1 min-h-0">
          {/* eslint-disable-next-line @next/next/no-img-element -- imagen pública de Storage; el alto sale de la propia imagen */}
          <img
            src={imageUrl}
            alt=""
            className="block h-auto w-full"
            fetchPriority="high"
            decoding="async"
          />
          {shownTitle && (
            <div
              aria-hidden="true"
              className="pointer-events-none absolute inset-x-0 bottom-0 h-[min(100%,36cqw)] bg-gradient-to-t from-fg/85 via-fg/30 to-transparent"
            />
          )}
          {shownTitle && (
            <div className="absolute inset-x-0 bottom-0">
              <div className="mx-auto flex w-full max-w-5xl flex-col gap-[0.8cqw] px-4 pb-[max(0.75rem,2.5cqw)] sm:px-6">
                <Title
                  style={{ color: titleColor }}
                  className="max-w-[85%] text-[clamp(1.25rem,4.4cqw,3.5rem)] font-black uppercase leading-[1.05]"
                >
                  {shownTitle}
                </Title>
                {shownSubtitle && (
                  <p
                    style={{ color: subtitleColor }}
                    className="max-w-[85%] text-[clamp(0.75rem,2cqw,1.3rem)] font-light leading-snug"
                  >
                    {shownSubtitle}
                  </p>
                )}
              </div>
            </div>
          )}
        </div>

        {/* Renglón 2: el contenido, por encima de lo que le quede detrás de la imagen. */}
        <div className="relative z-10 col-start-1 row-start-2">{children}</div>
      </div>
      {/* Sin título escrito, el título de la página sigue existiendo para quien usa lector de pantalla. */}
      {!shownTitle && !asDiv && <h1 className="sr-only">{heading}</h1>}
    </div>
  );
}
