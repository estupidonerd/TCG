import { AdminTitled } from "@/components/admin/admin-titled";

export default function SemanalLayout({ children }: { children: React.ReactNode }) {
  return <AdminTitled title="Semanal">{children}</AdminTitled>;
}
