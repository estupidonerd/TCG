// La ruta de la sección Arcade vive SOLO aquí: ningún otro archivo escribe el texto de la ruta, todos
// la arman con arcadePath(). No importa nada (también la lee next.config.ts, que no resuelve «@/»).

export const ARCADE_BASE = "/arcade";

// «/arcade» o «/arcade/<subpestaña>».
export function arcadePath(sub?: string): string {
  return sub ? `${ARCADE_BASE}/${sub}` : ARCADE_BASE;
}

// La ruta que tenía la sección antes (se conserva solo para redirigirla) y las subpestañas que
// cambiaron de nombre en la ruta.
const OLD_BASE = "/retos";
const RENAMED_TABS: Record<string, string> = { legendaria: "ciclo" };

// Redirecciones permanentes (308) de la ruta vieja a la nueva. Next conserva la query; el hash lo
// conserva el navegador. Las subpestañas renombradas van primero para que ganen a la regla general.
export function legacyRedirects(): { source: string; destination: string; permanent: true }[] {
  const renamed = Object.entries(RENAMED_TABS).flatMap(([from, to]) => [
    { source: `${OLD_BASE}/${from}`, destination: arcadePath(to), permanent: true as const },
    { source: `${OLD_BASE}/${from}/:path*`, destination: `${arcadePath(to)}/:path*`, permanent: true as const },
  ]);
  return [
    ...renamed,
    { source: OLD_BASE, destination: ARCADE_BASE, permanent: true },
    { source: `${OLD_BASE}/:path*`, destination: `${ARCADE_BASE}/:path*`, permanent: true },
  ];
}
