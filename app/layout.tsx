import type { Metadata, Viewport } from "next";
import { Titillium_Web } from "next/font/google";
import "./globals.css";
import { headers } from "next/headers";
import { createClient } from "@/lib/supabase/server";
import { getAccessState } from "@/lib/access/get-access-state";
import { UserProvider } from "@/components/providers/user-provider";
import { SiteFooter } from "@/components/legal/site-footer";
import { PackOpeningProvider } from "@/components/providers/pack-opening-provider";
import { PackBaseImageProvider } from "@/components/providers/pack-base-image-provider";
import { VoteStatusProvider } from "@/components/providers/vote-status-provider";
import { GiftStatusProvider } from "@/components/providers/gift-status-provider";
import { WalletProvider } from "@/components/providers/wallet-provider";
import { MedalProvider } from "@/components/providers/medal-provider";
import { ChallengesProvider } from "@/components/providers/challenges-provider";
import { EquippedCosmeticsProvider } from "@/components/cosmetics/equipped-provider";
import { PlayerMat } from "@/components/cosmetics/player-mat";
import { getChallengesConfig } from "@/lib/challenges/get-config";
import { GiftNotice } from "@/components/gifts/gift-notice";
import { MedalDelivery } from "@/components/medals/medal-delivery";
import { PatreonNotice } from "@/components/patreon/patreon-notice";
import { TourProvider } from "@/components/tour/tour-provider";
import { isNewAccount, shouldShowTour } from "@/lib/tour/rules";
import { getPendingBetaReward } from "@/lib/beta/pending";
import { WELCOME_SHIELD_KEY, type PlayerReward } from "@/lib/beta/reward";
import { TOUR_KEY } from "@/lib/tour/texts";
import { VotePrompt } from "@/components/votes/vote-prompt";
import { isVoteOpen } from "@/lib/config/vote";
import { SiteHeader } from "@/components/nav/site-header";
import { NavProvider } from "@/components/nav/nav-provider";
import { getHomeBrand } from "@/lib/home/get-brand";
import { PlayerNoticeBar } from "@/components/access/player-notice-bar";
import { FeedbackButton } from "@/components/feedback/feedback-button";
import type { GameSettings } from "@/lib/supabase/types";
import type { MyCosmetics } from "@/lib/cosmetics/types";
import { equippedFrom } from "@/lib/cosmetics/equipped";
import { getMyCosmetics } from "@/lib/cosmetics/get-my-cosmetics";
import { ThemeProvider } from "@/components/providers/theme-provider";
import { THEME_SCRIPT } from "@/lib/theme/theme";

const titilliumWeb = Titillium_Web({
  variable: "--font-titillium-web",
  subsets: ["latin"],
  weight: ["300", "400", "900"],
});

const SITE_URL = "https://tcg.estupidonerd.com";
const SITE_NAME = "Estúpido Nerd TCG";
const SITE_DESCRIPTION =
  "Canjea códigos, arma tu colección e intercambia cartas con otros jugadores del podcast Estúpido Nerd.";

// opengraph-image.tsx / icon.tsx / apple-icon.tsx / manifest.ts (todos en
// este mismo directorio) se enlazan solos en el <head> -- Next los detecta
// por convención de archivo, no hace falta declararlos acá.
export const metadata: Metadata = {
  metadataBase: new URL(SITE_URL),
  title: {
    default: SITE_NAME,
    template: `%s · ${SITE_NAME}`,
  },
  description: SITE_DESCRIPTION,
  openGraph: {
    title: SITE_NAME,
    description: SITE_DESCRIPTION,
    url: SITE_URL,
    siteName: SITE_NAME,
    locale: "es_CO",
    type: "website",
  },
  twitter: {
    card: "summary_large_image",
    title: SITE_NAME,
    description: SITE_DESCRIPTION,
  },
};

export const viewport: Viewport = {
  themeColor: "#eaeff4",
};

export default async function RootLayout({
  children,
}: Readonly<{
  children: React.ReactNode;
}>) {
  const supabase = await createClient();
  const [
    {
      data: { user },
    },
    { data: settings },
    accessState,
    requestHeaders,
    challenges,
    brand,
  ] = await Promise.all([
    supabase.auth.getUser(),
    // La fuente de las cartas y la imagen base del sobre (para toda apertura sin imagen propia).
    supabase.from("game_settings").select("card_name_font_url, pack_image_url").eq("id", true).single(),
    getAccessState(),
    headers(),
    // Consulta aparte: si la migración de retos no está, solo el menú de retos
    // queda apagado (no la fuente de las cartas).
    getChallengesConfig(supabase),
    // El ícono de Home de la barra (y, en /home, el resto de lo que sube el admin).
    getHomeBrand(),
  ]);

  // Modo Cerrado: el middleware reescribe las rutas del juego a /aviso y marca
  // este header. Esa pantalla, y la de entrada sin sesión, no dibujan el menú,
  // el botón de feedback ni el popup de la votación.
  const accessBlocked = requestHeaders.get("x-access-blocked") === "1";
  // Páginas legales abiertas a quien no puede entrar al juego (lo decide el middleware): sin menú ni avisos.
  const legalBare = requestHeaders.get("x-legal-bare") === "1";
  const showChrome = !accessBlocked && !legalBare && !(accessState.access_mode === "closed" && !user);

  // Lo que el jugador tiene equipado (skin y dorso). Solo con sesión y con el menú a la vista; si la consulta falla
  // (por ejemplo, una migración que todavía no está en ese proyecto) queda en Base y el resto del sitio no cambia.
  const myCosmetics: MyCosmetics | null = user && showChrome ? await getMyCosmetics() : null;
  // `data-mat` en <html> solo si hay un mat equipado y los cosméticos están encendidos (equippedFrom ya lo resuelve): activa las
  // reglas de legibilidad de globals.css. Sale de la MISMA lectura de arriba: no añade ninguna consulta.
  const hasMat = equippedFrom(myCosmetics).matUrl !== null;

  // La fuente del nombre la sube el admin desde /admin/sitio/ajustes (no un
  // asset del proyecto): se inyecta acá como @font-face apuntando a esa
  // URL pública, así un cambio de fuente se aplica a todo el juego al
  // instante, sin tocar código ni redesplegar. Sin fuente propia todavía,
  // --font-card-name (definida en globals.css) ya cae a Titillium Web.
  const cardNameFontUrl = (settings as GameSettings | null)?.card_name_font_url ?? null;

  // Según cuándo se creó la cuenta. Nuevas (después de la beta): escudo de bienvenida y, en «Abierto», el recorrido.
  // De la beta: en «Abierto», el popup de su premio si no lo han visto. Con el juego «Cerrado», nada.
  let tourPending = false;
  let betaReward: PlayerReward | null = null;
  if (user && showChrome && accessState.access_mode !== "closed") {
    const { data: me } = await supabase.from("profiles").select("created_at").eq("id", user.id).single();
    const createdAt = (me as { created_at: string } | null)?.created_at;
    if (isNewAccount(createdAt)) {
      // Escudo de bienvenida: una sola vez por cuenta. Aquí y no en el registro, para que un fallo no lo tumbe; si
      // falla, se reintenta en la siguiente visita.
      const { data: shield, error: shieldError } = await supabase.rpc("has_seen_notice", { p_key: WELCOME_SHIELD_KEY });
      if (!shieldError && shield === false) await supabase.rpc("claim_welcome_shield");
    } else if (createdAt && accessState.access_mode === "open") {
      betaReward = await getPendingBetaReward(supabase, accessState.access_mode);
    }
    if (isNewAccount(createdAt) && accessState.access_mode === "open") {
      // Si la consulta falla (la migración no está), no se muestra.
      const { data: seen, error } = await supabase.rpc("has_seen_notice", { p_key: TOUR_KEY });
      tourPending = shouldShowTour({ accessMode: accessState.access_mode, createdAt, seen: error ? null : Boolean(seen) });
    }
  }

  // Votación "Próximas actualizaciones": fuera de la ventana de fechas (o
  // sin sesión) no se hace ninguna consulta y todo queda apagado. Dentro,
  // se leen solo dos cosas del propio jugador (RLS ya lo limita a él).
  // Si la consulta de respuestas falla (por ejemplo, la migración todavía
  // no se corrió en ese proyecto), se deja apagado en vez de mostrar un
  // popup que después no podría guardar nada.
  let voteStatus = { isOpen: false, hasVoted: true, welcomePending: false };
  if (user && showChrome && isVoteOpen()) {
    const { data: voteRow, error: voteError } = await supabase.from("vote_responses").select("user_id").eq("user_id", user.id).maybeSingle();
    if (voteError) {
      // Silencioso para el jugador, pero visible en la consola del servidor:
      // sin esto, una migración sin correr (o sin recargar el caché de
      // PostgREST) deja todo apagado sin ninguna pista de por qué.
      console.error("[votación] No se pudo leer vote_responses:", voteError.code, voteError.message);
    } else {
      voteStatus = {
        isOpen: true,
        hasVoted: Boolean(voteRow),
        // El popup de la votación espera al recorrido y al premio de la beta.
        welcomePending: tourPending || betaReward !== null,
      };
    }
  }

  return (
    // suppressHydrationWarning: el script del <head> pone data-theme antes de que React llegue.
    <html lang="es" data-mat={hasMat ? "" : undefined} suppressHydrationWarning>
      <head>
        {/* El tema, antes de la primera pintura. */}
        <script dangerouslySetInnerHTML={{ __html: THEME_SCRIPT }} />
        {cardNameFontUrl && (
          <style>{`
            @font-face {
              font-family: 'CardNameFont';
              src: url('${cardNameFontUrl}');
              font-display: swap;
            }
            :root {
              --font-card-name-local: 'CardNameFont';
              --card-name-print-stroke: 0.015em;
              --card-name-print-spacing: 0.03em;
            }
          `}</style>
        )}
      </head>
      <body className={`${titilliumWeb.variable} antialiased`}>
        <ThemeProvider>
        <UserProvider initialUser={user}>
          <PackBaseImageProvider value={(settings as GameSettings | null)?.pack_image_url ?? null}>
          <PackOpeningProvider>
            <VoteStatusProvider value={voteStatus}>
              <GiftStatusProvider>
                <WalletProvider>
                <MedalProvider>
                <ChallengesProvider value={challenges}>
                <EquippedCosmeticsProvider initial={myCosmetics}>
                <TourProvider auto={tourPending} reward={betaReward}>
                <NavProvider enabled={showChrome}>
                <PlayerMat />
                {showChrome && user && accessState.access_mode === "notice" && (
                  <PlayerNoticeBar
                    title={accessState.notice_title}
                    body={accessState.notice_body}
                    returnText={accessState.notice_return_text}
                  />
                )}
                {showChrome && <SiteHeader homeIcon={{ url: brand.home_icon_url, paintDark: brand.home_icon_paint_dark }} />}
                {showChrome && <GiftNotice />}
                {showChrome && <MedalDelivery />}
                {showChrome && <PatreonNotice />}
                {children}
                <SiteFooter blocked={accessBlocked} closed={accessState.access_mode === "closed"} />
                {showChrome && <FeedbackButton />}
                {showChrome && <VotePrompt />}
                </NavProvider>
                </TourProvider>
                </EquippedCosmeticsProvider>
                </ChallengesProvider>
                </MedalProvider>
                </WalletProvider>
              </GiftStatusProvider>
            </VoteStatusProvider>
          </PackOpeningProvider>
          </PackBaseImageProvider>
        </UserProvider>
        </ThemeProvider>
      </body>
    </html>
  );
}
