import { ADMIN } from "@/lib/admin/routes";
import { redirect } from "next/navigation";

// /admin/entregas/automaticos es solo la puerta: cada pestaña vive en su propia carpeta.
export default function SobresAutomaticosPage() {
  redirect(ADMIN.automaticosReglas);
}
