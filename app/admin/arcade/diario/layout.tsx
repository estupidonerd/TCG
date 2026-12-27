import { AdminTitled } from "@/components/admin/admin-titled";

export default function DiarioLayout({ children }: { children: React.ReactNode }) {
  return <AdminTitled title="Diario">{children}</AdminTitled>;
}
