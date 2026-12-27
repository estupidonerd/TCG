import { HomeBanner } from "@/components/home/home-banner";
import { HomeCards } from "@/components/home/home-cards";
import { SplashLayer } from "@/components/splash/splash-layer";
import { getHomeBrand } from "@/lib/home/get-brand";
import { getActiveSplash } from "@/lib/splash/get-active-splash";

export const metadata = { title: "Inicio" };

// El Home: banner y las cuatro tarjetas, sin menú. El fondo es la portada activa (la misma del login) y, si la hay,
// tapa el mat del jugador (y entonces no hacen falta sus cajas: data-no-mat); sin portada, el fondo normal. La forma sin scroll está en globals.css (data-home).
export default async function HomePage() {
  const [brand, splash] = await Promise.all([getHomeBrand(), getActiveSplash()]);

  return (
    <main data-home="" data-home-bg={splash ? "" : undefined} data-no-mat={splash ? "" : undefined}>
      {splash && (
        <div aria-hidden="true" className="pointer-events-none fixed inset-0 -z-[5] bg-marca-noche">
          <SplashLayer
            imageUrl={splash.image_url}
            focusX={splash.focus_x}
            focusY={splash.focus_y}
            overlayOpacity={splash.overlay_opacity}
            priority
          />
        </div>
      )}
      <HomeBanner brand={brand} />
      <div className="home-area">
        <HomeCards brand={brand} />
      </div>
    </main>
  );
}
