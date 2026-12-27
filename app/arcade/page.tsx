import { notFound, redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { getChallengesConfig } from "@/lib/challenges/get-config";
import { arcadeTabs } from "@/lib/nav/sections";

// Arcade es solo la puerta: lleva a la primera subpestaña activa, y si no hay
// ninguna (o la configuración no se pudo leer), es un 404.
export default async function ChallengesIndexPage() {
  const supabase = await createClient();
  const config = await getChallengesConfig(supabase);
  const first = arcadeTabs(config)[0];
  if (!first) notFound();
  redirect(first.href);
}
