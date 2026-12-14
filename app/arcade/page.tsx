import { notFound, redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { getChallengesConfig } from "@/lib/challenges/get-config";
import { arcadePath } from "@/lib/challenges/routes";
import { enabledTabs } from "@/lib/challenges/types";

// Arcade es solo la puerta: lleva a la primera subpestaña activa, y si no hay
// ninguna (o la configuración no se pudo leer), es un 404.
export default async function ChallengesIndexPage() {
  const supabase = await createClient();
  const config = await getChallengesConfig(supabase);
  const first = config.label === "" ? undefined : enabledTabs(config.enabled)[0];
  if (!first) notFound();
  redirect(arcadePath(first.path));
}
