import { redirect } from "next/navigation";

// Las estadísticas de códigos ahora viven en /admin/codes, junto con la
// creación y la edición. Esta ruta queda para no romper enlaces guardados.
export default function AdminCodesStatsPage() {
  redirect("/admin/codes");
}
