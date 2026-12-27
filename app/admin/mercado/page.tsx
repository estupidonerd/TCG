import { redirect } from "next/navigation";
import { ADMIN_MENUS } from "@/lib/admin/routes";

// La raíz del menú solo es la puerta a su primer elemento.
export default function MercadoPage() {
  redirect(ADMIN_MENUS.find((menu) => menu.key === "mercado")!.items[0].href);
}
