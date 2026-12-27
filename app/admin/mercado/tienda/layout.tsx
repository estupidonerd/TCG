import { AdminTitled } from "@/components/admin/admin-titled";

export default function TiendaLayout({ children }: { children: React.ReactNode }) {
  return <AdminTitled title="Tienda">{children}</AdminTitled>;
}
