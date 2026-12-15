import { requireAdminOrRedirect } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import type { AdminWeek } from "@/lib/challenges/weekly/types";
import { BonusForm } from "./bonus-form";
import { WeeksTable, type PickableCard } from "./weeks-table";

export const metadata = { title: "Retos · Semana" };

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

export default async function WeeklyAdminPage() {
  // Repite el guard del admin: esta página lee con el cliente service_role.
  await requireAdminOrRedirect();

  const admin = createAdminClient();
  const [settingsRes, overviewRes, cardsRes] = await Promise.all([
    admin.from("game_settings").select("weekly_streak_bonus_credits").eq("id", true).single(),
    admin.rpc("admin_week_overview", { p_weeks: 6 }),
    // Las cartas que se pueden fijar: visibles y que no sean secretas (sin variantes y sin la marca «Secreta»; la base
    // rechaza las demás, ver is_card_secret).
    admin
      .from("cards")
      .select("id, name, slug, rarity")
      .eq("is_active", true)
      .is("variant_of", null)
      .eq("is_secret", false)
      .order("name"),
  ]);

  if (settingsRes.error || !settingsRes.data || overviewRes.error) {
    return (
      <ErrorBox>
        No se pudo leer la configuración de la semana. ¿Ya corriste la migración 20261019000000 en este proyecto?
      </ErrorBox>
    );
  }

  const weeks = (overviewRes.data ?? []) as AdminWeek[];
  const cards = (cardsRes.data ?? []) as PickableCard[];

  return (
    <div className="flex flex-col gap-10">
      <Section
        title="Bono semanal"
        hint="Las monedas que acompañan a la carta cuando un jugador completa los 7 días (o cubre alguno con un escudo)."
      >
        <BonusForm initial={Number(settingsRes.data.weekly_streak_bonus_credits ?? 0)} />
      </Section>

      <Section
        title="Próximas 6 semanas"
        hint="Cada semana va de jueves a miércoles. Si no eliges carta, el sistema escoge una común o rara al azar la primera vez que alguien mira la semana. Puedes cambiarla hasta que haya una entrega."
      >
        <WeeksTable weeks={weeks} cards={cards} />
      </Section>
    </div>
  );
}
