import { AdminTitled } from "@/components/admin/admin-titled";

export default function PestanasLayout({ children }: { children: React.ReactNode }) {
  return <AdminTitled title="Pestañas">{children}</AdminTitled>;
}
