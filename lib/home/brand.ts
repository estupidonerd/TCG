// Lo que el admin sube para el Home y la barra (columnas de game_settings). Puro: la lectura está en get-brand.ts.

export const BRAND_IMAGE_SLOTS = [
  "brand_logo_vertical_url",
  "brand_logo_horizontal_url",
  "home_icon_url",
  "home_card_collection_url",
  "home_card_arcade_url",
  "home_card_market_url",
  "home_card_workshop_url",
] as const;
export type BrandImageSlot = (typeof BRAND_IMAGE_SLOTS)[number];

export const BRAND_COLUMNS = [...BRAND_IMAGE_SLOTS, "home_banner_text"].join(", ");

// Cómo se ven en claro y en oscuro (20261130000000_home_brand_style). Va en una consulta aparte: si esa migración no
// está en el proyecto, las imágenes siguen saliendo y esto toma sus valores por defecto.
export const PAINT_FLAGS = ["logo_horizontal_paint_dark", "logo_vertical_paint_dark", "home_icon_paint_dark"] as const;
export type PaintFlag = (typeof PAINT_FLAGS)[number];
export const BRAND_STYLE_COLUMNS = [...PAINT_FLAGS, "home_banner_color", "home_banner_dark_distinct", "home_banner_color_dark"].join(", ");

// El interruptor «Pintar en oscuro» que corresponde a cada imagen.
export const PAINT_FLAG_OF: Partial<Record<BrandImageSlot, PaintFlag>> = {
  brand_logo_horizontal_url: "logo_horizontal_paint_dark",
  brand_logo_vertical_url: "logo_vertical_paint_dark",
  home_icon_url: "home_icon_paint_dark",
};

export type HomeBrand = Record<BrandImageSlot, string | null> &
  Record<PaintFlag, boolean> & {
    home_banner_text: string | null;
    home_banner_color: string | null; // nulo = el rojo de la marca
    home_banner_dark_distinct: boolean;
    home_banner_color_dark: string | null;
  };

export const DEFAULT_BANNER_TEXT = "Estúpido Nerd TCG";
export const BANNER_TEXT_MAX = 40;
// Lo que muestran los selectores de color cuando no se ha elegido ninguno: el rojo de la marca.
export const DEFAULT_BANNER_COLOR = "#FF3333";

// Los colores van a estilos: solo #RRGGBB (la base lo exige con la misma regla).
export function isHexColor(value: unknown): value is string {
  return typeof value === "string" && /^#[0-9A-Fa-f]{6}$/.test(value);
}

// El color del texto del banner en cada tema. Nulo = el rojo de la marca. En oscuro, el mismo de claro salvo que el
// interruptor esté encendido y haya un color oscuro elegido.
export function bannerColors(brand: Pick<HomeBrand, "home_banner_color" | "home_banner_dark_distinct" | "home_banner_color_dark">): {
  light: string | null;
  dark: string | null;
} {
  const light = isHexColor(brand.home_banner_color) ? brand.home_banner_color : null;
  const dark = brand.home_banner_dark_distinct && isHexColor(brand.home_banner_color_dark) ? brand.home_banner_color_dark : light;
  return { light, dark };
}

// Imágenes: bucket público card-images, carpeta propia. El servidor las sirve en WebP (next/image).
export const BRAND_BUCKET = "card-images";
export const BRAND_FOLDER = "site";
export const BRAND_MIME: Record<string, string> = { "image/webp": "webp", "image/png": "png", "image/jpeg": "jpg" };
// El hosting corta los envíos de más de 4,5 MB sin explicar nada.
export const BRAND_MAX_BYTES = 4 * 1024 * 1024;

export function emptyBrand(): HomeBrand {
  return {
    ...(Object.fromEntries(BRAND_IMAGE_SLOTS.map((slot) => [slot, null])) as Record<BrandImageSlot, null>),
    // «Pintar en oscuro» nace encendido.
    logo_horizontal_paint_dark: true,
    logo_vertical_paint_dark: true,
    home_icon_paint_dark: true,
    home_banner_text: null,
    home_banner_color: null,
    home_banner_dark_distinct: false,
    home_banner_color_dark: null,
  };
}

// Lee la fila sin confiar en su forma: lo que no sea un texto con contenido cuenta como vacío, un color que no sea
// #RRGGBB no se usa y un interruptor que no llegó queda en su valor por defecto.
export function parseBrand(row: unknown): HomeBrand {
  const source = row && typeof row === "object" ? (row as Record<string, unknown>) : {};
  const text = (key: string) => {
    const value = source[key];
    return typeof value === "string" && value.trim() !== "" ? value.trim() : null;
  };
  const color = (key: string) => (isHexColor(source[key]) ? (source[key] as string) : null);
  const brand = emptyBrand();
  for (const slot of BRAND_IMAGE_SLOTS) brand[slot] = text(slot);
  for (const flag of PAINT_FLAGS) brand[flag] = source[flag] !== false;
  brand.home_banner_text = text("home_banner_text");
  brand.home_banner_color = color("home_banner_color");
  brand.home_banner_dark_distinct = source.home_banner_dark_distinct === true;
  brand.home_banner_color_dark = color("home_banner_color_dark");
  return brand;
}

export function isPaintFlag(value: unknown): value is PaintFlag {
  return (PAINT_FLAGS as readonly unknown[]).includes(value);
}

export function isBrandSlot(value: unknown): value is BrandImageSlot {
  return (BRAND_IMAGE_SLOTS as readonly unknown[]).includes(value);
}

// De la URL pública saca la ruta dentro del bucket, pero SOLO si está en la carpeta site/ (para no borrar nunca nada
// de otro lado).
export function brandPathFromUrl(url: string | null): string | null {
  if (!url) return null;
  const marker = `/storage/v1/object/public/${BRAND_BUCKET}/`;
  const index = url.indexOf(marker);
  if (index === -1) return null;
  const path = url.slice(index + marker.length).split("?")[0];
  return new RegExp(`^${BRAND_FOLDER}/[0-9a-f-]{36}\\.(png|jpg|webp)$`).test(path) ? path : null;
}
