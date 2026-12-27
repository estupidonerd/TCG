import { AdminTitled } from "@/components/admin/admin-titled";

export default function ForjaLayout({ children }: { children: React.ReactNode }) {
  return <AdminTitled title="Forja">{children}</AdminTitled>;
}
