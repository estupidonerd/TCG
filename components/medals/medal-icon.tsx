import type { CSSProperties } from "react";
import { isSilhouette, levelNumber, markColor, tintIntensity, titleColor, titleFrame, type MedalTint } from "@/lib/medals/tint";

// El ícono de una medalla se muestra TAL CUAL es: cuadrado o con el aspect ratio propio del PNG que se suba, con
// object-contain. Sin recorte circular y sin bordes redondeados que lo deformen (regla de las medallas, 1.3).
//
// TINTE (1.3.C): el ícono pasa a grises y encima va el color del título en modo «multiplicar», todo recortado con la
// transparencia del propio ícono. Así sirve con un solo archivo por familia y se ve igual en todas partes.
// SILUETA («Sin título», isSilhouette): un solo color, el del texto del tema, con la transparencia como molde; sigue solo
// el claro, el oscuro y el automático. Sin tinte ni silueta es la imagen sin tocar. label es el nombre accesible (el nombre mostrado); sin label, el ícono es decorativo.
export function MedalIcon({
  src,
  className = "h-6 w-6",
  tint,
  silhouette = false,
  label,
}: {
  src: string;
  className?: string;
  tint?: MedalTint | null;
  silhouette?: boolean;
  label?: string;
}) {
  if (silhouette) {
    return (
      <span
        role={label ? "img" : undefined}
        aria-label={label}
        aria-hidden={label ? undefined : true}
        className={`inline-block shrink-0 bg-fg ${className}`}
        style={maskStyle(src)}
      />
    );
  }
  const color = titleColor(tint);
  if (!color) {
    return (
      // eslint-disable-next-line @next/next/no-img-element -- ícono que sube el admin, de tamaño y forma libres
      <img src={src} alt={label ?? ""} aria-hidden={label ? undefined : true} draggable={false} className={`shrink-0 object-contain ${className}`} />
    );
  }
  return <Tinted src={src} color={color} intensity={tintIntensity(tint)} label={label} className={className} imageClass="h-full w-full object-contain" />;
}

// La imagen recortada con su propia transparencia.
function maskStyle(src: string): CSSProperties {
  const url = `url("${src.replace(/["\\\n]/g, encodeURIComponent)}")`;
  return {
    WebkitMaskImage: url,
    maskImage: url,
    WebkitMaskSize: "contain",
    maskSize: "contain",
    WebkitMaskRepeat: "no-repeat",
    maskRepeat: "no-repeat",
    WebkitMaskPosition: "center",
    maskPosition: "center",
  };
}

function Tinted({
  src,
  color,
  intensity,
  label,
  className,
  imageClass,
}: {
  src: string;
  color: string;
  intensity: number;
  label?: string;
  className: string;
  imageClass: string;
}) {
  const mask: CSSProperties = { ...maskStyle(src), isolation: "isolate" };
  return (
    <span
      role={label ? "img" : undefined}
      aria-label={label}
      aria-hidden={label ? undefined : true}
      className={`relative inline-block shrink-0 ${className}`}
      style={mask}
    >
      {/* eslint-disable-next-line @next/next/no-img-element -- ícono que sube el admin, de tamaño y forma libres */}
      <img src={src} alt="" aria-hidden="true" draggable={false} className={`block ${imageClass}`} style={{ filter: `grayscale(${intensity}%)` }} />
      <span aria-hidden="true" className="absolute inset-0" style={{ background: color, mixBlendMode: "multiply", opacity: intensity / 100 }} />
    </span>
  );
}

// La marca del título y el número del nivel, sobre una chapa oscura (por contraste: el amarillo y el verde no se leen
// sobre el fondo claro). Solo va en /medallas y en la animación de entrega. Es decorativa: el nombre ya está escrito.
export function MedalBadge({
  markUrl,
  group,
  tint,
  large = false,
}: {
  markUrl: string | null | undefined;
  group: number | null | undefined;
  tint?: MedalTint | null;
  large?: boolean;
}) {
  const number = levelNumber(group);
  if (!markUrl && !number) return null;
  return (
    <span
      aria-hidden="true"
      className={`inline-flex items-center gap-1.5 rounded-full border border-line-strong bg-marca-noche text-marca-claro ${large ? "px-3 py-1.5" : "px-2 py-1"}`}
    >
      {markUrl && <Tinted src={markUrl} color={markColor(tint)} intensity={100} className={large ? "h-6" : "h-3.5"} imageClass="h-full w-auto" />}
      {number && (
        // El número va del mismo color que la marca (sin título, blanco).
        <span className={`font-bold leading-none tracking-widest ${large ? "text-lg" : "text-xs"}`} style={{ color: markColor(tint) }}>
          {number}
        </span>
      )}
    </span>
  );
}

// El ícono genérico en gris (medalla de cinta y disco) para quien todavía no tiene ninguna, o cuando la medalla no tiene
// ícono o la consulta falla. Es un ícono nuestro, no el de ninguna medalla: nunca nombra ni cuenta las no ganadas.
export function GenericMedalIcon({ className = "h-6 w-6", tone = "text-fg/30", label }: { className?: string; tone?: string; label?: string }) {
  return (
    <svg
      viewBox="0 0 24 24"
      role={label ? "img" : undefined}
      aria-label={label}
      aria-hidden={label ? undefined : true}
      className={`shrink-0 ${tone} ${className}`}
      fill="none"
      stroke="currentColor"
      strokeWidth="1.8"
      strokeLinecap="round"
      strokeLinejoin="round"
    >
      <path d="M8 3l4 6 4-6" />
      <circle cx="12" cy="15" r="5.5" />
      <path d="M12 12.6v4.8M9.6 15h4.8" />
    </svg>
  );
}

// Un ícono de medalla o, si no hay, el genérico.
export function MedalIconOrGeneric({
  src,
  className,
  tone,
  tint,
  silhouette,
  label,
}: {
  src: string | null | undefined;
  className?: string;
  tone?: string;
  tint?: MedalTint | null;
  silhouette?: boolean;
  label?: string;
}) {
  return src ? (
    <MedalIcon src={src} className={className} tint={tint} silhouette={silhouette} label={label} />
  ) : (
    <GenericMedalIcon className={className} tone={tone} label={label} />
  );
}

// El ícono en /medallas y en la animación de entrega: SIEMPRE sobre un círculo (nunca cuadrado), del mismo tamaño para
// todos los niveles. Con título lleva el fondo pastel y el borde de su color; sin título, borde gris y fondo claro.
// El fondo claro es claro también en modo oscuro: un ícono oscuro no se vería sobre el fondo del tema. La silueta es la
// excepción: toma el color del texto, así que su círculo sigue el tema. El ícono no se recorta: al 70 % cabe entero aunque
// su dibujo llene el cuadrado. fallbackSrc: el ícono genérico subido, que nunca se vuelve silueta. className: la medida
// del círculo.
export function MedalTile({
  src,
  fallbackSrc,
  tint,
  label,
  className,
}: {
  src: string | null | undefined;
  fallbackSrc?: string | null;
  tint?: MedalTint | null;
  label?: string;
  className: string;
}) {
  const frame = titleFrame(tint);
  const silhouette = Boolean(src) && isSilhouette(tint);
  return (
    <span
      className={`inline-flex shrink-0 items-center justify-center rounded-full border-2 ${frame ? "" : `border-line-strong ${silhouette ? "bg-surface" : "bg-medal-tile"}`} ${className}`}
      style={frame ?? undefined}
    >
      <MedalIconOrGeneric src={src || fallbackSrc} tint={tint} silhouette={silhouette} label={label} tone="text-marca-noche/30" className="h-[70%] w-[70%]" />
    </span>
  );
}

// Las que faltan (1.3.E): el MISMO dibujo en un gris claro, igual en claro y en oscuro. Debajo va el gris (token
// --medalla-gris) y encima el ícono en grises, casi transparente: el tono sale parecido con un ícono oscuro o claro y el
// dibujo se sigue viendo. Todo recortado con la transparencia del propio ícono.
function Grayed({ src, className, imageClass, label }: { src: string; className: string; imageClass: string; label?: string }) {
  return (
    <span
      role={label ? "img" : undefined}
      aria-label={label}
      aria-hidden={label ? undefined : true}
      className={`relative inline-block shrink-0 bg-medalla-gris ${className}`}
      style={maskStyle(src)}
    >
      {/* eslint-disable-next-line @next/next/no-img-element -- ícono que sube el admin, de tamaño y forma libres */}
      <img src={src} alt="" aria-hidden="true" draggable={false} className={`block opacity-[0.12] grayscale ${imageClass}`} />
    </span>
  );
}

// El círculo de una medalla por conseguir: sin color de título ni fondo de color.
export function GrayMedalTile({ src, label, className }: { src: string | null | undefined; label?: string; className: string }) {
  return (
    <span className={`inline-flex shrink-0 items-center justify-center rounded-full border-2 border-line-strong bg-surface ${className}`}>
      {src ? (
        <Grayed src={src} label={label} className="h-[70%] w-[70%]" imageClass="h-full w-full object-contain" />
      ) : (
        <GenericMedalIcon className="h-[70%] w-[70%]" tone="text-medalla-gris" label={label} />
      )}
    </span>
  );
}

// La marca del título y el número, también en gris. Decorativa: el nombre ya está escrito.
export function GrayMedalBadge({ markUrl, group }: { markUrl: string | null | undefined; group: number | null | undefined }) {
  const number = levelNumber(group);
  if (!markUrl && !number) return null;
  return (
    <span aria-hidden="true" className="inline-flex items-center gap-1.5 rounded-full border border-line-strong bg-surface px-2 py-1">
      {markUrl && <Grayed src={markUrl} className="h-3.5" imageClass="h-full w-auto" />}
      {number && <span className="text-xs font-bold leading-none tracking-widest text-medalla-gris">{number}</span>}
    </span>
  );
}
