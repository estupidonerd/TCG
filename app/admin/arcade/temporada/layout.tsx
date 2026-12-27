import { AdminTitled } from "@/components/admin/admin-titled";

export default function TemporadaLayout({ children }: { children: React.ReactNode }) {
  return <AdminTitled title="Temporada">{children}</AdminTitled>;
}
