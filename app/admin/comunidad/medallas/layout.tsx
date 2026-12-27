import { AdminTabs } from "@/components/admin/admin-tabs";
import { AdminTitled } from "@/components/admin/admin-titled";
import { MEDALLAS_TABS } from "@/lib/admin/routes";

export default function MedallasLayout({ children }: { children: React.ReactNode }) {
  return (
    <AdminTitled title="Medallas">
      <AdminTabs tabs={MEDALLAS_TABS} label="Secciones de medallas" />
      {children}
    </AdminTitled>
  );
}
