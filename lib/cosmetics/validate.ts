// Validación de los archivos de un cosmético: formato, peso y medidas exactas. Lo usan el navegador (para avisar al
// elegir el archivo) y el servidor (que es quien manda). Todo puro para poder probarlo.
import {
  COSMETIC_MAX_BYTES,
  FILE_LABELS,
  FILE_MIME,
  FILE_SIZE,
  type CosmeticFileKind,
} from "./standards.ts";

export function formatMb(bytes: number): string {
  return `${(bytes / (1024 * 1024)).toFixed(1).replace(".", ",")} MB`;
}

export function mimeError(file: CosmeticFileKind, mime: string): string | null {
  if ((FILE_MIME[file] as readonly string[]).includes(mime)) return null;
  return file === "cover"
    ? "El cover tiene que ser PNG o WebP (necesita transparencia)."
    : `El ${FILE_LABELS[file].toLowerCase()} tiene que ser PNG, WebP o JPG.`;
}

export function sizeError(bytes: number): string | null {
  if (bytes <= COSMETIC_MAX_BYTES) return null;
  return `El archivo pesa ${formatMb(bytes)} y el máximo es ${formatMb(COSMETIC_MAX_BYTES)}. Comprímelo o conviértelo a WebP.`;
}

// Las medidas tienen que ser exactas: el cover se dibuja asumiendo dónde está la ventana.
export function dimensionsError(file: CosmeticFileKind, width: number, height: number): string | null {
  const want = FILE_SIZE[file];
  if (width === want.width && height === want.height) return null;
  return `${FILE_LABELS[file]}: la imagen mide ${width} × ${height} px y tiene que medir exactamente ${want.width} × ${want.height} px.`;
}

// Todo junto, en el orden en que conviene decirlo.
export function fileError(file: CosmeticFileKind, info: { mime: string; bytes: number; width: number; height: number }): string | null {
  return mimeError(file, info.mime) ?? sizeError(info.bytes) ?? dimensionsError(file, info.width, info.height);
}

// Una skin necesita al menos el cover o el mat; un dorso, su archivo.
export function cosmeticFilesError(
  kind: "skin" | "back",
  files: { cover: boolean; mat: boolean; back: boolean },
): string | null {
  if (kind === "skin") {
    if (!files.cover && !files.mat) return "Una skin necesita al menos el cover o el mat.";
    return null;
  }
  return files.back ? null : "Un dorso necesita su archivo.";
}
