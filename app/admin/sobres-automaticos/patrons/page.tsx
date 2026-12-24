import { redirect } from "next/navigation";

// La pestaña vieja de Patreons se reemplazó por la pantalla Patreon.
export default function PatronsPage() {
  redirect("/admin/patreon");
}
