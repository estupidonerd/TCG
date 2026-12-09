import { redirect } from "next/navigation";

// /admin/retos es solo la puerta: cada pestaña vive en su propia carpeta.
export default function RetosIndexPage() {
  redirect("/admin/retos/banners");
}
