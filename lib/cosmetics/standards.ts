// Medidas y reglas de los cosméticos. Son el ESTÁNDAR del juego (aprobado por Juan): todas las skins y dorsos las
// cumplen, y la pantalla las dibuja asumiéndolas. Todo puro para poder probarlo.

// El cover: una capa decorativa transparente del MISMO tamaño y proporción que la carta (5:7), con el centro transparente.
// Se pone encima de la carta, dentro de su cara frontal, para decorar el marco genérico (adornos en esquinas, bordes…):
// gira con la carta y la recortan sus esquinas redondeadas. No cambia el tamaño de la carta.
export const COVER = {
  width: 1000,
  height: 1400,
  // La zona central que tiene que quedar transparente: la de la ilustración. Es el rectángulo central de 70 % x 70 %
  // (15 % de margen por lado): x 150–850, y 210–1190.
  art: { x: 150, y: 210, width: 700, height: 980 },
} as const;

// El mat: un patrón que se repite como fondo. 512 × 512 sin costuras, mostrado a 256 px (pantallas retina).
export const MAT = { size: 512, displaySize: 256 } as const;

// El dorso de la carta en pantalla: 5:7, a sangre (la carta ya redondea las esquinas).
export const BACK = { width: 1000, height: 1400 } as const;

export const COSMETIC_BUCKET = "cosmetics";
// El mismo límite del bucket (3 MB por archivo).
export const COSMETIC_MAX_BYTES = 3 * 1024 * 1024;

// Qué parte de un cosmético es un archivo.
export type CosmeticFileKind = "cover" | "mat" | "back";

export const FILE_LABELS: Record<CosmeticFileKind, string> = { cover: "Cover", mat: "Mat", back: "Dorso" };

export const FILE_MIME: Record<CosmeticFileKind, readonly string[]> = {
  // El cover necesita transparencia: PNG o WebP (el JPG no la tiene).
  cover: ["image/png", "image/webp"],
  mat: ["image/png", "image/webp", "image/jpeg"],
  back: ["image/png", "image/webp", "image/jpeg"],
};

export const FILE_EXTENSIONS: Record<string, string> = { "image/png": "png", "image/webp": "webp", "image/jpeg": "jpg" };

export const FILE_SIZE: Record<CosmeticFileKind, { width: number; height: number }> = {
  cover: { width: COVER.width, height: COVER.height },
  mat: { width: MAT.size, height: MAT.size },
  back: { width: BACK.width, height: BACK.height },
};

// El velo sobre el mat (con tokens: se adapta al modo oscuro de 1.7.B). El 60 % se ajusta con la vista previa del admin.
export const MAT_VEIL_CLASS = "bg-page/60";

// Las ayudas que ve el admin al lado de cada archivo: el tamaño y la proporción exactos.
export const FILE_HINTS: Record<CosmeticFileKind, string> = {
  cover:
    "PNG o WebP con transparencia, exactamente 1000 × 1400 px (5:7, la misma proporción que la carta y que el dorso). Es una capa que se pone ENCIMA de la carta para decorar su marco (adornos en las esquinas, los bordes…): no la rodea ni la agranda. El centro, la zona de la ilustración (x 150–850, y 210–1190 px), tiene que quedar TRANSPARENTE.",
  mat: "PNG, WebP o JPG de exactamente 512 × 512 px, sin costuras: es un patrón que se repite como fondo (se muestra a 256 px).",
  back: "PNG, WebP o JPG de exactamente 1000 × 1400 px (5:7, la proporción de la carta), a sangre: la carta ya redondea las esquinas.",
};
