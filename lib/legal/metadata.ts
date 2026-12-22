import type { Metadata } from "next";

const SITE_NAME = "Estúpido Nerd TCG";

// El título de pestaña y lo que se ve al compartir el enlace. La imagen se nombra aquí porque al definir openGraph en
// una página se pierde la que Next enlaza sola desde app/.
export function legalMetadata(path: string, title: string, description: string): Metadata {
  const full = `${title} | ${SITE_NAME}`;
  const image = { url: "/opengraph-image", width: 1200, height: 630, alt: SITE_NAME };
  return {
    title: { absolute: full },
    description,
    openGraph: { title: full, description, url: path, siteName: SITE_NAME, locale: "es_CO", type: "website", images: [image] },
    twitter: { card: "summary_large_image", title: full, description, images: [image.url] },
  };
}
