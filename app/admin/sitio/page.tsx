import { redirect } from "next/navigation";
import { ADMIN_MENUS } from "@/lib/admin/routes";

// La raíz del menú solo es la puerta a su primer elemento.
export default function SitioPage() {
  redirect(ADMIN_MENUS.find((menu) => menu.key === "sitio")!.items[0].href);
}
