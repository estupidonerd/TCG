import { AdminTitled } from "@/components/admin/admin-titled";

export default function BannersLayout({ children }: { children: React.ReactNode }) {
  return <AdminTitled title="Banners">{children}</AdminTitled>;
}
