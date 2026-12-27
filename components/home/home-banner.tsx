import type { CSSProperties } from "react";
import { bannerColors, DEFAULT_BANNER_TEXT, type HomeBrand } from "@/lib/home/brand";
import { optimizedSrc } from "@/lib/home/image-src";

// Para la pantalla a la que le falta su logo: no se descarga nada.
const BLANK = "data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7";

// El banner: el logo vertical en celular y el horizontal desde 768 px. Si falta el de esa pantalla, el texto. Siempre
// es el título de la página. En oscuro, el logo con «Pintar en oscuro» se dibuja de un solo color usando su forma como
// molde (.home-logo-mask en globals.css); en claro se ve como se subió. La sombra va en el contenedor, así sigue la forma.
export function HomeBanner({ brand }: { brand: HomeBrand }) {
  const text = brand.home_banner_text ?? DEFAULT_BANNER_TEXT;
  const wide = brand.brand_logo_horizontal_url ? optimizedSrc(brand.brand_logo_horizontal_url, 600, 150) : null;
  const tall = brand.brand_logo_vertical_url ? optimizedSrc(brand.brand_logo_vertical_url, 400, 400) : null;
  const colors = bannerColors(brand);

  // En qué pantallas sale el logo y en cuáles el texto.
  const logoShown = wide && tall ? "block" : wide ? "hidden md:block" : "md:hidden";
  const textShown = wide && tall ? null : !wide && !tall ? "block" : wide ? "block md:hidden" : "hidden md:block";

  return (
    <h1 className="home-banner mat-header w-full shrink-0 text-center">
      <span className="home-banner-shadow block">
        {(wide || tall) && (
          <span
            className={`home-logo relative ${logoShown}`}
            data-paint-wide={wide && brand.logo_horizontal_paint_dark ? "" : undefined}
            data-paint-tall={tall && brand.logo_vertical_paint_dark ? "" : undefined}
            style={{ "--logo-wide": wide ? `url("${wide}")` : "none", "--logo-tall": tall ? `url("${tall}")` : "none" } as CSSProperties}
          >
            <picture>
              <source media="(min-width: 768px)" srcSet={wide ?? BLANK} />
              <img src={tall ?? BLANK} alt={DEFAULT_BANNER_TEXT} crossOrigin="anonymous" loading="eager" fetchPriority="high" />
            </picture>
            <span role="img" aria-label={DEFAULT_BANNER_TEXT} className="home-logo-mask" />
          </span>
        )}
        {textShown && (
          <span
            className={`home-banner-text ${textShown}`}
            style={{ ...(colors.light && { "--banner-color": colors.light }), ...(colors.dark && { "--banner-color-dark": colors.dark }) } as CSSProperties}
          >
            {text}
          </span>
        )}
      </span>
    </h1>
  );
}
