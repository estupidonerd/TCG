import { redirect } from "next/navigation";
import { ADMIN_MENUS } from "@/lib/admin/routes";

// La raíz del menú solo es la puerta a su primer elemento.
export default function ArcadePage() {
  redirect(ADMIN_MENUS.find((menu) => menu.key === "arcade")!.items[0].href);
}
