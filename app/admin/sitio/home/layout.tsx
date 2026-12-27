import { AdminTitled } from "@/components/admin/admin-titled";

export default function HomeLayout({ children }: { children: React.ReactNode }) {
  return <AdminTitled title="Home">{children}</AdminTitled>;
}
