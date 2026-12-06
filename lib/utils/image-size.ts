// Medidas mínimas (en píxeles) para que una imagen se imprima con buena
// calidad a 300 ppp: carta 63 mm de ancho = 744 px; postal 100 x 150 mm =
// 1181 x 1772 px. Solo sirven para avisar en el admin, nunca para impedir
// guardar una carta.
export const PRINT_MIN_WIDTH_CARD = 744;
export const PRINT_MIN_WIDTH_POSTAL = 1181;
export const PRINT_MIN_HEIGHT_POSTAL = 1772;

export type ImageSize = { width: number; height: number };

// Lee las dimensiones reales de un archivo de imagen en el navegador.
// Devuelve null si el archivo no se puede decodificar como imagen.
export function readImageSize(file: File): Promise<ImageSize | null> {
  return new Promise((resolve) => {
    const url = URL.createObjectURL(file);
    const img = new Image();
    img.onload = () => {
      resolve({ width: img.naturalWidth, height: img.naturalHeight });
      URL.revokeObjectURL(url);
    };
    img.onerror = () => {
      resolve(null);
      URL.revokeObjectURL(url);
    };
    img.src = url;
  });
}
