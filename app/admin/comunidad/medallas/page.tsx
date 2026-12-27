import { redirect } from "next/navigation";
import { ADMIN } from "@/lib/admin/routes";

// La puerta de Medallas: cada pestaña vive en su propia carpeta.
export default function MedallasPage() {
  redirect(ADMIN.medallasDiseno);
}
