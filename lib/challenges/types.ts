// Sección de retos (Arcade, ver routes.ts): tipos y constantes compartidos entre el servidor,
// el menú y el admin. Nada de esto tiene nombres de texto de interfaz del menú
// principal: ese nombre sale de game_settings.challenges_tab_label.

// slot = clave de la fila en challenge_banners y de la pestaña en
// game_settings.challenges_tabs_enabled. cycle = la pestaña «Ciclo».
export const CHALLENGE_SLOTS = ["daily", "weekly", "cycle", "season", "shop", "forge"] as const;
export type ChallengeSlot = (typeof CHALLENGE_SLOTS)[number];

// Las seis subpestañas, en este orden: su ruta dentro de Arcade y su nombre.
export const CHALLENGE_TABS: { slot: ChallengeSlot; path: string; label: string }[] = [
  { slot: "daily", path: "diario", label: "Diario" },
  { slot: "weekly", path: "semanal", label: "Semanal" },
  { slot: "cycle", path: "ciclo", label: "Ciclo" },
  { slot: "season", path: "temporada", label: "Temporada" },
  { slot: "shop", path: "tienda", label: "Tienda" },
  { slot: "forge", path: "forja", label: "Forja" },
];

export type TabsEnabled = Record<ChallengeSlot, boolean>;

export const NO_TABS_ENABLED: TabsEnabled = {
  daily: false,
  weekly: false,
  cycle: false,
  season: false,
  shop: false,
  forge: false,
};

// label: el nombre del elemento del menú principal (viene de la base). Vacío
// si todavía no se pudo leer: entonces el menú no muestra el elemento.
export type ChallengesConfig = { label: string; enabled: TabsEnabled };

export const NO_CHALLENGES: ChallengesConfig = { label: "", enabled: NO_TABS_ENABLED };

export type ChallengeBanner = {
  slot: ChallengeSlot;
  title: string | null;
  subtitle: string | null;
  // Colores del texto sobre la imagen (#rrggbb). Blanco por defecto.
  title_color: string;
  subtitle_color: string;
  image_url: string | null;
  alt_image_url: string | null;
  show_alt: boolean;
  // true: el contenido va debajo de la imagen. false: empieza en la línea 16:4 y se
  // superpone si la imagen es más alta. Una opción por imagen.
  content_below: boolean;
  alt_content_below: boolean;
  updated_at: string;
};

// Límites (los mismos que revisa la base).
export const CHALLENGES_LABEL_MAX = 24;
export const BANNER_TITLE_MAX = 80;
export const BANNER_SUBTITLE_MAX = 160;

export const BANNER_DEFAULT_TEXT_COLOR = "#FFFFFF";

// Imágenes: mismas reglas que las portadas (bucket card-images, carpeta propia).
export const BANNER_BUCKET = "card-images";
export const BANNER_FOLDER = "challenge-banners";
export const BANNER_ALLOWED_MIME = ["image/webp", "image/jpeg", "image/png"] as const;
export const BANNER_MAX_BYTES = 1024 * 1024; // 1 MB, tope duro
// El aviso por encima de 500 KB y su texto salen de lib/splash/types (weightWarning).
export const BANNER_CACHE_CONTROL = "31536000"; // un año: cada archivo tiene nombre único
// Ancho recomendado: el banner va de lado a lado de la pantalla; el alto lo elige quien
// sube la imagen.
export const BANNER_RECOMMENDED_WIDTH = 1920;
// El contenido de la subpestaña empieza, como mucho, en la línea 16:4: el 25 % del ancho
// de la pantalla (4 / 16). Si la imagen es más baja, empieza donde ella termina.
export const BANNER_OVERLAP_PERCENT = 25;
// A 1920 px de ancho, la línea cae a los 480 px de alto: 1920 × 480.
export const BANNER_RECOMMENDED_SIZE = `${BANNER_RECOMMENDED_WIDTH} × ${Math.round((BANNER_RECOMMENDED_WIDTH * BANNER_OVERLAP_PERCENT) / 100)}`;

export function tabBySlot(slot: ChallengeSlot) {
  return CHALLENGE_TABS.find((t) => t.slot === slot)!;
}

// Qué subpestañas se muestran, en su orden de siempre.
export function enabledTabs(enabled: TabsEnabled) {
  return CHALLENGE_TABS.filter((t) => enabled[t.slot]);
}

export function hasAnyTab(config: ChallengesConfig): boolean {
  return config.label.trim() !== "" && enabledTabs(config.enabled).length > 0;
}

// Lee el JSON de la base sin confiar en su forma: cualquier cosa que no sea
// exactamente true queda apagada.
export function parseTabsEnabled(raw: unknown): TabsEnabled {
  const source = raw && typeof raw === "object" && !Array.isArray(raw) ? (raw as Record<string, unknown>) : {};
  return Object.fromEntries(CHALLENGE_SLOTS.map((slot) => [slot, source[slot] === true])) as TabsEnabled;
}

// De la URL pública de Storage saca la ruta dentro del bucket, pero SOLO si
// está en la carpeta challenge-banners/ (para no poder borrar nunca nada de otro
// lado).
export function bannerPathFromUrl(url: string | null): string | null {
  if (!url) return null;
  const marker = `/storage/v1/object/public/${BANNER_BUCKET}/`;
  const index = url.indexOf(marker);
  if (index === -1) return null;
  let path: string;
  try {
    path = decodeURIComponent(url.slice(index + marker.length).split("?")[0]);
  } catch {
    return null;
  }
  return path.startsWith(`${BANNER_FOLDER}/`) && !path.includes("..") ? path : null;
}

// Lo que se muestra: la imagen (la especial si está encendida y existe; si no, la normal)
// y si para esa imagen el contenido va debajo.
export function visibleContentBelow(
  banner: Pick<ChallengeBanner, "alt_image_url" | "show_alt" | "content_below" | "alt_content_below">,
): boolean {
  return banner.show_alt && banner.alt_image_url ? banner.alt_content_below : banner.content_below;
}

// La imagen que se muestra: la especial si está encendida y existe; si no, la normal.
export function visibleBannerImage(banner: Pick<ChallengeBanner, "image_url" | "alt_image_url" | "show_alt">): string | null {
  if (banner.show_alt && banner.alt_image_url) return banner.alt_image_url;
  return banner.image_url;
}
