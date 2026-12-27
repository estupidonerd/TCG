import { getImageProps } from "next/image";

// La dirección de la imagen ya optimizada (WebP, mismo dominio). La usan la imagen y la máscara de pintar en oscuro, así
// se pide una sola vez. width es el ancho en pantalla: se pide al doble, para pantallas de alta densidad.
export function optimizedSrc(url: string, width: number, height: number): string {
  return getImageProps({ src: url, alt: "", width, height }).props.src;
}
