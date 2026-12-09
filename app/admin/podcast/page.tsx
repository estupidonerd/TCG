import { redirect } from "next/navigation";

// /admin/podcast es solo la puerta: cada pestaña vive en su propia carpeta.
export default function PodcastIndexPage() {
  redirect("/admin/podcast/episodios");
}
