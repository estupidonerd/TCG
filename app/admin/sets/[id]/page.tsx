import { notFound } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { getFramePreviewData } from "../frame-preview-data";
import { SetForm } from "../set-form";
import type { CardSet } from "@/lib/supabase/types";

export default async function EditSetPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  const supabase = await createClient();
  const [{ data: set }, preview] = await Promise.all([
    supabase.from("card_sets").select("*").eq("id", id).single(),
    getFramePreviewData(supabase),
  ]);

  if (!set) notFound();

  return (
    <div className="flex flex-col gap-4">
      <h1 className="text-2xl">Editar expansión</h1>
      <SetForm initialSet={set as CardSet} preview={preview} />
    </div>
  );
}
