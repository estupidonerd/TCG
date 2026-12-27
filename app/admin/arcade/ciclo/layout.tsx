import { AdminTitled } from "@/components/admin/admin-titled";

export default function CicloLayout({ children }: { children: React.ReactNode }) {
  return <AdminTitled title="Ciclo">{children}</AdminTitled>;
}
