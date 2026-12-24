import { ChallengeTab } from "@/components/challenges/challenge-tab";
import { ShopChallenge } from "@/components/challenges/shop/shop-challenge";
import { ShopLinks } from "@/components/challenges/shop/shop-links";
import { PatreonButton } from "@/components/patreon/patreon-button";
import type { PatronStatus } from "@/lib/patreon/shared";
import { readShopLink, type ShopLink } from "@/lib/shop/link";
import { createClient } from "@/lib/supabase/server";
import { indexSetFrames } from "@/lib/cards/frame";
import type { CardTemplate, GameSettings, Genre, TradeDefault, Trait } from "@/lib/supabase/types";

// La subpestaña Tienda. Lee de la base lo que hace falta para revelar lo comprado (plantilla,
// dorso, géneros, rasgos y la preferencia de intercambio); los artículos los pide la pantalla.
export default async function ShopPage() {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const [{ data: settings }, { data: genres }, { data: traits }, { data: sets }, { data: profile }] = await Promise.all([
    supabase.from("game_settings").select("card_template, card_back_screen_url").eq("id", true).single(),
    supabase.from("genres").select("*").order("sort_order"),
    supabase.from("traits").select("*").order("sort_order"),
    supabase.from("card_sets").select("*"),
    user
      ? supabase.from("profiles").select("trade_default").eq("id", user.id).single()
      : Promise.resolve({ data: null }),
  ]);
  const s = settings as Pick<GameSettings, "card_template" | "card_back_screen_url"> | null;

  // El botón externo se lee aparte: si la migración todavía no se corrió en este proyecto, la Tienda sigue
  // funcionando sin el botón.
  const { data: linkRow } = await supabase
    .from("game_settings")
    .select("shop_link_label, shop_link_url")
    .eq("id", true)
    .maybeSingle();
  const button = readShopLink(linkRow as { shop_link_label: string | null; shop_link_url: string | null } | null);
  const links: ShopLink[] = button ? [button] : [];

  // «Soy Patreon»: sin enlace de mensajes configurado (o sin la migración) no hay botón.
  const { data: patronData } = user ? await supabase.rpc("my_patron_status") : { data: null };
  const patron = patronData as PatronStatus | null;
  const patreonButton = patron?.url ? <PatreonButton initial={patron} /> : null;

  return (
    <ChallengeTab slot="shop" join headerAction={
        links.length > 0 || patreonButton ? <ShopLinks links={links}>{patreonButton}</ShopLinks> : null
      }>
      <ShopChallenge
        cardTemplate={(s?.card_template as CardTemplate | null) ?? null}
        setFrames={indexSetFrames(sets)}
        genres={(genres as Genre[] | null) ?? []}
        traits={(traits as Trait[] | null) ?? []}
        cardBackUrl={s?.card_back_screen_url ?? null}
        tradeDefault={((profile?.trade_default as TradeDefault | undefined) ?? "publicas") as TradeDefault}
      />
    </ChallengeTab>
  );
}
