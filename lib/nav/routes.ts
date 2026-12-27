// Las rutas del jugador y sus redirecciones viven SOLO aquí. No importa nada: también la lee next.config.ts, que no
// resuelve «@/».

export const PATHS = {
  home: "/home",
  // Colección
  coleccion: "/coleccion",
  sobres: "/sobres",
  mazos: "/mazos",
  imprimir: "/imprimir",
  // Mercado
  tienda: "/mercado/tienda",
  intercambios: "/intercambios",
  amigos: "/contactos",
  // Taller
  forja: "/taller/forja",
  estilos: "/taller/estilos",
  // Fuera de las secciones (avatar, encabezado y Ajustes)
  canjear: "/canjear",
  buzon: "/regalos",
  ajustes: "/ajustes",
  ayuda: "/ayuda",
  medallas: "/medallas",
} as const;

export const ARCADE_BASE = "/arcade";

// Las seis pestañas que configura el admin salen de la misma lista, pero Tienda y Forja ya no cuelgan de Arcade.
const MOVED_TABS: Record<string, string> = { tienda: PATHS.tienda, forja: PATHS.forja };

// «/arcade», «/arcade/<subpestaña>» o, para Tienda y Forja, su ruta en Mercado y en Taller.
export function arcadePath(sub?: string): string {
  if (!sub) return ARCADE_BASE;
  return MOVED_TABS[sub] ?? `${ARCADE_BASE}/${sub}`;
}

// Cada ruta vieja y la nueva. El orden importa: las concretas van antes que la general de «/retos», para que todas
// lleguen en un solo salto.
export const MOVED_ROUTES: readonly (readonly [from: string, to: string])[] = [
  ["/arcade/tienda", PATHS.tienda],
  ["/arcade/forja", PATHS.forja],
  // «Personalizar» era una sección de Ajustes, no una página; por si alguien escribió una dirección así.
  ["/personalizar", PATHS.estilos],
  ["/ajustes/personalizar", PATHS.estilos],
  // La sección Arcade antes se llamaba «Retos».
  ["/retos/tienda", PATHS.tienda],
  ["/retos/forja", PATHS.forja],
  ["/retos/legendaria", `${ARCADE_BASE}/ciclo`],
  ["/retos", ARCADE_BASE],
];

// Redirecciones permanentes (308) de cada ruta vieja y de sus subrutas. Next conserva los parámetros; lo que va
// después de «#» lo conserva el navegador.
export function legacyRedirects(): { source: string; destination: string; permanent: true }[] {
  return MOVED_ROUTES.flatMap(([from, to]) => [
    { source: from, destination: to, permanent: true as const },
    { source: `${from}/:path*`, destination: `${to}/:path*`, permanent: true as const },
  ]);
}
