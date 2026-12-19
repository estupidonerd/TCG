// Lo que se puede revisar de un archivo de imagen en el NAVEGADOR al elegirlo: sus medidas y, en un cover, si el centro
// (la zona de la ilustración) es transparente. Solo se llama desde componentes de cliente.
import { COVER } from "./standards.ts";
import { artSamplePoints, centerIsTransparent } from "./window-check.ts";

export type PickedImage = { width: number; height: number; centerTransparent: boolean | null };

export async function inspectImage(file: File, isCover: boolean): Promise<PickedImage | null> {
  let bitmap: ImageBitmap;
  try {
    bitmap = await createImageBitmap(file);
  } catch {
    return null;
  }
  const { width, height } = bitmap;
  let centerTransparent: boolean | null = null;
  if (isCover && width === COVER.width && height === COVER.height) {
    const canvas = document.createElement("canvas");
    canvas.width = width;
    canvas.height = height;
    const ctx = canvas.getContext("2d", { willReadFrequently: true });
    if (ctx) {
      ctx.drawImage(bitmap, 0, 0);
      const alphas = artSamplePoints().map((p) => ctx.getImageData(Math.min(p.x, width - 1), Math.min(p.y, height - 1), 1, 1).data[3]);
      centerTransparent = centerIsTransparent(alphas);
    }
  }
  bitmap.close();
  return { width, height, centerTransparent };
}
