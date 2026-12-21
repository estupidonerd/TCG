import { requireAdminOrRedirect } from "@/lib/admin/require-admin";
import { createClient } from "@/lib/supabase/server";
import { createAdminClient } from "@/lib/supabase/admin";
import { CurrencyIconForm } from "./currency-icon-form";
import { PlayerWalletPanel } from "./player-wallet-panel";

export const metadata = { title: "Monedas" };

export default async function AdminMonedasPage() {
  // Repite el guard del layout: esta página lee con el cliente service_role.
  await requireAdminOrRedirect();

  const supabase = await createClient();
  const admin = createAdminClient();
  const [{ data: settings }, { data: items, error }] = await Promise.all([
    supabase.from("game_settings").select("currency_icon_url").eq("id", true).single(),
    // Los objetos retirados (como la antigua «forja extra») no se pueden dar.
    admin.from("item_catalog").select("item_key, label, max_quantity").eq("is_active", true).order("item_key"),
  ]);

  if (error) {
    return (
      <div className="flex flex-col gap-4">
        <h1 className="text-2xl">Monedas</h1>
        <p className="rounded border border-danger/40 bg-danger/10 px-3 py-2 text-sm text-danger">
          No se pudo leer el catálogo de objetos. ¿Ya corriste la migración 20261006000000_coins_base.sql en
          este proyecto?
        </p>
      </div>
    );
  }

  return (
    <div className="flex flex-col gap-10">
      <h1 className="text-2xl">Monedas</h1>
      <CurrencyIconForm initialUrl={(settings?.currency_icon_url as string | null) ?? null} />
      <PlayerWalletPanel
        items={(items ?? []) as { item_key: string; label: string; max_quantity: number | null }[]}
      />
    </div>
  );
}
