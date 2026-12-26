import type { ReactNode } from "react";
import { BANNER_CONTENT_LINE_DEFAULT, BANNER_DEFAULT_TEXT_COLOR, contentLineCqw } from "@/lib/challenges/types";

// Banner de una subpestaña de Arcade, con el contenido de la subpestaña debajo (o
// encima de la imagen, según la regla de abajo).
//
// El banner va SIEMPRE de lado a lado de la pantalla y con el alto de la imagen:
// una imagen de 1920 px de ancho se ve tal cual; una más angosta se agranda
// (proporcionalmente) hasta llegar al ancho. Todo el texto escala con el ancho del
// propio banner (unidades cqw), así que se ve proporcionado en un celular, en una
// pantalla grande y dentro de las vistas previas del admin.
//
// Dónde empieza el contenido:
//  - contentBelow = false (lo normal): en la línea 16:N (N / 16 del ancho; contentLine,
//    4 por defecto) o, si la imagen es más baja que eso, donde la imagen termina. Si la
//    imagen es más alta, el contenido queda ENCIMA de ella.
//  - contentBelow = true: donde la imagen termina, sea cual sea su proporción.
//
// Cómo (sin JavaScript): una cuadrícula de dos renglones. El primero mide
// fit-content(línea): lo que mida la imagen, pero sin pasar de la línea. La
// imagen se sale hacia abajo por detrás del contenido (que va en el segundo
// renglón), y la página sigue contando su alto completo. El título va al fondo del
// primer renglón: justo encima de donde empieza el contenido.
//
// El degradado oscuro (para que el título se lea) tiene su punto más oscuro en esa
// línea: sube suave hacia arriba y, cuando la imagen sigue por detrás del contenido,
// también baja suave hacia abajo (sin un corte seco). Si la imagen termina en la
// línea (o antes, o con «contenido debajo»), el degradado se corta en el borde de la
// imagen y queda como un degradado normal de abajo hacia arriba.
//
// Con una línea por encima de la de siempre (N < 4) el título podría no caber y salirse
// por arriba, sobre el menú. Solo en ese caso el título pasa a ser parte del renglón 1,
// que nunca mide menos que él (la línea «se detiene» en su borde), y el degradado se
// apoya en una copia invisible del título para seguir el mismo borde. De 4 en adelante
// nada de esto existe.
//
// Con imagen, el título va en Titillium Web 900 en mayúsculas abajo a la izquierda,
// sobre un degradado del azul de la marca que lo mantiene legible (la imagen no
// lleva texto dibujado). Sin imagen: un encabezado simple, sin hueco vacío.
//
// `heading` es lo que se anuncia como título de la página cuando el banner no tiene
// título escrito (el nombre de la subpestaña).
// El degradado: cuánto sube desde la línea, cuánto baja y de qué color va (el azul casi
// negro de la marca con transparencia). La parte más oscura (85 %) queda justo en la
// línea: 24 / (24 + 12) = 66,7 % de la altura del degradado.
const FADE_ABOVE_CQW = 24;
const FADE_BELOW_CQW = 12;
const TEXT_SHADE = [
  "linear-gradient(to bottom",
  "transparent 0%",
  "color-mix(in srgb, var(--marca-noche) 30%, transparent) 36%",
  "color-mix(in srgb, var(--marca-noche) 85%, transparent) 66.7%",
  "transparent 100%)",
].join(", ");

export function ChallengeBanner({
  title,
  subtitle,
  imageUrl,
  heading,
  titleColor = BANNER_DEFAULT_TEXT_COLOR,
  subtitleColor = BANNER_DEFAULT_TEXT_COLOR,
  contentBelow = false,
  contentLine = BANNER_CONTENT_LINE_DEFAULT,
  minRatio,
  asDiv = false,
  action = null,
  join = false,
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
  // La N de «16:N». No cuenta con contentBelow.
  contentLine?: number;
  // Solo para las vistas previas del admin: alto de la imagen entre su ancho. Reserva
  // ese alto para que la parte de la imagen que se sale por detrás del contenido no
  // se salga del marco de la vista previa.
  minRatio?: number;
  // En las vistas previas del admin no puede haber un segundo <h1>.
  asDiv?: boolean;
  // Algo que va en la misma fila que el título, alineado a la derecha (por ejemplo, el botón externo de
  // la Tienda). Sin título visible sobre la imagen, va arriba del contenido, también a la derecha.
  action?: ReactNode;
  // Con un mat equipado, la caja del título se une a la del contenido (ver globals.css, `mat-join`). Sin imagen.
  join?: boolean;
  // El contenido de la subpestaña.
  children?: ReactNode;
}) {
  const shownTitle = title?.trim() || null;
  const shownSubtitle = subtitle?.trim() || null;
  const Title = (asDiv ? "div" : "h1") as "h1";

  if (!imageUrl) {
    return (
      <div className={`[container-type:inline-size] ${join ? "mat-join" : ""}`}>
        <header className="mx-auto flex w-full max-w-5xl flex-col gap-1 px-4 pt-6 sm:px-6">
          {/* Con un mat equipado, una sola caja envuelve el título y el subtítulo (clase mat-header). */}
          <div className={`mat-header mat-keep-gap flex flex-col gap-1 ${join ? "mat-join-top" : ""}`}>
            <div className="flex items-end justify-between gap-3 border-b border-line pb-3">
              <Title className="min-w-0 text-[clamp(1.5rem,6cqw,2.25rem)] font-black uppercase leading-tight text-fg">
                {shownTitle ?? heading}
              </Title>
              {action && <div className="min-w-0 max-w-[60%] shrink-0">{action}</div>}
            </div>
            {shownSubtitle && <p className="text-sm font-light text-muted sm:text-base">{shownSubtitle}</p>}
          </div>
        </header>
        {children}
      </div>
    );
  }

  const lineCqw = contentLineCqw(contentLine);
  // La línea está por encima de la de siempre y hay título que proteger.
  const titleHoldsLine = !contentBelow && contentLine < BANNER_CONTENT_LINE_DEFAULT && Boolean(shownTitle);

  // La franja del título. `copy` es la copia invisible que usa el degradado (sin un segundo <h1>).
  const titleRow = (copy: boolean) => {
    const Tag = copy ? "div" : Title;
    return (
      <div className="mx-auto flex w-full max-w-5xl items-end justify-between gap-3 px-4 pb-[max(0.75rem,2.5cqw)] sm:px-6">
        <div className={`flex min-w-0 flex-col gap-[0.8cqw] ${action ? "flex-1" : "w-full"}`}>
          <Tag
            style={{ color: titleColor }}
            className={`${action ? "" : "max-w-[85%]"} text-[clamp(1.25rem,4.4cqw,3.5rem)] font-black uppercase leading-[1.05]`}
          >
            {shownTitle}
          </Tag>
          {shownSubtitle && (
            <p
              style={{ color: subtitleColor }}
              className={`${action ? "" : "max-w-[85%]"} text-[clamp(0.75rem,2cqw,1.3rem)] font-light leading-snug`}
            >
              {shownSubtitle}
            </p>
          )}
        </div>
        {action && <div className="min-w-0 max-w-[60%] shrink-0">{action}</div>}
      </div>
    );
  };

  return (
    <div className="w-full [container-type:inline-size]">
      <div
        className="grid grid-cols-1"
        style={{
          gridTemplateRows: contentBelow ? "auto auto" : `fit-content(${lineCqw}cqw) auto`,
          minHeight: minRatio ? `${(minRatio * 100).toFixed(3)}cqw` : undefined,
        }}
      >
        {/* Renglón 1: la imagen y el título. min-h-0 deja que el renglón sea más bajo que la imagen. */}
        <div className="relative col-start-1 row-start-1 min-h-0">
          {/* Una caja del tamaño exacto de la imagen: el degradado se recorta en sus bordes. */}
          <div className="relative overflow-hidden">
            {/* eslint-disable-next-line @next/next/no-img-element -- imagen pública de Storage; el alto sale de la propia imagen */}
            <img
              src={imageUrl}
              alt=""
              className="block h-auto w-full"
              fetchPriority="high"
              decoding="async"
            />
            {shownTitle && !titleHoldsLine && (
              <div
                aria-hidden="true"
                className="pointer-events-none absolute inset-x-0"
                style={{
                  // Su punto más oscuro cae en la línea (o en el borde de la imagen si esta termina antes).
                  top: `calc(${contentBelow ? "100%" : `min(${lineCqw}cqw, 100%)`} - ${FADE_ABOVE_CQW}cqw)`,
                  height: `${FADE_ABOVE_CQW + FADE_BELOW_CQW}cqw`,
                  background: TEXT_SHADE,
                }}
              />
            )}
            {titleHoldsLine && (
              // Un renglón que mide como el renglón 1: la línea, o el título si es más alto.
              <div
                aria-hidden="true"
                className="pointer-events-none absolute inset-0 grid grid-cols-1"
                style={{ gridTemplateRows: `minmax(min-content, ${lineCqw}cqw)` }}
              >
                <div className="relative">
                  <div className="invisible">{titleRow(true)}</div>
                  <div
                    className="absolute inset-x-0"
                    style={{
                      top: `calc(100% - ${FADE_ABOVE_CQW}cqw)`,
                      height: `${FADE_ABOVE_CQW + FADE_BELOW_CQW}cqw`,
                      background: TEXT_SHADE,
                    }}
                  />
                </div>
              </div>
            )}
          </div>
          {shownTitle && !titleHoldsLine && (
            <div data-no-mat className="absolute inset-x-0 bottom-0">
              {titleRow(false)}
            </div>
          )}
        </div>

        {/* El título cuando sostiene la línea: en la misma celda, abajo, y cuenta para el alto del renglón. */}
        {titleHoldsLine && (
          <div data-no-mat className="relative col-start-1 row-start-1 self-end">
            {titleRow(false)}
          </div>
        )}

        {/* Renglón 2: el contenido, por encima de lo que le quede detrás de la imagen. */}
        <div className="relative z-10 col-start-1 row-start-2">
          {/* Con imagen pero sin título escrito no hay fila de título: la acción va arriba del contenido. */}
          {action && !shownTitle && (
            <div className="mx-auto flex w-full max-w-5xl justify-end px-4 pt-4 sm:px-6">
              <div className="min-w-0 max-w-[60%]">{action}</div>
            </div>
          )}
          {children}
        </div>
      </div>
      {/* Sin título escrito, el título de la página sigue existiendo para quien usa lector de pantalla. */}
      {!shownTitle && !asDiv && <h1 className="sr-only">{heading}</h1>}
    </div>
  );
}
