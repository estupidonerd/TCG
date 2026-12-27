// Las rutas del admin viven SOLO aquí: de esta lista salen el menú, las pestañas, las tarjetas de Inicio, las raíces de
// cada menú, las redirecciones de las rutas viejas y a dónde refresca cada acción. No importa nada: también la lee
// next.config.ts, que no resuelve «@/».
//
// Toda pantalla nueva del admin se agrega aquí y entra en un menú; si no encaja en ninguno, se pregunta.

export const ADMIN = {
  inicio: "/admin",

  coleccion: "/admin/coleccion",
  cartas: "/admin/coleccion/cartas",
  cartaNueva: "/admin/coleccion/cartas/nueva",
  cartasSubidaMasa: "/admin/coleccion/cartas/subida-masa",
  expansiones: "/admin/coleccion/expansiones",
  expansionNueva: "/admin/coleccion/expansiones/nueva",
  sobres: "/admin/coleccion/sobres",
  sobreNuevo: "/admin/coleccion/sobres/nueva",
  diseno: "/admin/coleccion/diseno",

  arcade: "/admin/arcade",
  diario: "/admin/arcade/diario",
  semanal: "/admin/arcade/semanal",
  ciclo: "/admin/arcade/ciclo",
  temporada: "/admin/arcade/temporada",
  podcast: "/admin/arcade/podcast",
  podcastEpisodios: "/admin/arcade/podcast/episodios",
  podcastFrases: "/admin/arcade/podcast/frases",
  podcastVer: "/admin/arcade/podcast/ver",

  mercado: "/admin/mercado",
  tienda: "/admin/mercado/tienda",
  forja: "/admin/mercado/forja",
  estilos: "/admin/mercado/estilos",

  entregas: "/admin/entregas",
  regalos: "/admin/entregas/regalos",
  codigos: "/admin/entregas/codigos",
  automaticos: "/admin/entregas/automaticos",
  automaticosReglas: "/admin/entregas/automaticos/reglas",
  automaticosJugadores: "/admin/entregas/automaticos/jugadores",
  patreon: "/admin/entregas/patreon",
  premioBeta: "/admin/entregas/premio-beta",

  comunidad: "/admin/comunidad",
  usuarios: "/admin/comunidad/usuarios",
  medallas: "/admin/comunidad/medallas",
  medallasDiseno: "/admin/comunidad/medallas/diseno",
  medallasTitulos: "/admin/comunidad/medallas/titulos",
  feedback: "/admin/comunidad/feedback",
  votos: "/admin/comunidad/votos",

  sitio: "/admin/sitio",
  acceso: "/admin/sitio/acceso",
  home: "/admin/sitio/home",
  portadas: "/admin/sitio/home/portadas",
  portadaNueva: "/admin/sitio/home/portadas/nueva",
  banners: "/admin/sitio/banners",
  pestanas: "/admin/sitio/pestanas",
  ajustes: "/admin/sitio/ajustes",
} as const;

export type AdminTab = { href: string; label: string };
export type AdminMenu = { key: string; label: string; root: string; items: AdminTab[] };

export const ADMIN_HOME: AdminTab = { href: ADMIN.inicio, label: "Inicio" };

// Los seis menús y lo que cuelga de cada uno. La raíz de un menú redirige a su primer elemento.
export const ADMIN_MENUS: AdminMenu[] = [
  {
    key: "coleccion",
    label: "Colección",
    root: ADMIN.coleccion,
    items: [
      { href: ADMIN.cartas, label: "Cartas" },
      { href: ADMIN.expansiones, label: "Expansiones" },
      { href: ADMIN.sobres, label: "Sobres" },
      { href: ADMIN.diseno, label: "Diseño" },
    ],
  },
  {
    key: "arcade",
    label: "Arcade",
    root: ADMIN.arcade,
    items: [
      { href: ADMIN.diario, label: "Diario" },
      { href: ADMIN.semanal, label: "Semanal" },
      { href: ADMIN.ciclo, label: "Ciclo" },
      { href: ADMIN.temporada, label: "Temporada" },
      { href: ADMIN.podcast, label: "Podcast" },
    ],
  },
  {
    key: "mercado",
    label: "Mercado",
    root: ADMIN.mercado,
    items: [
      { href: ADMIN.tienda, label: "Tienda" },
      { href: ADMIN.forja, label: "Forja" },
      { href: ADMIN.estilos, label: "Estilos" },
    ],
  },
  {
    key: "entregas",
    label: "Entregas",
    root: ADMIN.entregas,
    items: [
      { href: ADMIN.regalos, label: "Regalos" },
      { href: ADMIN.codigos, label: "Códigos" },
      { href: ADMIN.automaticos, label: "Automáticos" },
      { href: ADMIN.patreon, label: "Patreon" },
      // Se retira del menú el 7 de febrero de 2027, no antes.
      { href: ADMIN.premioBeta, label: "Premio beta" },
    ],
  },
  {
    key: "comunidad",
    label: "Comunidad",
    root: ADMIN.comunidad,
    items: [
      { href: ADMIN.usuarios, label: "Usuarios" },
      { href: ADMIN.medallas, label: "Medallas" },
      { href: ADMIN.feedback, label: "Feedback" },
    ],
  },
  {
    key: "sitio",
    label: "Sitio",
    root: ADMIN.sitio,
    items: [
      { href: ADMIN.acceso, label: "Acceso" },
      { href: ADMIN.home, label: "Home" },
      { href: ADMIN.banners, label: "Banners" },
      { href: ADMIN.pestanas, label: "Pestañas" },
      { href: ADMIN.ajustes, label: "Ajustes" },
    ],
  },
];

// Las pestañas internas de las pantallas que las tienen.
export const PODCAST_TABS: AdminTab[] = [
  { href: ADMIN.podcastEpisodios, label: "Importar episodios" },
  { href: ADMIN.podcastFrases, label: "Importar frases" },
  { href: ADMIN.podcastVer, label: "Ver y buscar" },
];

export const AUTOMATICOS_TABS: AdminTab[] = [
  { href: ADMIN.automaticosReglas, label: "Reglas" },
  { href: ADMIN.automaticosJugadores, label: "Jugadores" },
];

export const MEDALLAS_TABS: AdminTab[] = [
  { href: ADMIN.medallasDiseno, label: "Diseño" },
  { href: ADMIN.medallasTitulos, label: "Títulos" },
];

// La pestaña o el elemento de menú es el activo en su ruta y en sus subrutas.
export function isAdminActive(href: string, pathname: string): boolean {
  if (href === ADMIN.inicio) return pathname === href;
  return pathname === href || pathname.startsWith(`${href}/`);
}

// En qué menú se está, por la raíz del menú o por alguno de sus elementos.
export function adminMenuOf(pathname: string): AdminMenu | null {
  return (
    ADMIN_MENUS.find((menu) => isAdminActive(menu.root, pathname) || menu.items.some((item) => isAdminActive(item.href, pathname))) ??
    null
  );
}

// Cada ruta vieja y la nueva, en un solo salto. «sub» indica que también se lleva lo que cuelga de ella. Las concretas
// van antes que las generales. Los parámetros se conservan solos.
export const ADMIN_MOVED: readonly { from: string; to: string; sub?: boolean }[] = [
  { from: "/admin/cards/new", to: ADMIN.cartaNueva },
  { from: "/admin/cards", to: ADMIN.cartas, sub: true },
  { from: "/admin/sets/new", to: ADMIN.expansionNueva },
  { from: "/admin/sets", to: ADMIN.expansiones, sub: true },
  { from: "/admin/packs/new", to: ADMIN.sobreNuevo },
  { from: "/admin/packs", to: ADMIN.sobres, sub: true },

  { from: "/admin/retos/banners", to: ADMIN.banners },
  { from: "/admin/retos/pestanas", to: ADMIN.pestanas },
  { from: "/admin/retos/diario", to: ADMIN.diario },
  { from: "/admin/retos/semana", to: ADMIN.semanal },
  { from: "/admin/retos/legendaria", to: ADMIN.ciclo },
  { from: "/admin/retos/temporada", to: ADMIN.temporada },
  { from: "/admin/retos/forja", to: ADMIN.forja },
  { from: "/admin/retos/tienda", to: ADMIN.tienda },
  { from: "/admin/retos", to: ADMIN.banners },
  { from: "/admin/podcast", to: ADMIN.podcast, sub: true },

  { from: "/admin/regalos", to: ADMIN.regalos },
  // Monedas y objetos se dan desde Regalos (el ícono de la moneda quedó en Ajustes) y el modo masivo también.
  { from: "/admin/monedas", to: ADMIN.regalos },
  { from: "/admin/sobres-automaticos/masivo", to: `${ADMIN.regalos}?seccion=masivo` },
  { from: "/admin/codes", to: ADMIN.codigos },
  { from: "/admin/sobres-automaticos/reglas", to: ADMIN.automaticosReglas },
  { from: "/admin/sobres-automaticos/jugadores", to: ADMIN.automaticosJugadores },
  { from: "/admin/sobres-automaticos", to: ADMIN.automaticos },
  { from: "/admin/patreon", to: ADMIN.patreon },
  { from: "/admin/premio-beta", to: ADMIN.premioBeta },

  { from: "/admin/usuarios", to: ADMIN.usuarios },
  { from: "/admin/medallas", to: ADMIN.medallasDiseno },
  { from: "/admin/titulos", to: ADMIN.medallasTitulos },
  { from: "/admin/feedback", to: ADMIN.feedback },
  { from: "/admin/votos", to: ADMIN.votos },

  { from: "/admin/portada/fondo/nueva", to: ADMIN.portadaNueva },
  { from: "/admin/portada/fondo", to: ADMIN.home },
  { from: "/admin/portada/acceso", to: ADMIN.acceso },
  { from: "/admin/portada", to: ADMIN.acceso },
  { from: "/admin/ajustes", to: ADMIN.ajustes },
];

// Redirecciones permanentes (308) de las rutas viejas del admin.
export function adminRedirects(): { source: string; destination: string; permanent: true }[] {
  const moved = ADMIN_MOVED.flatMap(({ from, to, sub }) => [
    { source: from, destination: to, permanent: true as const },
    ...(sub ? [{ source: `${from}/:path*`, destination: `${to}/:path*`, permanent: true as const }] : []),
  ]);
  // La edición de una portada lleva su id.
  return [...moved, { source: "/admin/portada/fondo/:id", destination: `${ADMIN.portadas}/:id`, permanent: true }];
}
