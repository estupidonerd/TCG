import { redirect } from "next/navigation";

// /admin/sobres-automaticos es solo la puerta: cada pestaña vive en su propia carpeta.
export default function SobresAutomaticosPage() {
  redirect("/admin/sobres-automaticos/reglas");
}
