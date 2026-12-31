"use client";

import type { CSSProperties } from "react";
import { centerPosition, normalizeCardTemplate, type CardTemplateInput } from "@/lib/cards/template";
import { resolveCardFrame, resolveIconColor, type CardFrame, type GenreFrame, type SetFrame } from "@/lib/cards/frame";
import { useFitText } from "@/lib/hooks/use-fit-text";
import { tintKey, type Tinted } from "@/lib/print/tint-jobs";
import { printNameShadow } from "@/lib/print/name-shadow";
import { formatScore } from "@/lib/utils/format-score";

export type CardArtOverlayVariant = "coleccion" | "impresion" | "postal";

type IconInfo = { color_hex: string | null; icon_url: string | null } | null | undefined;
// El género trae además su color de marco.
type GenreInfo = ({ color_hex: string | null; icon_url: string | null } & GenreFrame) | null | undefined;

// Superposición en vivo (CSS/DOM, nunca genera ni guarda una imagen) del
// marco, íconos, Poder, Score, nombre y línea de crédito de una carta. Se
// monta dentro de un contenedor position:relative ya existente (el mismo
// aspect-[5/7] que envuelve la imagen en cada lugar donde se usa: sobre
// recién abierto, tile de colección, detalle, preview del admin, bloque de
// impresión y postal).
//
// El jugador SIEMPRE ve la carta completa (marco, íconos, Poder, Score) --
// Poder no está oculto en pantalla, es un dato más de la carta como
// cualquier otro. El único lugar sin ninguna de estas capas es la postal.
//
// Regla de color: los 4 elementos (ícono de Género, ícono de Rasgo, Poder y
// Score) se recolorean con el color_hex del GÉNERO -- el Rasgo no tiene
// color propio --, salvo que la expansión de la carta traiga su color de
// íconos (resolveIconColor). El marco lo decide resolveCardFrame con la
// plantilla, el género y la expansión de la carta.
export function CardArtOverlay({
  variant,
  template: rawTemplate,
  cardSet,
  applyArtTemplate = true,
  name,
  useCardNameAsDisplay,
  displayLine1,
  displayLine2,
  displayLine3,
  nameShadowIntensity,
  nameFontSize,
  nameLineHeight,
  power,
  score,
  genre,
  trait,
  chapterInfo,
  artist,
  showCreditLine,
  tinted,
}: {
  variant: CardArtOverlayVariant;
  // La plantilla tal como esté guardada (formato nuevo o viejo): se normaliza acá, que es el único
  // lugar por donde pasan todas las cartas.
  template: CardTemplateInput | null;
  // Marco de la expansión de la carta. null = la expansión no cambia nada.
  cardSet: SetFrame | null;
  // Cartas especiales cuyo arte ya trae todo integrado: no se les superpone
  // nada, en ningún lado.
  applyArtTemplate?: boolean;
  name: string;
  useCardNameAsDisplay: boolean;
  displayLine1?: string | null;
  displayLine2?: string | null;
  displayLine3?: string | null;
  // 0-100, por carta. Poder y Score nunca llevan sombra.
  nameShadowIntensity?: number;
  // Tamaño (% del ancho de carta, cqw) e interlineado (%) del nombre, por
  // carta -- nombres de largo distinto necesitan ajustes distintos.
  nameFontSize?: number;
  nameLineHeight?: number;
  power?: number | null;
  score?: number | null;
  genre?: GenreInfo;
  trait?: IconInfo;
  chapterInfo?: string | null;
  artist?: string | null;
  // Por defecto la línea de crédito solo va en "impresion" (nunca en
  // "postal": ahí va aparte, en el reverso, ver postal-block.tsx). Se puede
  // forzar a mostrarla también en "coleccion" (ej. el detalle de carta),
  // sin necesidad de un variant nuevo.
  showCreditLine?: boolean;
  // Solo la hoja de impresión: el marco y los íconos ya teñidos (ver lib/print). Sin esto, máscaras CSS como siempre.
  tinted?: Tinted;
}) {
  if (!rawTemplate || !applyArtTemplate) return null;
  const template = normalizeCardTemplate(rawTemplate);

  const lines = useCardNameAsDisplay
    ? [name]
    : [displayLine1, displayLine2, displayLine3].filter(
        (line): line is string => Boolean(line && line.trim()),
      );

  const showCredit = showCreditLine ?? variant === "impresion";
  const showFrameAndStats = variant !== "postal";
  // La postal es SOLO arte + texto de crédito -- ni siquiera el nombre.
  const showName = variant !== "postal";
  const iconColor = resolveIconColor(genre, cardSet);
  const shadowAlpha = Math.max(0, Math.min(100, nameShadowIntensity ?? 50)) / 100;

  return (
    <div
      className="pointer-events-none absolute inset-0"
      style={{ containerType: "inline-size" }}
      aria-hidden
    >
      {showFrameAndStats && <CardFrameLayer frame={resolveCardFrame(template, genre, cardSet)} tinted={tinted} />}

      {showFrameAndStats && (
        <>
          <MaskedIcon
            tinted={tinted}
            url={genre?.icon_url ?? null}
            color={iconColor}
            sizePercent={template["tamaño_iconos"]}
            style={centerPosition(template.icono_genero)}
          />
          <MaskedIcon
            tinted={tinted}
            url={trait?.icon_url ?? null}
            color={iconColor}
            sizePercent={template["tamaño_iconos"]}
            style={centerPosition(template.icono_rasgo)}
          />

          {/* Score: siempre visible, color del Género. Sin sombra -- el color se
              elige a mano para que ya se lea bien. Sin puntaje asignado, muestra
              "X" en vez de no mostrar nada. Se ubica por su CENTRO: left/top
              marcan el punto y translate(-50%, -50%) lo lleva al centro del
              texto, así "X", "1", "10" y "9.9" (de ancho distinto) quedan
              centrados igual. La altura estira desde el centro (scaleY con
              origen al centro), por eso cambiarla no mueve el centro. nowrap:
              cerca del borde derecho el espacio disponible del texto sería
              menor que su ancho y podría partirse en dos líneas. */}
          {iconColor && (
            <span
              className="absolute font-card-name font-black leading-none"
              style={{
                ...centerPosition(template.score),
                fontSize: `${template["tamaño_score"]}cqw`,
                color: iconColor,
                transform: `translate(-50%, -50%) scaleY(${template["altura_poder_score"] / 100})`,
                transformOrigin: "center",
                whiteSpace: "nowrap",
              }}
            >
              {score !== null && score !== undefined ? formatScore(score) : "X"}
            </span>
          )}

          {/* Poder: visible siempre, como cualquier otro dato de la carta.
              Color del Género, sin sombra. Sin poder asignado, "X".
              Ubicado por su centro, igual que Score. */}
          {iconColor && (
            <span
              className="absolute font-card-name font-black leading-none"
              style={{
                ...centerPosition(template.poder),
                fontSize: `${template["tamaño_poder"]}cqw`,
                color: iconColor,
                transform: `translate(-50%, -50%) scaleY(${template["altura_poder_score"] / 100})`,
                transformOrigin: "center",
                whiteSpace: "nowrap",
              }}
            >
              {power !== null && power !== undefined ? power : "X"}
            </span>
          )}
        </>
      )}

      {showName && lines.length > 0 && (
        <div
          className={`absolute flex flex-col items-center justify-center text-center font-card-name font-black uppercase text-white${tinted ? " card-name-zone" : ""}`}
          style={{
            left: `${template.zona_nombre.x}%`,
            top: `${template.zona_nombre.y}%`,
            width: `${template.zona_nombre.ancho}%`,
            height: `${template.zona_nombre.alto}%`,
            transform: `rotate(${template.zona_nombre.angulo}deg)`,
            lineHeight: `${nameLineHeight ?? 110}%`,
            fontSize: `${nameFontSize ?? 10}cqw`,
            textShadow: shadowAlpha > 0 ? `0 1px 3px rgba(0,0,0,${shadowAlpha})` : "none",
            // Al imprimir, el halo se hace sin difuminar: la sombra difuminada sale como un rectángulo negro.
            ...(tinted && { ["--print-shadow" as string]: printNameShadow(shadowAlpha) }),
          }}
        >
          {lines.map((line, index) => (
            <span key={index}>{line}</span>
          ))}
        </div>
      )}

      {showCredit && (chapterInfo || artist) && (
        <CreditLine
          chapterInfo={chapterInfo ?? null}
          artist={artist ?? null}
          offsetY={template.credito.offset_y}
          sizePercent={template.credito["tamaño"]}
        />
      )}
    </div>
  );
}

// El marco genérico o el propio de la expansión son una <img>. Recoloreado es
// la misma técnica de máscara que los íconos: la transparencia del marco
// recorta un bloque del color, estirado a toda la carta igual que el
// object-fill de la <img>.
export function CardFrameLayer({ frame, tinted }: { frame: CardFrame; tinted?: Tinted }) {
  if (frame.kind === "none") return null;
  if (tinted && frame.kind === "generic" && frame.color) {
    return (
      // eslint-disable-next-line @next/next/no-img-element -- ya viene teñido como imagen
      <img
        // Si faltara, «data:,» no carga y la hoja no se deja imprimir.
        src={tinted[tintKey(frame.url, frame.color)] ?? "data:,"}
        alt=""
        data-card-frame="tinted"
        className="absolute inset-0 h-full w-full object-fill"
      />
    );
  }
  if (frame.kind === "generic" && frame.color) {
    return (
      <div
        className="absolute inset-0"
        data-card-frame="tinted"
        style={{
          backgroundColor: frame.color,
          WebkitMaskImage: `url(${frame.url})`,
          maskImage: `url(${frame.url})`,
          WebkitMaskRepeat: "no-repeat",
          maskRepeat: "no-repeat",
          WebkitMaskSize: "100% 100%",
          maskSize: "100% 100%",
        }}
      />
    );
  }
  return (
    // eslint-disable-next-line @next/next/no-img-element -- marco decorativo, no necesita optimización de next/image
    <img
      src={frame.url}
      alt=""
      className="absolute inset-0 h-full w-full object-fill"
    />
  );
}

function MaskedIcon({
  url,
  color,
  sizePercent,
  style,
  tinted,
}: {
  tinted?: Tinted;
  url: string | null | undefined;
  color: string | null;
  sizePercent: number;
  style: CSSProperties;
}) {
  if (!url || !color) return null;
  if (tinted) {
    return (
      // eslint-disable-next-line @next/next/no-img-element -- ya viene teñido como imagen
      <img
        src={tinted[tintKey(url, color)] ?? "data:,"}
        alt=""
        className="absolute aspect-square object-contain"
        style={{ width: `${sizePercent}%`, transform: "translate(-50%, -50%)", ...style }}
      />
    );
  }
  return (
    <div
      className="absolute aspect-square"
      style={{
        width: `${sizePercent}%`,
        backgroundColor: color,
        WebkitMaskImage: `url(${url})`,
        maskImage: `url(${url})`,
        WebkitMaskRepeat: "no-repeat",
        maskRepeat: "no-repeat",
        WebkitMaskSize: "contain",
        maskSize: "contain",
        WebkitMaskPosition: "center",
        maskPosition: "center",
        // El style trae el punto del centro; esto lo lleva al centro del ícono.
        transform: "translate(-50%, -50%)",
        ...style,
      }}
    />
  );
}

// "{chapter_info}. Arte de {artist}." -- abajo, siempre centrado en X, gris
// claro, tamaño y offset vertical configurables desde la plantilla. Además
// del límite de CHAPTER_INFO_MAX_LENGTH del formulario, useFitText recorta
// con "…" en el momento de renderizar por si el nombre del artista (sin
// límite propio) hace que el texto combinado no entre igual.
function CreditLine({
  chapterInfo,
  artist,
  offsetY,
  sizePercent,
}: {
  chapterInfo: string | null;
  artist: string | null;
  offsetY: number;
  sizePercent: number;
}) {
  const full = [chapterInfo?.trim(), artist ? `Arte de ${artist.trim()}.` : null]
    .filter(Boolean)
    .join(chapterInfo?.trim() ? ". " : "");
  const { ref, fitted } = useFitText(full, 2);

  if (!full) return null;

  return (
    <span
      ref={ref}
      className="absolute left-1/2 w-[94%] -translate-x-1/2 select-text overflow-hidden text-center leading-tight"
      style={{
        bottom: `${offsetY}%`,
        fontSize: `${sizePercent}cqw`,
        color: "#999999",
        // Red de seguridad además de useFitText: por más que algo falle en
        // el recorte por JS (primer render antes de que corra el efecto,
        // fuente que todavía no cargó, etc.), esto garantiza por CSS que
        // nunca se vean más de 2 líneas -- leading-tight es 1.25.
        maxHeight: "2.5em",
      }}
    >
      {fitted}
    </span>
  );
}
