"use client";

import { usePathname } from "next/navigation";
import { adminMenuOf } from "@/lib/admin/routes";
import { AdminTabs } from "./admin-tabs";

// Las pestañas del menú en el que se está. En Inicio no hay.
export function AdminSectionTabs() {
  const menu = adminMenuOf(usePathname());
  if (!menu) return null;
  return (
    <div className="mb-6">
      <AdminTabs key={menu.key} tabs={menu.items} label={`Secciones de ${menu.label}`} />
    </div>
  );
}
