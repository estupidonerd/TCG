import type { CSSProperties } from "react";
import { optimizedSrc } from "@/lib/home/image-src";

export type HomeIconImage = { url: string | null; paintDark: boolean };

// El ícono de Home: la imagen que sube el admin o, sin ella, el rayo del sitio (calcado de app/icon.png). En oscuro, la
// imagen con «Pintar en oscuro» se dibuja del color del texto usando su forma como molde. Es decorativo: el enlace que
// lo contiene ya se llama «Inicio».
export function HomeIcon({ url, paintDark }: HomeIconImage) {
  if (url) {
    const src = optimizedSrc(url, 32, 32);
    return (
      <span className="home-icon relative block h-8 w-8" data-paint={paintDark ? "" : undefined} style={{ "--home-icon": `url("${src}")` } as CSSProperties}>
        {/* eslint-disable-next-line @next/next/no-img-element -- ya optimizada por next/image (getImageProps) */}
        <img src={src} alt="" width={32} height={32} crossOrigin="anonymous" className="h-8 w-8 object-contain" />
        <span aria-hidden="true" className="home-icon-mask" />
      </span>
    );
  }
  return (
    <svg aria-hidden="true" viewBox="40 95 785 675" className="h-8 w-8">
      <path d="M48 402 368 137l32 85 122-101 33 85 126-101 104 280-318 260-34-81-122 98-34-83-122 96Z" fill="var(--marca-rojo)" />
      <path d="M86 412 354 190l32 84 123-99 33 85 124-100 48 130-267 217-34-84-122 101-33-84-122 100Z" fill="var(--marca-amarillo)" />
      <path d="m155 675 122-96 32 84-122 97Zm156-13 122-98 33 82-124 99Zm156-17 318-260 32 80-318 265Z" fill="var(--marca-violeta)" />
    </svg>
  );
}
