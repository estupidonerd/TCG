import Link from "next/link";
import { AdminTabs } from "@/components/admin/admin-tabs";
import { ADMIN, AUTOMATICOS_TABS } from "@/lib/admin/routes";

export default function SobresAutomaticosLayout({ children }: { children: React.ReactNode }) {
  return (
    <div className="flex flex-col gap-6">
      <section className="flex flex-col gap-1">
        <h1 className="text-2xl">Automáticos</h1>
        <p className="max-w-3xl text-sm text-marca-noche/70">
          Sobres que les llegan solos a los jugadores, sin código. Los códigos no cambian.
        </p>
      </section>
      <AdminTabs tabs={AUTOMATICOS_TABS} label="Secciones de sobres automáticos" />
      {/* Los Patreons se manejan en su propia pantalla. */}
      <Link href={ADMIN.patreon} className="self-start text-sm font-semibold text-marca-violeta underline underline-offset-4">
        Los sobres de Patreon se manejan en Patreon
      </Link>
      {children}
    </div>
  );
}
