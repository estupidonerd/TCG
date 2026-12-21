import { requireAdminOrRedirect } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { formatDay } from "@/lib/challenges/daily/share";
import { KIND_LABELS } from "@/lib/shop/format";
import type { AdminShopOverview, EconomyCheck, ShopKind } from "@/lib/shop/types";
import { CoinAmount } from "@/components/coins/coin-amount";
import { readShopLink } from "@/lib/shop/link";
import type { AdminCosmetics } from "@/lib/cosmetics/types";
import { loadAdminPreviewCard } from "@/lib/cosmetics/preview-card";
import { CosmeticsSection } from "./cosmetics-section";
import { ItemList } from "./item-list";
import { LinkForm } from "./link-form";

export const metadata = { title: "Retos · Tienda" };

function Section({ title, hint, children }: { title: string; hint?: string; children: React.ReactNode }) {
  return (
    <section className="flex flex-col gap-3">
      <div className="flex flex-col gap-0.5">
        <h2 className="text-lg">{title}</h2>
        {hint && <p className="text-sm text-muted">{hint}</p>}
      </div>
      {children}
    </section>
  );
}

function ErrorBox({ children }: { children: React.ReactNode }) {
  return <p className="rounded border border-danger/40 bg-danger/10 px-3 py-2 text-sm text-danger">{children}</p>;
}

export default async function ShopAdminPage() {
  // Repite el guard del admin: esta página lee con el cliente service_role.
  await requireAdminOrRedirect();

  const admin = createAdminClient();
  const [overviewRes, checksRes, packsRes, setsRes, linkRes, cosmeticsRes, forgeItemsRes] = await Promise.all([
    admin.rpc("admin_shop_overview"),
    admin.rpc("admin_economy_check"),
    admin.from("pack_types").select("id, name, rarity_weights, guaranteed_rarity").is("archived_at", null).order("name"),
    admin.from("card_sets").select("id, name").order("name"),
    admin.from("game_settings").select("shop_link_label, shop_link_url").eq("id", true).maybeSingle(),
    // Los cosméticos van aparte: si la migración 20261104000000 no está, solo esa sección avisa.
    admin.rpc("admin_list_cosmetics"),
    admin.rpc("admin_list_forge_items"),
  ]);

  // La carta real de las vistas previas de los cosméticos (la misma carta de ejemplo del juego).
  const previewCard = await loadAdminPreviewCard(admin);

  if (overviewRes.error || !overviewRes.data) {
    return (
      <ErrorBox>
        No se pudo leer la tienda. ¿Ya corriste la migración 20261022000000 en este proyecto?
      </ErrorBox>
    );
  }
  const overview = overviewRes.data as AdminShopOverview;
  const checks = (checksRes.data ?? []) as EconomyCheck[];
  const packs = ((packsRes.data ?? []) as {
    id: string;
    name: string;
    rarity_weights: Record<string, number> | null;
    guaranteed_rarity: string | null;
  }[]).map((p) => ({
    id: p.id,
    name: p.name,
    givesLegendary: Number(p.rarity_weights?.legendaria ?? 0) > 0 || p.guaranteed_rarity === "legendaria",
  }));
  const sets = ((setsRes.data ?? []) as { id: string; name: string }[]).map((s) => ({ id: s.id, name: s.name }));
  const forgeItems = ((forgeItemsRes.data ?? []) as { id: string; name: string; active: boolean }[]).map((f) => ({
    id: f.id,
    name: f.name,
    active: f.active,
  }));

  return (
    <div className="flex flex-col gap-10">
      <Section
        title="Equilibrio de la economía"
        hint="Avisos para que la tienda no rompa la economía del juego. Solo avisan: no bloquean nada."
      >
        <ul className="flex flex-col gap-2">
          {checks.map((c, i) => (
            <li
              key={`${c.code}-${c.item_id ?? i}`}
              className={`rounded-lg border px-4 py-3 text-sm ${
                c.level === "warning"
                  ? "border-highlight bg-highlight/10 text-fg"
                  : c.level === "info"
                    ? "border-line bg-page text-muted"
                    : "border-line bg-surface text-fg"
              }`}
            >
              {c.message}
            </li>
          ))}
        </ul>
      </Section>

      <Section
        title="Botón externo"
        hint="Un botón con un enlace a una página de fuera del juego, arriba de la Tienda (debajo del banner y encima de los artículos). Solo se muestra si pones el texto y la dirección."
      >
        {linkRes.error ? (
          <ErrorBox>No se pudo leer el botón externo. ¿Ya corriste la migración 20261026000000 en este proyecto?</ErrorBox>
        ) : (
          <LinkForm initial={readShopLink(linkRes.data as { shop_link_label: string | null; shop_link_url: string | null } | null)} />
        )}
      </Section>

      <Section
        title="Artículos"
        hint="Toca un artículo para editarlo. Los jugadores solo ven los activos dentro de su ventana de fechas. Un artículo con compras no se borra: se desactiva."
      >
        {/* La «forja extra» se retiró (2.8.B): sus artículos quedan solo en el historial de ventas. */}
        <ItemList
          items={overview.items.filter((i) => i.kind !== "legendary" && i.kind !== "forge_token")}
          packs={packs}
          sets={sets}
          forgeItems={forgeItems}
        />
      </Section>

      <Section
        title="Skins y dorsos"
        hint="Cosméticos del jugador: skins (cover y mat) y dorsos de carta. Con precio se venden en la tienda; sin precio son solo premio. Un artículo de tipo skin o dorso se edita aquí, no en «Artículos»."
      >
        {cosmeticsRes.error || !cosmeticsRes.data ? (
          <ErrorBox>No se pudieron leer los cosméticos. ¿Ya corriste la migración 20261104000000 en este proyecto?</ErrorBox>
        ) : (
          <CosmeticsSection data={cosmeticsRes.data as AdminCosmetics} previewCard={previewCard} />
        )}
      </Section>

      <Section title="Ventas" hint="Compras y monedas gastadas, por tipo y por día de juego.">
        <div className="grid gap-6 lg:grid-cols-2">
          <div className="overflow-x-auto rounded-lg border border-line bg-surface">
            <table className="w-full text-left text-sm">
              <caption className="sr-only">Ventas por tipo</caption>
              <thead className="border-b border-line text-xs uppercase text-muted">
                <tr>
                  <th scope="col" className="px-3 py-2">Tipo</th>
                  <th scope="col" className="px-3 py-2 text-right">Compras</th>
                  <th scope="col" className="px-3 py-2 text-right">7 días</th>
                  <th scope="col" className="px-3 py-2 text-right">Monedas</th>
                </tr>
              </thead>
              <tbody>
                {overview.by_kind.length === 0 ? (
                  <tr>
                    <td colSpan={4} className="px-3 py-4 text-center text-muted">Todavía no hay compras.</td>
                  </tr>
                ) : (
                  overview.by_kind.map((k) => (
                    <tr key={k.kind} className="border-b border-line last:border-0">
                      <th scope="row" className="px-3 py-2 font-semibold text-fg">{k.kind === "legendary" ? "Legendaria" : k.kind === "forge_token" ? "Forja extra (retirada)" : (KIND_LABELS[k.kind as ShopKind] ?? k.kind)}</th>
                      <td className="px-3 py-2 text-right tabular-nums">{k.purchases}</td>
                      <td className="px-3 py-2 text-right tabular-nums">{k.purchases_7d}</td>
                      <td className="px-3 py-2 text-right tabular-nums"><CoinAmount amount={k.coins} /></td>
                    </tr>
                  ))
                )}
              </tbody>
            </table>
          </div>
          <div className="overflow-x-auto rounded-lg border border-line bg-surface">
            <table className="w-full text-left text-sm">
              <caption className="sr-only">Ventas de los últimos 7 días</caption>
              <thead className="border-b border-line text-xs uppercase text-muted">
                <tr>
                  <th scope="col" className="px-3 py-2">Día</th>
                  <th scope="col" className="px-3 py-2 text-right">Compras</th>
                  <th scope="col" className="px-3 py-2 text-right">Monedas</th>
                </tr>
              </thead>
              <tbody>
                {overview.days.map((d) => (
                  <tr key={d.day} className="border-b border-line last:border-0">
                    <th scope="row" className="px-3 py-2 font-semibold text-fg">{formatDay(d.day)}</th>
                    <td className="px-3 py-2 text-right tabular-nums">{d.purchases}</td>
                    <td className="px-3 py-2 text-right tabular-nums"><CoinAmount amount={d.coins} /></td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>
      </Section>
    </div>
  );
}
