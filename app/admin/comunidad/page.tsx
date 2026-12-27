import { redirect } from "next/navigation";
import { ADMIN_MENUS } from "@/lib/admin/routes";

// La raíz del menú solo es la puerta a su primer elemento.
export default function ComunidadPage() {
  redirect(ADMIN_MENUS.find((menu) => menu.key === "comunidad")!.items[0].href);
}
