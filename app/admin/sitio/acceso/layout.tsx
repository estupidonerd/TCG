import { AdminTitled } from "@/components/admin/admin-titled";

export default function AccesoLayout({ children }: { children: React.ReactNode }) {
  return <AdminTitled title="Acceso">{children}</AdminTitled>;
}
