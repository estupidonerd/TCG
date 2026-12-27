import { ADMIN } from "@/lib/admin/routes";
import { redirect } from "next/navigation";

// /admin/arcade/podcast es solo la puerta: cada pestaña vive en su propia carpeta.
export default function PodcastIndexPage() {
  redirect(ADMIN.podcastEpisodios);
}
